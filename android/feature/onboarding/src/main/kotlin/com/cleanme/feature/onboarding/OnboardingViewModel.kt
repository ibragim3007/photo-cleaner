package com.cleanme.feature.onboarding

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.cleanme.core.analysis.BestPhotos
import com.cleanme.core.analytics.OnboardingEvents
import com.cleanme.core.common.LaunchFlags
import com.cleanme.core.data.library.LibraryBreakdown
import com.cleanme.core.data.library.LibraryEstimate
import com.cleanme.core.data.library.LibraryMeasurements
import com.cleanme.core.data.reminders.Reminder
import com.cleanme.core.data.reminders.ReminderScheduler
import com.cleanme.core.data.settings.AppLinks
import com.cleanme.core.data.settings.OnboardingStore
import com.cleanme.core.media.MediaAccess
import com.cleanme.core.media.MediaLibrary
import com.cleanme.core.model.MediaItem
import com.cleanme.core.model.Picture
import com.cleanme.core.premium.PremiumAccess
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlin.coroutines.resume
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.launch

/** Where the first launch is, and what its pages need. */
@HiltViewModel
class OnboardingViewModel @Inject constructor(
    private val store: OnboardingStore,
    private val premium: PremiumAccess,
    private val measurements: LibraryMeasurements,
    private val bestPhotos: BestPhotos,
    private val library: MediaLibrary,
    private val reminders: ReminderScheduler,
    private val flags: LaunchFlags,
    val access: MediaAccess,
    val links: AppLinks,
    val events: OnboardingEvents,
) : ViewModel() {
    data class Report(val breakdown: LibraryBreakdown, val estimate: LibraryEstimate)

    private val current = MutableStateFlow(firstStep())
    val step: StateFlow<OnboardingStep> = current.asStateFlow()

    /** `null` while the library is being looked through. */
    private val measured = MutableStateFlow<Report?>(null)
    val report: StateFlow<Report?> = measured.asStateFlow()

    /** The user's good photos; `null` while they're being picked. */
    private val picked = MutableStateFlow<List<Picture>?>(null)
    val best: StateFlow<List<Picture>?> = picked.asStateFlow()

    /** Tips made of the user's real numbers; `null` until they're known. */
    private val tips = MutableStateFlow<List<Reminder>?>(null)
    val banners: StateFlow<List<Reminder>?> = tips.asStateFlow()
    private var measuring: Job? = null

    init {
        // Closed on photo access, open on the report: access was turned on in the settings meanwhile.
        if (current.value == OnboardingStep.Library && store.step == OnboardingStep.Photos.id) {
            events.photoAccessAnswered(access.current, OnboardingEvents.AccessOrigin.Settings)
            store.step = OnboardingStep.Library.id
        }
        viewModelScope.launch { current.collect { events.shown(it.id) } }
    }

    private fun firstStep(): OnboardingStep = OnboardingStep.entries.firstOrNull { it.id == flags.string("onboardingStep") }
        ?: OnboardingStep.resume(store.step, access.current, premium.isPremium)

    private fun go(to: OnboardingStep, isSaved: Boolean = true) {
        if (isSaved && OnboardingStep.isSaved(to)) store.step = to.id
        current.value = to
    }

    /** The page [from] is done. A second tap while it leaves changes nothing. */
    fun next(from: OnboardingStep) {
        if (current.value != from) return
        when (from) {
            OnboardingStep.Welcome -> go(OnboardingStep.Features)
            OnboardingStep.Features -> go(OnboardingStep.Privacy)
            OnboardingStep.Privacy -> go(OnboardingStep.Photos)
            // The report and the swipes need the library: without access both are skipped, and access
            // stays the saved step, so turned on later it still leads to the report.
            OnboardingStep.Photos -> if (access.current.isGranted) go(OnboardingStep.Library) else showPaywall(isSaved = false)
            OnboardingStep.Library -> if ((report.value?.breakdown?.photoCount ?: 0) > 0) go(OnboardingStep.Tour) else showPaywall()
            OnboardingStep.Tour -> showPaywall()
            OnboardingStep.Paywall -> go(OnboardingStep.Notifications)
            OnboardingStep.Notifications -> {
                events.finished()
                store.complete()
            }
        }
    }

    /** Premium next; someone who already has it goes straight on. */
    private fun showPaywall(isSaved: Boolean = true) {
        if (premium.isPremium) events.paywallSkipped()
        go(if (premium.isPremium) OnboardingStep.Notifications else OnboardingStep.Paywall, isSaved)
    }

    suspend fun recentPhotos(count: Int): List<MediaItem> = library.snapshot().photos.take(count)

    /** Starts early, the moment access is granted: the report and the banners are ready on arrival. */
    fun measure() {
        if (measuring?.isActive == true || measured.value != null || !access.current.isGranted) return
        measuring = viewModelScope.launch {
            val estimate = measurements.estimate()
            measured.value = Report(measurements.breakdown(), estimate)
            launch { tips.value = reminders.currentTips() }
            val clutter = (estimate.samples.series.drop(1) + estimate.samples.motionPhotos).mapNotNull { (it.picture as? Picture.Library)?.item?.id }.toSet()
            picked.value = estimate.samples.best.map { it.picture }.ifEmpty { bestPhotos.pick(clutter).map { Picture.Library(it) } }
        }
    }

    fun notificationsAllowed(): Boolean = reminders.isAllowed
    fun notificationsAnswered(answer: OnboardingEvents.NotificationsAnswer) = events.notificationsAnswered(answer)
}
