package com.cleanme.core.premium

import android.app.Activity
import kotlinx.coroutines.flow.Flow

enum class BillingError {
    Network, NotAllowed, PlanUnavailable, Store, InProgress, OtherAccount, NotActiveYet, Unavailable, NoPlans, Unknown;
}

/** How a purchase ended. */
sealed interface PurchaseOutcome {
    data object Unlocked : PurchaseOutcome

    /** The user closed the store's sheet: nothing to say. */
    data object Cancelled : PurchaseOutcome

    /** Waiting for a bank or a parent: Premium turns on by itself once it goes through. */
    data object Pending : PurchaseOutcome
    data class Failed(val error: BillingError) : PurchaseOutcome
}

sealed interface RestoreOutcome {
    data object Unlocked : RestoreOutcome
    data object NothingFound : RestoreOutcome
    data class Failed(val error: BillingError) : RestoreOutcome
}

class BillingException(val error: BillingError) : Exception(error.name)

/** The store behind Premium. RevenueCat in the app, a stand-in in tests and without a key. */
interface BillingGateway {
    val isAvailable: Boolean

    /** The anonymous ID of this customer. */
    val customerId: String?

    /** Every change of the entitlement: purchases, renewals, expiries, refunds, other devices. */
    val entitlement: Flow<Boolean>
    fun start()
    fun setAttribute(key: String, value: String)

    @Throws(BillingException::class)
    suspend fun offer(): PremiumOffer
    suspend fun purchase(activity: Activity, plan: PremiumPlan): PurchaseOutcome
    suspend fun restore(): RestoreOutcome

    /** Reports that the paywall is on screen; experiments compare conversions by it. */
    fun trackImpression(offeringId: String)
}

/** No key in this build: Premium can't be bought, everything else works. */
object UnavailableBilling : BillingGateway {
    override val isAvailable = false
    override val customerId: String? = null
    override val entitlement: Flow<Boolean> = kotlinx.coroutines.flow.emptyFlow()
    override fun start() = Unit
    override fun setAttribute(key: String, value: String) = Unit
    override suspend fun offer(): PremiumOffer = throw BillingException(BillingError.Unavailable)
    override suspend fun purchase(activity: Activity, plan: PremiumPlan) = PurchaseOutcome.Failed(BillingError.Unavailable)
    override suspend fun restore() = RestoreOutcome.Failed(BillingError.Unavailable)
    override fun trackImpression(offeringId: String) = Unit
}
