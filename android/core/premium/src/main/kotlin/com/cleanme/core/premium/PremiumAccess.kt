package com.cleanme.core.premium

import android.app.Activity
import com.cleanme.core.analytics.AppAnalytics
import com.cleanme.core.common.ApplicationScope
import com.cleanme.core.common.BuildInfo
import com.cleanme.core.common.KeyValueStore
import com.cleanme.core.common.LaunchFlags
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import javax.inject.Inject
import javax.inject.Singleton

/** The paywall's plans as they load. */
sealed interface OfferState {
    data object Loading : OfferState
    data class Loaded(val offer: PremiumOffer) : OfferState
    data class Failed(val error: BillingError) : OfferState
}

/** Whether the user has Premium. What most of the app needs to know. */
interface PremiumStatus {
    val premium: StateFlow<Boolean>
    val isPremium: Boolean get() = premium.value
}

/** A fixed answer, for tests. */
class FixedPremium(isOn: Boolean = false) : PremiumStatus {
    override val premium = MutableStateFlow(isOn)
}

/**
 * Whether the user has Premium, and the one way to buy it.
 *
 * Premium is the active `clean_me_pro` entitlement in RevenueCat. The last known value is kept, so
 * the app starts in the right mode before the store answers.
 */
@Singleton
class PremiumAccess @Inject constructor(
    private val billing: BillingGateway,
    private val store: KeyValueStore,
    private val analytics: AppAnalytics,
    private val build: BuildInfo,
    private val flags: LaunchFlags,
    @param:ApplicationScope private val scope: CoroutineScope,
) : PremiumStatus {
    private val state = MutableStateFlow(store.boolean(KEY) ?: false)
    override val premium: StateFlow<Boolean> = state.asStateFlow()

    private val offerFlow = MutableStateFlow<OfferState>(OfferState.Loading)
    val offerState: StateFlow<OfferState> = offerFlow.asStateFlow()

    /** Wins over the entitlement: debug flags, tester builds. */
    private var forced: Boolean? = null
    private var isStarted = false

    /** Whether buying can work in this build. */
    val canPurchase: Boolean get() = billing.isAvailable || isDemo
    private val isDemo get() = build.isDebug && "demoPaywall" in flags

    /** Starts the store and follows the entitlement. Call once, at launch. */
    fun start() {
        if (isStarted) return
        isStarted = true
        if (build.forcePremium) forced = true
        if (build.isDebug) {
            if ("premium" in flags) forced = true
            if ("free" in flags) forced = false
        }
        forced?.let { state.value = it }
        analytics.isPremium = { isPremium }
        analytics.revenueCatId = { billing.customerId }
        billing.start()
        linkAnalytics()
        scope.launch { billing.entitlement.collect(::setEntitled) }
        // Warms the paywall up, so it opens with prices.
        scope.launch { loadOffer() }
    }

    /**
     * Tells RevenueCat which install in our analytics this customer is, so renewals and refunds find
     * their way to it. Call again once the install changes.
     */
    fun linkAnalytics() {
        analytics.linkId?.let { billing.setAttribute(INSTALL_ATTRIBUTE, it) }
    }

    private fun setEntitled(isOn: Boolean) {
        store.put(KEY, isOn)
        state.value = forced ?: isOn
    }

    /** Debug switch for trying both modes; the next launch goes back to the real entitlement. */
    fun setForTesting(isOn: Boolean) {
        check(build.isDebug)
        forced = isOn
        state.value = isOn
    }

    /** Loads the plans chosen for this user. The last good offer stays up if a refresh fails. */
    suspend fun loadOffer(): PremiumOffer? {
        if (isDemo) return PremiumOffer.Demo.also { offerFlow.value = OfferState.Loaded(it) }
        val loaded = (offerFlow.value as? OfferState.Loaded)?.offer
        if (loaded == null) offerFlow.value = OfferState.Loading
        return try {
            billing.offer().also { offerFlow.value = OfferState.Loaded(it) }
        } catch (failure: BillingException) {
            if (loaded == null) offerFlow.value = OfferState.Failed(failure.error)
            loaded
        }
    }

    fun trackImpression(offer: PremiumOffer) = billing.trackImpression(offer.offeringId)

    suspend fun purchase(activity: Activity, plan: PremiumPlan): PurchaseOutcome {
        val outcome = billing.purchase(activity, plan)
        if (outcome == PurchaseOutcome.Unlocked) setEntitled(true)
        return outcome
    }

    suspend fun restore(): RestoreOutcome {
        val outcome = billing.restore()
        if (outcome == RestoreOutcome.Unlocked) setEntitled(true)
        return outcome
    }

    companion object {
        private const val KEY = "premium.isActive"
        const val INSTALL_ATTRIBUTE = "analytics_install_id"
    }
}
