package com.cleanme.core.data.advice

import com.cleanme.core.analysis.JunkScanner
import com.cleanme.core.analysis.SimilarStore
import com.cleanme.core.common.AppJson
import com.cleanme.core.common.AppTime
import com.cleanme.core.common.ApplicationScope
import com.cleanme.core.common.KeyValueStore
import com.cleanme.core.common.LaunchFlags
import com.cleanme.core.data.library.LibraryMeasurements
import com.cleanme.core.data.swipe.DailySwipeQuota
import com.cleanme.core.media.DeviceStorage
import com.cleanme.core.media.MediaLibrary
import com.cleanme.core.model.AppMode
import com.cleanme.core.resources.R
import com.cleanme.core.resources.Strings
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

/** A suggestion just put off. The card says so and offers “Bring back” for a few seconds. */
data class SkippedRecommendation(
    val recommendation: HomeRecommendation,
    val snooze: RecommendationHistory.Snooze,
    /** Its place in the deck, so “Bring back” puts it where it was. */
    val position: Int,
    val hasNext: Boolean,
)

data class Advice(
    /** Every suggestion worth making now, best first. */
    val deck: List<HomeRecommendation> = emptyList(),
    /** The one on top. */
    val focus: Int = 0,
    val skipped: SkippedRecommendation? = null,
    /** Space left on the phone, when it's running out. */
    val lowStorage: DeviceStorage? = null,
    /** `null` until the first measure. */
    val numbers: HomeNumbers? = null,
) {
    val recommendation: HomeRecommendation? get() = deck.getOrNull(focus)
    val isVisible: Boolean get() = deck.isNotEmpty() || skipped != null
}

/**
 * Keeps Home's suggestions fresh. Lives for the whole session, so coming back to Home shows the last
 * answer at once while a new one is measured. Main thread only.
 */
@Singleton
class HomeAdvisor @Inject constructor(
    private val measurements: LibraryMeasurements,
    private val library: MediaLibrary,
    private val similar: SimilarStore,
    private val junk: JunkScanner,
    private val quota: DailySwipeQuota,
    private val store: KeyValueStore,
    private val time: AppTime,
    private val strings: Strings,
    private val flags: LaunchFlags,
    @param:ApplicationScope private val scope: CoroutineScope,
) {
    private val state = MutableStateFlow(Advice())
    val advice: StateFlow<Advice> = state.asStateFlow()

    private var history = store.string(HISTORY)?.let { runCatching { AppJson.decodeFromString<RecommendationHistory>(it) }.getOrNull() } ?: RecommendationHistory()
    private var refreshing: Job? = null
    private var lastRefresh = 0L

    fun refresh() {
        if (refreshing?.isActive == true) return
        val now = time.millis()
        // Back after a while it's a new visit: the deck starts over from its best card.
        val isNewVisit = now - lastRefresh > VISIT_GAP_MS
        lastRefresh = now
        refreshing = scope.launch {
            val numbers = measure()
            val options = if ("demoRecommendations" in flags) demo() else HomeSuggestions(strings).from(numbers, swipesLeft = !quota.current.isExhausted)
            rebuild(options, isNewVisit, numbers)
        }
    }

    private suspend fun measure(): HomeNumbers {
        val snapshot = library.snapshot()
        return HomeNumbers(
            measurements.estimate(), measurements.digest(),
            similar.restore(snapshot)?.let { HomeNumbers.similar(it, similar.decisions()) },
            junk.restore()?.let(HomeNumbers::junk),
        )
    }

    /** Fresh suggestions first, ignored ones last, hidden ones out. Within a visit the top card stays. */
    private fun rebuild(options: List<HomeRecommendation>, isNewVisit: Boolean, numbers: HomeNumbers) {
        val now = time.millis()
        val deck = options.filterNot { history.isSnoozed(it.kind, now) }
            .sortedWith(compareBy<HomeRecommendation> { history.isResting(it.kind, now) }.thenByDescending { it.weight })
        state.update { old ->
            val top = if (isNewVisit) null else old.recommendation?.kind
            old.copy(
                deck = deck, focus = deck.indexOfFirst { it.kind == top }.coerceAtLeast(0), numbers = numbers,
                lowStorage = DeviceStorage.current()?.takeIf { it.isLow },
            )
        }
        if (isNewVisit) deck.firstOrNull()?.let { save(history.led(it.kind, now)) }
    }

    /** Brings the next (or previous) suggestion to the top. */
    fun step(by: Int) = state.update { if (it.deck.size > 1) it.copy(focus = (it.focus + by).mod(it.deck.size)) else it }

    /** “Not now” on the card on top. */
    fun skipCurrent() {
        val old = state.value
        val current = old.recommendation ?: return
        if (old.skipped != null) return
        val (next, snooze) = history.snoozed(current.kind, time.millis(), time.zone())
        save(next)
        val deck = old.deck - current
        state.value = old.copy(
            deck = deck, focus = if (deck.isEmpty()) 0 else old.focus % deck.size,
            skipped = SkippedRecommendation(current, snooze, old.focus, deck.isNotEmpty()),
        )
    }

    fun undoSkip() {
        val old = state.value
        val skipped = old.skipped ?: return
        save(history.restored(skipped.recommendation.kind, skipped.snooze.previous))
        val position = minOf(skipped.position, old.deck.size)
        state.value = old.copy(deck = old.deck.toMutableList().apply { add(position, skipped.recommendation) }, focus = position, skipped = null)
    }

    /** The undo window is over: the next suggestion takes the top. */
    fun settleSkip() = state.update { it.copy(skipped = null) }

    /** A mode was opened, from the card or a tile. */
    fun didOpen(mode: AppMode) {
        settleSkip()
        save(history.opened(mode))
    }

    private fun save(next: RecommendationHistory) {
        history = next
        store.put(HISTORY, AppJson.encodeToString(next))
    }

    /** `demoRecommendations`: a full deck in an empty library. */
    private fun demo(): List<HomeRecommendation> = HomeSuggestions(strings).run {
        listOf(similar(1_100_000_000, 38), heavyVideos(4_200_000_000, 12), junk(640_000_000, 214))
    }

    private companion object {
        const val HISTORY = "home.recommendationHistory"
        const val VISIT_GAP_MS = 30 * 60_000L
    }
}

