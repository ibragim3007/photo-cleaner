package com.cleanme.feature.paywall

import android.app.Activity
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.cleanme.core.analysis.BestPhotos
import com.cleanme.core.analytics.PaywallEvents
import com.cleanme.core.common.AppTime
import com.cleanme.core.data.advice.HomeAdvisor
import com.cleanme.core.data.cleanup.CleanupStanding
import com.cleanme.core.data.library.LibraryMeasurements
import com.cleanme.core.data.settings.AppLinks
import com.cleanme.core.data.swipe.CompressCredits
import com.cleanme.core.data.swipe.SwipeLimitsSource
import com.cleanme.core.media.DeviceStorage
import com.cleanme.core.media.MediaAccess
import com.cleanme.core.media.MediaLibrary
import com.cleanme.core.model.PaywallSource
import com.cleanme.core.model.PaywallSubject
import com.cleanme.core.model.PhotoAccess
import com.cleanme.core.model.Picture
import com.cleanme.core.premium.BillingError
import com.cleanme.core.premium.OfferState
import com.cleanme.core.premium.PaywallSchedule
import com.cleanme.core.premium.PremiumAccess
import com.cleanme.core.premium.PremiumOffer
import com.cleanme.core.premium.PremiumPlan
import com.cleanme.core.premium.PurchaseOutcome
import com.cleanme.core.premium.RestoreOutcome
import com.cleanme.core.premium.message
import com.cleanme.core.resources.R
import com.cleanme.core.resources.Strings
import dagger.assisted.Assisted
import dagger.assisted.AssistedFactory
import dagger.assisted.AssistedInject
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.delay
import kotlinx.coroutines.async
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

/** The pages of the paywall that ends onboarding, told with the user's own photos. */
enum class PaywallPage(val id: String) { Found("found"), Result("result"), Plans("plans") }

enum class PaywallStage { Main, Gift }

data class PaywallUiState(
    val source: PaywallSource,
    val stage: PaywallStage = PaywallStage.Main,
    val access: PhotoAccess = PhotoAccess.Full,
    /** `null` while the library is being measured. */
    val insights: PaywallInsights? = null,
    /** The user's good photos; `null` while they're being picked. */
    val best: List<Picture>? = null,
    /** What the user was about to clean, compress or sort. */
    val subjectPhotos: List<Picture> = emptyList(),
    val offer: PremiumOffer? = null,
    val offerError: BillingError? = null,
    val selectedPlan: String? = null,
    val isWorking: Boolean = false,
    /** What happened to a purchase, over the button. */
    val note: String? = null,
    /** Set once the gift is open: when it burns. */
    val giftDeadline: Long? = null,
    val isFinished: Boolean = false,
) {
    /** Premium cleans the whole library: with a part of it in view there's nothing to sell. */
    val needsAccess: Boolean get() = access != PhotoAccess.Full
    val plan: PremiumPlan? get() = offer?.let { offer -> offer.paywallPlans.firstOrNull { it.id == selectedPlan } ?: offer.best }
    val isOnboarding: Boolean get() = source == PaywallSource.Onboarding
    val hasFindings: Boolean get() = insights?.hasFindings == true

    /** Rounded as on Home; onboarding repeats its own report to the digit. */
    val reclaimable: Long get() = (insights?.reclaimable ?: 0).let { if (isOnboarding) it else CleanupStanding.rounded(it) }
}

