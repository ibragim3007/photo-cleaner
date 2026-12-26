package com.cleanme.core.data.swipe

import com.cleanme.core.analytics.PaywallEvents
import com.cleanme.core.common.AppJson
import com.cleanme.core.common.AppTime
import com.cleanme.core.common.ApplicationScope
import com.cleanme.core.common.KeyValueStore
import com.cleanme.core.common.LaunchFlags
import com.cleanme.core.model.SwipeGift
import com.cleanme.core.premium.PremiumStatus
import java.time.Instant
import java.time.LocalDate
import javax.inject.Inject
import javax.inject.Singleton
import kotlin.math.max
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.serializer

/** What is kept about the swipes. Days are `LocalDate.toEpochDay()`. */
@Serializable
data class SwipeLedger(
    val day: Long,
    /** Swipes made today, from the portion and the reserve together. */
    val used: Int = 0,
    /** Days in a row with a swipe, ending yesterday. Fixed when the day turns. */
    val streakBeforeToday: Int = 0,
    /** The day the gift was collected, and the portion it brought. */
    val collectedDay: Long? = null,
    val collectedPortion: Int = 0,
    /** Bonus swipes that never burn. */
    val reserve: Int = 0,
    /** How many of today's swipes came out of the reserve: undo puts them back there. */
    val reserveSpentToday: Int = 0,
    val welcomeDay: Long? = null,
)

/**
 * Photo swipes a user has today. Free users only; Premium has no swipes to count at all.
 *
 * - Each day brings a **gift** to collect: the day's portion, bigger on every day of a streak.
 *   Uncollected, it waits until midnight, then it's gone.
 * - The first gift also holds a **welcome bonus**. Bonuses live in a **reserve** that never burns;
 *   the day's portion is spent first.
 * - One swipe a day keeps the streak going; a day without swipes starts it over.
 * - Once both are out, cards stop until tomorrow's gift.
 *
 * Immutable: every change returns a new value, so the rules are tested without a clock or a disk.
 */
data class SwipeQuota(val ledger: SwipeLedger, val limits: SwipeLimits, val isPremium: Boolean) {
    /** Today's collected portion (0 until the gift is opened). */
    val portion: Int get() = if (ledger.collectedDay == ledger.day) ledger.collectedPortion else 0
    val reserve: Int get() = ledger.reserve
    val used: Int get() = ledger.used

    /** Swipes for today in all; `Int.MAX_VALUE` for Premium. */
    val limit: Int get() = if (isPremium) Int.MAX_VALUE else portion + ledger.reserveSpentToday + reserve
    val isUnlimited: Boolean get() = isPremium
    val remaining: Int get() = max(0, limit - used)

    /** Left of today's portion, not counting the reserve. */
    val portionRemaining: Int get() = max(0, portion - (used - ledger.reserveSpentToday))

    /** Cards stop: today's swipes are all used, or the gift isn't opened and the reserve is empty. */
    val isPaused: Boolean get() = used >= limit

    /** Out of swipes until tomorrow: the gift is already opened. */
    val isExhausted: Boolean get() = isPaused && !canCollectGift
    val progress: Float get() = if (isUnlimited) 0f else (used.toFloat() / max(1, limit)).coerceAtMost(1f)
    val isWelcomeDay: Boolean get() = ledger.welcomeDay == ledger.day

    /** Days in a row with at least one swipe, today included once swiped. */
    val streak: Int get() = ledger.streakBeforeToday + if (used > 0) 1 else 0
    val hasSwipedToday: Boolean get() = used > 0

    /** Today's day of the streak: what today's portion is sized by. */
    val streakDay: Int get() = ledger.streakBeforeToday + 1

    /** Tomorrow's portion if the streak holds. */
    val nextLimit: Int get() = if (isPremium) Int.MAX_VALUE else limits.dailyPortion(streak + 1)

    val canCollectGift: Boolean get() = !isPremium && ledger.collectedDay != ledger.day

    /** What opening today's gift would give; `null` once it's opened. */
    val pendingGift: SwipeGift?
        get() = if (!canCollectGift) null else SwipeGift(
            base = limits.freeDaily,
            streakBonus = limits.streakBonus(streakDay),
            welcomeBonus = if (ledger.welcomeDay == null) limits.welcomeBonus else 0,
            streakDay = streakDay,
            // Reserve swipes made before opening move onto the portion, so they count as saved.
            savedBonus = reserve + ledger.reserveSpentToday,
        )