/** Every mode worth suggesting, weighed by the space it frees. */
internal class HomeSuggestions(private val strings: Strings) {
    /** Plain swiping isn't a suggestion: it would only repeat the tile below the card. */
    fun from(numbers: HomeNumbers, swipesLeft: Boolean): List<HomeRecommendation> = buildList {
        val digest = numbers.digest
        if (digest.heavyVideoBytes >= 300_000_000) add(heavyVideos(digest.heavyVideoBytes, digest.heavyVideos.size))
        val series = numbers.similar ?: ScanFindings()
        if (series.bytes >= 100_000_000 || series.count >= 5) add(similar(series.bytes, series.count))
        else if (digest.recentPhotos.size >= 60) add(freshSeries(digest.recentPhotos.size))
        val junk = numbers.junk
        if (junk != null && junk.count >= 10) add(junk(junk.bytes, junk.count))
        if (swipesLeft && digest.oldScreenshots.size >= 15) add(screenshots(digest.oldScreenshotBytes, digest.oldScreenshots.size))
    }

    fun heavyVideos(bytes: Long, count: Int) = make(
        HomeRecommendation.Kind.HeavyVideos, bytes, R.string.review_large_videos, strings.plural(R.plurals.videos, count, count), R.string.a_few_long_clips_take_the,
    )

    fun similar(bytes: Long, count: Int) = make(
        HomeRecommendation.Kind.Similar, bytes, R.string.clear_out_duplicates, strings.plural(R.plurals.groups, count, count), R.string.keep_the_best_shot_of_each,
    )

    fun junk(bytes: Long, count: Int) = make(
        HomeRecommendation.Kind.Junk, bytes, R.string.remove_bad_shots, strings.plural(R.plurals.shots, count, count), R.string.blurry_dark_and_accidental_photos,
    )

    fun screenshots(bytes: Long, count: Int) = make(
        HomeRecommendation.Kind.Screenshots, bytes, R.string.clear_out_old_screenshots, strings.plural(R.plurals.screenshots, count, count), R.string.most_are_no_longer_needed,
    )

    /** New series aren't measured yet; weigh them like a mid-size cleanup. */
    fun freshSeries(count: Int) = HomeRecommendation(
        HomeRecommendation.Kind.FreshSeries, strings.get(R.string.sort_new_bursts), strings.plural(R.plurals.photos, count, count), strings.get(R.string.in_3_days),
        strings.get(R.string.pick_the_best_shots_while_theyre), 250_000_000,
    )

    private fun make(kind: HomeRecommendation.Kind, bytes: Long, title: Int, detail: String, reason: Int) =
        HomeRecommendation(kind, strings.get(title), strings.format.bytes(bytes), detail, strings.get(reason), bytes)
}
