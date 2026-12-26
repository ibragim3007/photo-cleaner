package com.cleanme.feature.home

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.cleanme.core.analytics.AppEvents
import com.cleanme.core.analytics.HomeEvents
import com.cleanme.core.analytics.PaywallEvents
import com.cleanme.core.common.KeyValueStore
import com.cleanme.core.data.advice.Advice
import com.cleanme.core.data.advice.HomeAdvisor
import com.cleanme.core.data.advice.HomeNumbers
import com.cleanme.core.data.advice.HomeRecommendation
import com.cleanme.core.data.advice.ScanFindings
import com.cleanme.core.data.cleanup.CleanupProgress
import com.cleanme.core.data.cleanup.CleanupStanding
import com.cleanme.core.data.library.LibraryEstimate
import com.cleanme.core.data.reminders.ReminderScheduler
import com.cleanme.core.data.review.FeedbackReason
import com.cleanme.core.data.review.ReviewPrompt
import com.cleanme.core.data.swipe.CompressCredits
import com.cleanme.core.data.swipe.DailySwipeQuota
import com.cleanme.core.data.swipe.SwipeQuota
import com.cleanme.core.data.swipe.SwipeUpNext
import com.cleanme.core.jobs.BackgroundJobs
import com.cleanme.core.media.MediaAccess
import com.cleanme.core.media.MediaLibrary
import com.cleanme.core.model.AppMode
import com.cleanme.core.model.Picture
import com.cleanme.core.model.SwipeGift
import com.cleanme.core.premium.PremiumStatus
import com.cleanme.core.resources.R
import com.cleanme.core.resources.Strings
import com.cleanme.core.vault.VaultLibrary
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch

/** What a mode's row or tile says, from “still measuring” to “found 312 photos”. */
sealed interface ModeFigure {
    data object Loading : ModeFigure

    /** The mode's scan is running. */
    data object Searching : ModeFigure
    data class Found(val count: String, val bytes: Long) : ModeFigure

    /** Scanned, nothing there: “No junk”. */
    data class Clean(val text: String) : ModeFigure

    /** Never scanned: an invitation, not a blank. */
    data object Unchecked : ModeFigure
}

/** The one place Home points at while no suggestion is showing; [bytes] when it's about space. */
data class Highlight(val mode: AppMode, val bytes: Long?)

data class HomeUiState(
    val quota: SwipeQuota,
    val hasAccess: Boolean = true,
    val isPremium: Boolean = false,
    val advice: Advice = Advice(),
    /** The headline's figure; `null` while measuring. */
    val standing: CleanupStanding? = null,
    /** The very cards the photo swiper deals next; `null` while the library is being read. */
    val photoDeck: List<Picture>? = null,
    val videoDeck: List<Picture>? = null,
    val figures: Map<AppMode, ModeFigure> = emptyMap(),
    val highlight: Highlight? = null,
    val hook: PremiumHook = PremiumHook.Premium,
    val isVaultHidden: Boolean = false,
    val isVaultSetUp: Boolean = false,
    val vaultCount: Int = 0,
) {
    val gift: SwipeGift? get() = quota.pendingGift

    /** First launch with the welcome gift waiting: it's the only accent on Home. */
    val focusesGift: Boolean get() = gift?.isWelcome == true

    /** The shots a suggestion is about. */
    fun pictures(kind: HomeRecommendation.Kind): List<Picture> {
        val numbers = advice.numbers ?: return emptyList()
        return when (kind) {
            HomeRecommendation.Kind.Similar -> numbers.similar?.samples.orEmpty().map { Picture.Library(it) }
            HomeRecommendation.Kind.Junk -> numbers.junk?.samples.orEmpty().map { Picture.Library(it) }
            HomeRecommendation.Kind.HeavyVideos -> numbers.estimate.samples.videos.map { it.picture }
            HomeRecommendation.Kind.Screenshots -> numbers.digest.oldScreenshots.take(2).map { Picture.Library(it) }
            HomeRecommendation.Kind.FreshSeries -> numbers.estimate.samples.recent.map { it.picture }
        }
    }
}