    fun collected(): SwipeQuota {
        val gift = pendingGift ?: return this
        return with(
            ledger.copy(
                collectedDay = ledger.day,
                collectedPortion = gift.daily,
                reserve = reserve + gift.welcomeBonus,
                welcomeDay = if (gift.isWelcome) ledger.day else ledger.welcomeDay,
            ),
        )
    }

    fun consumed(count: Int = 1): SwipeQuota {
        val amount = minOf(count, remaining)
        return if (amount <= 0) this else with(ledger.copy(used = used + amount))
    }

    /** An undone swipe comes back: to the reserve if that's where it came from. */
    fun refunded(): SwipeQuota = if (used <= 0) this else with(ledger.copy(used = used - 1))

    /** Bonus swipes that never burn. */
    fun withBonus(count: Int): SwipeQuota = copy(ledger = ledger.copy(reserve = reserve + count))

    /**
     * Starts a fresh day if the date has changed: the portion burns, the streak carries on only if
     * the last day had a swipe and was yesterday.
     */
    fun rolledOver(today: Long): SwipeQuota {
        if (today == ledger.day) return this
        val streak = if (used > 0 && today == ledger.day + 1) ledger.streakBeforeToday + 1 else 0
        return copy(ledger = ledger.copy(day = today, used = 0, streakBeforeToday = streak, reserveSpentToday = 0))
    }

    /** Whatever today's swipes took past the portion comes out of the reserve. */
    private fun with(next: SwipeLedger): SwipeQuota {
        if (isPremium) return copy(ledger = next)
        val portion = if (next.collectedDay == next.day) next.collectedPortion else 0
        val fromReserve = max(0, next.used - portion)
        return copy(
            ledger = next.copy(
                reserve = max(0, next.reserve - (fromReserve - next.reserveSpentToday)),
                reserveSpentToday = fromReserve,
            ),
        )
    }
}

/** Keeps the [SwipeQuota] between launches. Main thread only. */
@Singleton
class DailySwipeQuota @Inject constructor(
    private val store: KeyValueStore,
    private val premium: PremiumStatus,
    private val limits: SwipeLimitsSource,
    private val time: AppTime,
    private val events: PaywallEvents,
    flags: LaunchFlags,
    @ApplicationScope scope: CoroutineScope,
) {
    private val ledger = MutableStateFlow(load(flags))
    val state: StateFlow<SwipeQuota> = combine(ledger, limits.limits, premium.premium, ::SwipeQuota)
        .stateIn(scope, SharingStarted.Eagerly, build(ledger.value))

    /** Always up to date, also right after a change. */
    val current: SwipeQuota get() = build(ledger.value)

    /** When the next gift arrives. */
    val renewsAt: Instant get() = time.startOf(LocalDate.ofEpochDay(ledger.value.day).plusDays(1))

    init {
        rollOver()
        if ("swipeGiftCollected" in flags) collectGift()
        flags.int("swipeQuotaUsed")?.let { used -> change { it.copy(ledger = it.ledger.copy(used = 0)).consumed(used) } }
    }

    /** Call when a screen appears or the app comes back, so a new day starts fresh. */
    fun rollOver() = change { it }

    /** Opens today's gift. */
    fun collectGift(): SwipeGift? {
        rollOver()
        val gift = current.pendingGift ?: return null
        change { it.collected() }
        events.giftCollected(gift)
        return gift
    }

    fun consume() = change { it.consumed() }
    fun refund() = change { it.refunded() }
    fun reset() {
        ledger.value = SwipeLedger(today)
    }

    private val today: Long get() = time.today().toEpochDay()
    private fun build(ledger: SwipeLedger) = SwipeQuota(ledger, limits.limits.value, premium.isPremium)

    private fun change(update: (SwipeQuota) -> SwipeQuota) {
        val next = update(current.rolledOver(today)).ledger
        if (next == ledger.value && store.contains(KEY)) return
        ledger.value = next
        store.put(KEY, AppJson.encodeToString(SwipeLedger.serializer(), next))
    }

    private fun load(flags: LaunchFlags): SwipeLedger {
        val fresh = SwipeLedger(time.today().toEpochDay())
        if ("resetSwipeQuota" in flags) return fresh
        val saved = store.string(KEY)?.let { runCatching { AppJson.decodeFromString(SwipeLedger.serializer(), it) }.getOrNull() } ?: fresh
        val streakDay = flags.int("swipeStreakDay") ?: return saved
        return fresh.copy(streakBeforeToday = max(0, streakDay - 1), welcomeDay = saved.welcomeDay ?: 0)
    }

    private companion object {
        const val KEY = "swipeQuota.photos"
    }
}
