package com.cleanme.core.data.swipe

import com.cleanme.core.common.AppDispatchers
import com.cleanme.core.common.AppJson
import com.cleanme.core.common.AppTime
import com.cleanme.core.common.ApplicationScope
import com.cleanme.core.common.KeyValueStore
import com.cleanme.core.media.MediaLibrary
import com.cleanme.core.model.MediaItem
import com.cleanme.core.premium.PremiumStatus
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneId
import javax.inject.Inject
import javax.inject.Singleton
import kotlin.random.Random
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.serializer

/** The period the photo deck was last set to. */
@Singleton
class SwipePeriodStore @Inject constructor(private val store: KeyValueStore, private val premium: PremiumStatus) {
    /** A period picked while Premium was on falls back to the whole library without it. */
    var period: SwipePeriod
        get() = store.string(KEY)
            ?.let { runCatching { AppJson.decodeFromString(SwipePeriod.serializer(), it) }.getOrNull() }
            ?.takeIf(::isAvailable) ?: SwipePeriod.All
        set(value) = store.put(KEY, AppJson.encodeToString(SwipePeriod.serializer(), value))

    fun isAvailable(period: SwipePeriod) = !period.requiresPremium || premium.isPremium

    private companion object {
        const val KEY = "swipe.photos.period"
    }
}

/**
 * The next cards of the photo swiper: Home shows them on the tile and the deck deals them first, so
 * the photo on the tile is the one that opens. They stay put for the day and change only as they
 * get sorted.
 */
@Singleton
class SwipeUpNext @Inject constructor(
    private val store: KeyValueStore,
    private val library: MediaLibrary,
    private val stores: SwipeStores,
    private val periods: SwipePeriodStore,
    private val time: AppTime,
    private val dispatchers: AppDispatchers,
    @param:ApplicationScope private val scope: CoroutineScope,
) {
    /** [ids]: the top card first. [day]: the one the cards were picked on. */
    @Serializable
    data class Hand(val ids: List<Long>, val period: SwipePeriod, val day: Long)

    private val state = MutableStateFlow(
        // Yesterday's cards would only flash by before today's replace them.
        store.string(KEY)?.let { runCatching { AppJson.decodeFromString(Hand.serializer(), it) }.getOrNull() }
            ?.takeIf { it.day == time.today().toEpochDay() },
    )

    /** `null` until the first pick. */
    val hand: StateFlow<Hand?> = state.asStateFlow()
    private var pick: Job? = null

    /** The cards the deck for [period] starts with. */
    fun ids(period: SwipePeriod, handled: Set<Long>): List<Long> =
        state.value?.takeIf { it.period == period }?.ids?.filter { it !in handled }.orEmpty()

    /** Replaces the cards that were sorted or left the library. Cheap when all are still there. */
    fun refresh() {
        pick?.cancel()
        pick = scope.launch {
            val snapshot = library.snapshot()
            val period = periods.period
            val day = time.today().toEpochDay()
            val handled = stores.handledPhotos
            val kept = state.value?.takeIf { it.period == period && it.day == day }?.ids
                ?.filter { it in snapshot.byId && it !in handled }.orEmpty()
            if (kept.size == COUNT) return@launch
            val ids = withContext(dispatchers.default) {
                val waiting = snapshot.photos.filter { it.id !in handled }
                val now = LocalDateTime.ofInstant(time.now(), time.zone())
                if (period == SwipePeriod.All) {
                    // Receipts and chats don't belong on Home.
                    choose(waiting.filter { !it.isScreenshot }, kept, now.toLocalDate(), time.zone())
                } else {
                    // Every other deck goes newest first: its next cards are simply the first ones.
                    val interval = period.interval(now, time.zone())
                    waiting.filter { period.matches(it, interval) }.take(COUNT).map { it.id }
                }
            }
            // Swipes made meanwhile count too.
            save(Hand(ids.filter { it !in stores.handledPhotos }, period, day))
        }
    }

    fun clear() {
        pick?.cancel()
        state.value = null
        store.remove(KEY)
    }

    private fun save(hand: Hand) {
        state.value = hand
        store.put(KEY, AppJson.encodeToString(Hand.serializer(), hand))
    }

    companion object {
        const val COUNT = 3
        private const val KEY = "swipe.photos.upNext"

        /**
         * On top a memory (this day in a past year, else anything older than a year), then photos
         * from other years, so the three never look like one burst. [kept] cards stay, in order.
         */
        fun choose(photos: List<MediaItem>, kept: List<Long>, today: LocalDate, zone: ZoneId, random: Random = Random): List<Long> {
            fun date(item: MediaItem) = Instant.ofEpochMilli(item.takenAt).atZone(zone).toLocalDate()
            val hand = kept.mapNotNull { id -> photos.firstOrNull { it.id == id } }.toMutableList()
            if (hand.isEmpty()) {
                val yearAgo = today.minusYears(1)
                val onThisDay = photos.filter { date(it).let { d -> d.month == today.month && d.dayOfMonth == today.dayOfMonth && d.year < today.year } }
                hand += onThisDay.randomOrNull(random)
                    ?: photos.filter { date(it) < yearAgo }.randomOrNull(random)
                    ?: photos.randomOrNull(random) ?: return emptyList()
            }
            // As far apart in time as the library allows.
            val apart: List<(LocalDate) -> Any?> = listOf({ it.year }, { it.year to it.month }, { it }, { null })
            while (hand.size < COUNT) {
                hand += apart.firstNotNullOfOrNull { unit ->
                    val taken = hand.map { unit(date(it)) }
                    photos.filter { photo -> hand.none { it.id == photo.id } && (unit(date(photo)) == null || unit(date(photo)) !in taken) }
                        .randomOrNull(random)
                } ?: break
            }
            return hand.map { it.id }
        }
    }
}