@HiltViewModel
class HomeViewModel @Inject constructor(
    private val advisor: HomeAdvisor,
    private val upNext: SwipeUpNext,
    private val quota: DailySwipeQuota,
    private val credits: CompressCredits,
    private val progress: CleanupProgress,
    private val library: MediaLibrary,
    private val reminders: ReminderScheduler,
    private val review: ReviewPrompt,
    private val events: HomeEvents,
    private val paywallEvents: PaywallEvents,
    private val appEvents: AppEvents,
    private val strings: Strings,
    private val store: KeyValueStore,
    private val vault: VaultLibrary,
    premium: PremiumStatus,
    access: MediaAccess,
    jobs: BackgroundJobs,
) : ViewModel() {
    private val hook = MutableStateFlow(PremiumHook.Premium)
    val vaultLock get() = vault.lock

    private data class Measured(val advice: Advice, val hand: SwipeUpNext.Hand?, val freed: Long, val busy: Set<AppMode>)

    val state: StateFlow<HomeUiState> = combine(
        combine(advisor.advice, upNext.hand, progress.stats, jobs.busyModes) { advice, hand, stats, busy -> Measured(advice, hand, stats.freed, busy) },
        quota.state,
        combine(access.access, premium.premium, hook, ::Triple),
        combine(vault.lock.flow, vault.flow, ::Pair),
    ) { measured, quota, (access, isPremium, hook), (lock, vault) ->
        val advice = measured.advice
        val numbers = advice.numbers
        val standing = numbers?.let { CleanupStanding(it.reclaimable, measured.freed, advice.recommendation != null) }
        HomeUiState(
            quota, access.isGranted, isPremium, advice, standing,
            photoDeck = measured.hand?.let { hand -> library.cached()?.items(hand.ids.take(3)).orEmpty().map { Picture.Library(it) } },
            videoDeck = numbers?.estimate?.samples?.videos?.take(3)?.map { it.picture },
            figures = figures(numbers, measured.busy),
            highlight = highlight(quota, advice, standing, measured.busy),
            hook = hook, isVaultHidden = lock.isHidden, isVaultSetUp = lock.isSetUp, vaultCount = vault.count,
        )
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5000), HomeUiState(quota.current, access.current.isGranted, premium.isPremium))

    init {
        // A scan finished while Home was up, or the library changed: fresh figures.
        viewModelScope.launch { jobs.busyModes.distinctUntilChanged().drop(1).collect { if (it.isEmpty()) advisor.refresh() } }
        viewModelScope.launch { library.revision.drop(1).collect { refresh() } }
    }

    /** [isNewVisit]: back from another screen, not from another app; the Premium pill moves on. */
    fun appeared(isNewVisit: Boolean) {
        quota.rollOver()
        credits.refresh()
        refresh()
        val visit = store.int(VISITS) ?: 0
        if (isNewVisit) {
            store.put(VISITS, visit + 1)
            events.shown(quota.current.pendingGift)
        }
        hook.value = PremiumHook.current(quota.current.isExhausted, if (isNewVisit) visit else (visit - 1).coerceAtLeast(0))
    }

    private fun refresh() {
        advisor.refresh()
        upNext.refresh()
    }

    /** Leaving for a mode ends a pending “Bring back”: it shouldn't greet you on the way back. */
    fun left() = advisor.settleSkip()
    fun step(by: Int) = advisor.step(by)
    fun skip() = advisor.skipCurrent()
    fun undoSkip() = advisor.undoSkip()
    fun settleSkip() = advisor.settleSkip()

    fun opened(mode: AppMode, from: HomeEvents.Origin) {
        events.modeOpened(mode, from)
        advisor.didOpen(mode)
    }

    fun tapped(button: HomeEvents.Button) = events.tapped(button)
    fun premiumTapped() = paywallEvents.homeButtonTapped(hook.value.id)
    fun openGift(): SwipeGift? = quota.collectGift()?.also { reminders.reschedule() }
    fun giftClosed(starts: Boolean) = events.giftClosed(starts, HomeEvents.GiftPlace.Home)
    fun setVaultHidden(isHidden: Boolean) = vault.lock.setHidden(isHidden)

    // The review question

    fun claimReview(): Boolean = review.claim().also { if (it) appEvents.reviewShown() }
    fun reviewAnswered(answer: ReviewPrompt.Answer) {
        review.record(answer)
        appEvents.reviewAnswered(answer.id)
    }

    fun sendFeedback(reasons: Set<FeedbackReason>, text: String) =
        appEvents.feedback(FeedbackReason.entries.filter(reasons::contains).map { it.id }, text)

    // Figures

    private fun figures(numbers: HomeNumbers?, busy: Set<AppMode>): Map<AppMode, ModeFigure> {
        val estimate = numbers?.estimate
        fun group(group: LibraryEstimate.Group?, count: Int, empty: Int?): ModeFigure? = when {
            group == null -> ModeFigure.Loading
            group.count > 0 && group.bytes > 0 -> ModeFigure.Found(strings.plural(count, group.count, group.count), group.bytes)
            else -> empty?.let { ModeFigure.Clean(strings.get(it)) }
        }

        fun scan(mode: AppMode, findings: ScanFindings?, count: Int, empty: Int): ModeFigure = when {
            mode in busy -> ModeFigure.Searching
            numbers == null -> ModeFigure.Loading
            findings == null -> ModeFigure.Unchecked
            findings.count == 0 -> ModeFigure.Clean(strings.get(empty))
            else -> ModeFigure.Found(strings.plural(count, findings.count, findings.count), findings.bytes)
        }
        return listOfNotNull(
            group(estimate?.videos, R.plurals.videos, R.string.no_videos)?.let { AppMode.SwipeVideos to it },
            // No figure when there's little to win.
            group(estimate?.compressibleVideos, R.plurals.videos, null)?.let { AppMode.CompressVideos to it },
            group(estimate?.allMotionPhotos, R.plurals.motion_photos, R.string.no_motion_photos)?.let { AppMode.LivePhotos to it },
            AppMode.SimilarPhotos to scan(AppMode.SimilarPhotos, numbers?.similar, R.plurals.groups, R.string.no_similar_photos),
            AppMode.JunkPhotos to scan(AppMode.JunkPhotos, numbers?.junk, R.plurals.photos, R.string.no_junk),
        ).toMap()
    }

    private fun highlight(quota: SwipeQuota, advice: Advice, standing: CleanupStanding?, busy: Set<AppMode>): Highlight? {
        val numbers = advice.numbers ?: return null
        // A gift, a suggestion or its undo card already has the user's attention.
        if (quota.pendingGift != null || advice.isVisible) return null
        val unavailable = buildSet {
            addAll(busy)
            if (quota.isExhausted) add(AppMode.SwipePhotos)
            if (!credits.allows(1)) addAll(listOf(AppMode.CompressPhotos, AppMode.CompressVideos, AppMode.LivePhotos))
        }
        // “All clean” in the header rules out a tile that promises space.
        val best = if (standing?.isClean == false) numbers.bestCleanup(unavailable) else null
        return when {
            best != null -> Highlight(best.first, best.second)
            AppMode.SwipePhotos in unavailable -> null
            else -> Highlight(AppMode.SwipePhotos, null)
        }
    }

    private companion object {
        const val VISITS = "home.visits"
    }
}

/**
 * What the Premium button says. It changes on its own, so it never turns into wallpaper: “Remove
 * Limit” once today's swipes are over, “Premium” on the first visits, then a benefit in turn.
 */
enum class PremiumHook(val id: String, val title: Int) {
    Premium("premium", R.string.premium_3),
    Unlimited("unlimited", R.string.no_limits),
    Similar("similar", R.string.all_similar),
    Periods("periods", R.string.by_month),
    Limit("limit", R.string.remove_limit),
    ;

    companion object {
        private val Rotation = listOf(Unlimited, Similar, Periods, Premium)
        private const val INTRO_VISITS = 3

        fun current(isExhausted: Boolean, visit: Int): PremiumHook = when {
            isExhausted -> Limit
            visit < INTRO_VISITS -> Premium
            else -> Rotation[(visit - INTRO_VISITS) % Rotation.size]
        }
    }
}