@HiltViewModel(assistedFactory = PaywallViewModel.Factory::class)
class PaywallViewModel @AssistedInject constructor(
    @Assisted private val source: PaywallSource,
    @Assisted private val subject: PaywallSubject?,
    private val premium: PremiumAccess,
    private val schedule: PaywallSchedule,
    private val events: PaywallEvents,
    private val measurements: LibraryMeasurements,
    private val advisor: HomeAdvisor,
    private val bestPhotos: BestPhotos,
    private val library: MediaLibrary,
    private val time: AppTime,
    private val strings: Strings,
    val mediaAccess: MediaAccess,
    val links: AppLinks,
    val credits: CompressCredits,
    val limits: SwipeLimitsSource,
) : ViewModel() {
    @AssistedFactory
    interface Factory {
        fun create(source: PaywallSource, subject: PaywallSubject?): PaywallViewModel
    }

    private val flow = MutableStateFlow(PaywallUiState(source, access = mediaAccess.current))
    val state: StateFlow<PaywallUiState> = flow.asStateFlow()

    /** The plans came up: at once, or on the last page in onboarding. */
    private var showsPlans = source != PaywallSource.Onboarding
    private var hasTrackedImpression = false

    init {
        events.begin()
        if (subject != null) viewModelScope.launch {
            val photos = library.snapshot().items(subject.ids).map { Picture.Library(it) }
            flow.update { it.copy(subjectPhotos = photos) }
        }
        if (flow.value.needsAccess) events.accessGateShown(source, flow.value.access) else {
            events.shown(source)
            measure()
        }
        viewModelScope.launch { mediaAccess.access.collect(::accessChanged) }
        viewModelScope.launch {
            premium.offerState.collect { offer ->
                flow.update { it.copy(offer = (offer as? OfferState.Loaded)?.offer ?: it.offer, offerError = (offer as? OfferState.Failed)?.error) }
                trackImpression()
            }
        }
        // A pending purchase that went through, or Premium bought on another device.
        viewModelScope.launch { premium.premium.collect { if (it) finish() } }
        loadOffer()
    }

    private fun accessChanged(access: PhotoAccess) {
        val wasLocked = flow.value.needsAccess
        flow.update { it.copy(access = access) }
        if (!wasLocked || flow.value.needsAccess) return
        events.accessGranted(source)
        events.shown(source)
        measure()
        trackImpression()
    }

    private fun measure() {
        viewModelScope.launch {
            val estimate = measurements.estimate()
            val storage = DeviceStorage.current()
            val numbers = if (source == PaywallSource.Onboarding) null else advisor.advice.value.numbers
            val insights = if (numbers != null) PaywallInsights.home(numbers.copy(estimate = estimate), storage, strings) else PaywallInsights.of(estimate, storage, strings)
            flow.update { it.copy(insights = insights) }
            // A locked action shows its own photos.
            if (subject != null) return@launch
            // The page with the price shouldn't stand without photos for long.
            val clutter = (estimate.samples.series.drop(1) + estimate.samples.motionPhotos).mapNotNull { (it.picture as? Picture.Library)?.item?.id }.toSet()
            val best = estimate.samples.best.map { it.picture }.ifEmpty {
                val remembered = bestPhotos.remembered(clutter)
                // Goes on even with photos to show: it's the pick for the next launch.
                val pick = viewModelScope.async { bestPhotos.pick(clutter) }
                remembered.ifEmpty { withTimeoutOrNull(6000) { pick.await() }.orEmpty() }.map { Picture.Library(it) }
            }
            flow.update { it.copy(best = best.ifEmpty { estimate.samples.recent.map { sample -> sample.picture } }) }
        }
    }

    fun loadOffer() {
        viewModelScope.launch { premium.loadOffer() }
    }

    fun pageShown(page: PaywallPage) {
        events.step(page.id, source)
        if (page != PaywallPage.Plans) return
        showsPlans = true
        trackImpression()
    }

    /** Once per presentation, as soon as the plans are on screen. */
    private fun trackImpression() {
        val offer = flow.value.offer ?: return
        if (hasTrackedImpression || !showsPlans || flow.value.needsAccess) return
        hasTrackedImpression = true
        events.plansShown(source, offer.offeringId)
        premium.trackImpression(offer)
    }

    fun select(plan: PremiumPlan) = flow.update { it.copy(selectedPlan = plan.id) }
    fun otherPlansShown() {
        flow.update { it.copy(note = null) }
        events.otherPlansShown(source)
    }

    /** Back on the page the offer is the best plan again. */
    fun otherPlansClosed() = flow.update { it.copy(selectedPlan = null, note = null) }

    fun purchase(activity: Activity, plan: PremiumPlan, isOtherPlans: Boolean) {
        val offering = flow.value.offer?.offeringId ?: return
        if (!premium.canPurchase) return flow.update { it.copy(note = strings.get(R.string.purchases_arent_available_in_this_build)) }
        val place = if (flow.value.stage == PaywallStage.Gift) PaywallEvents.Place.Gift else if (isOtherPlans) PaywallEvents.Place.OtherPlans else PaywallEvents.Place.Page
        fun log(step: PaywallEvents.Purchase) = events.purchase(step, source, plan.productId, offering, place)
        log(PaywallEvents.Purchase.Tapped)
        flow.update { it.copy(isWorking = true, note = null) }
        viewModelScope.launch {
            val outcome = premium.purchase(activity, plan)
            flow.update { it.copy(isWorking = false) }
            when (outcome) {
                PurchaseOutcome.Unlocked -> {
                    log(PaywallEvents.Purchase.Done)
                    finish()
                }
                PurchaseOutcome.Cancelled -> log(PaywallEvents.Purchase.Cancelled)
                PurchaseOutcome.Pending -> {
                    log(PaywallEvents.Purchase.Pending)
                    flow.update { it.copy(note = strings.get(R.string.your_purchase_is_awaiting_approval_premium)) }
                }
                is PurchaseOutcome.Failed -> {
                    log(PaywallEvents.Purchase.Failed)
                    flow.update { it.copy(note = strings.get(outcome.error.message)) }
                }
            }
        }
    }

    fun restore() {
        flow.update { it.copy(isWorking = true, note = null) }
        viewModelScope.launch {
            val outcome = premium.restore()
            flow.update { it.copy(isWorking = false) }
            when (outcome) {
                RestoreOutcome.Unlocked -> {
                    events.restored(source)
                    finish()
                }
                RestoreOutcome.NothingFound -> flow.update { it.copy(note = strings.get(R.string.no_purchases_found)) }
                is RestoreOutcome.Failed -> flow.update { it.copy(note = strings.get(outcome.error.message)) }
            }
        }
    }

    /** The cross: on a gift launch it leads to the gift, otherwise out. */
    fun close() {
        val state = flow.value
        val gift = state.offer?.giftPlan
        when {
            state.stage == PaywallStage.Gift -> {
                events.dismissed(source, gift = true)
                finish()
            }
            // Closed at the gate: the gift waits for a paywall that can sell it.
            state.needsAccess -> {
                events.accessGateDismissed(source, state.access)
                finish()
            }
            gift != null && schedule.claimGift(isAvailable = true) -> {
                events.giftShown(source, gift.productId, state.offer.offeringId)
                flow.update { it.copy(stage = PaywallStage.Gift, note = null, giftDeadline = null) }
            }
            else -> {
                events.dismissed(source, gift = false)
                finish()
            }
        }
    }

    fun giftOpened() = events.giftOpened(source)

    /** The hour starts once the offer can be read, and then it really goes away. */
    fun giftRevealed() {
        val life = PaywallSchedule.GiftLifetime.inWholeMilliseconds
        flow.update { it.copy(giftDeadline = time.millis() + life) }
        viewModelScope.launch {
            delay(life)
            while (flow.value.isWorking) delay(1000)
            if (flow.value.isFinished) return@launch
            events.giftExpired(source)
            finish()
        }
    }

    private fun finish() = flow.update { it.copy(isFinished = true) }
}
