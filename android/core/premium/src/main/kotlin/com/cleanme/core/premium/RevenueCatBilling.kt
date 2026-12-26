package com.cleanme.core.premium

import android.app.Activity
import android.content.Context
import com.revenuecat.purchases.CustomerInfo
import com.revenuecat.purchases.LogLevel
import com.revenuecat.purchases.Offering
import com.revenuecat.purchases.Package
import com.revenuecat.purchases.PurchaseParams
import com.revenuecat.purchases.Purchases
import com.revenuecat.purchases.PurchasesConfiguration
import com.revenuecat.purchases.PurchasesErrorCode
import com.revenuecat.purchases.PurchasesException
import com.revenuecat.purchases.PurchasesTransactionException
import com.revenuecat.purchases.awaitCustomerInfo
import com.revenuecat.purchases.awaitOfferings
import com.revenuecat.purchases.awaitPurchase
import com.revenuecat.purchases.awaitRestore
import com.revenuecat.purchases.interfaces.UpdatedCustomerInfoListener
import com.revenuecat.purchases.models.Period
import com.revenuecat.purchases.models.StoreProduct
import com.revenuecat.purchases.paywalls.events.CustomPaywallImpressionParams
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.launch

/** Premium through RevenueCat and Google Play Billing. */
internal class RevenueCatBilling(
    private val context: Context,
    /** The public SDK key. It ships inside the app by design. */
    private val apiKey: String,
    private val isDebug: Boolean,
) : BillingGateway {
    private var offerings: Map<String, Offering> = emptyMap()
    private var packages: Map<String, Package> = emptyMap()

    override val isAvailable: Boolean get() = Purchases.isConfigured
    override val customerId: String? get() = if (isAvailable) Purchases.sharedInstance.appUserID else null

    override fun start() {
        if (isAvailable) return
        if (isDebug) Purchases.logLevel = LogLevel.DEBUG
        Purchases.configure(PurchasesConfiguration.Builder(context, apiKey).build())
    }

    override val entitlement: Flow<Boolean> = callbackFlow {
        val purchases = Purchases.sharedInstance
        purchases.updatedCustomerInfoListener = UpdatedCustomerInfoListener { trySend(it.hasPremium) }
        launch { runCatching { purchases.awaitCustomerInfo() }.onSuccess { send(it.hasPremium) } }
        awaitClose { purchases.updatedCustomerInfoListener = null }
    }

    override fun setAttribute(key: String, value: String) {
        if (isAvailable) Purchases.sharedInstance.setAttributes(mapOf(key to value))
    }

    override suspend fun offer(): PremiumOffer {
        val loaded = try {
            Purchases.sharedInstance.awaitOfferings()
        } catch (failure: PurchasesException) {
            throw BillingException(failure.code.toBillingError())
        }
        val fallback = loaded.all[FALLBACK_OFFERING]
        // The one RevenueCat made current for this user (an experiment's variant), else `default`.
        val offering = listOf(loaded.current, fallback).firstOrNull { it != null && it.plans().isNotEmpty() }
            ?: throw BillingException(BillingError.NoPlans)
        offerings = loaded.all + (offering.identifier to offering)
        packages = listOfNotNull(fallback, offering).flatMap { it.availablePackages }.associateBy { it.product.id }
        return PremiumOffer.of(
            offering.identifier, offering.plans(),
            giftFallback = if (fallback == null || fallback.identifier == offering.identifier) emptyList() else fallback.plans(),
        ) ?: throw BillingException(BillingError.NoPlans)
    }

    override suspend fun purchase(activity: Activity, plan: PremiumPlan): PurchaseOutcome {
        val item = packages[plan.productId] ?: return PurchaseOutcome.Failed(BillingError.PlanUnavailable)
        return try {
            val result = Purchases.sharedInstance.awaitPurchase(PurchaseParams.Builder(activity, item).build())
            if (result.customerInfo.hasPremium) PurchaseOutcome.Unlocked else PurchaseOutcome.Failed(BillingError.NotActiveYet)
        } catch (failure: PurchasesTransactionException) {
            when {
                failure.userCancelled || failure.code == PurchasesErrorCode.PurchaseCancelledError -> PurchaseOutcome.Cancelled
                failure.code == PurchasesErrorCode.PaymentPendingError -> PurchaseOutcome.Pending
                else -> PurchaseOutcome.Failed(failure.code.toBillingError())
            }
        }
    }

    override suspend fun restore(): RestoreOutcome = try {
        if (Purchases.sharedInstance.awaitRestore().hasPremium) RestoreOutcome.Unlocked else RestoreOutcome.NothingFound
    } catch (failure: PurchasesException) {
        RestoreOutcome.Failed(failure.code.toBillingError())
    }

    override fun trackImpression(offeringId: String) {
        val offering = offerings[offeringId] ?: return
        Purchases.sharedInstance.trackCustomPaywallImpression(CustomPaywallImpressionParams(PAYWALL_ID, offering))
    }

    private val CustomerInfo.hasPremium: Boolean get() = entitlements[ENTITLEMENT]?.isActive == true

    private fun Offering.plans(): List<PremiumPlan> = availablePackages.mapNotNull { plan(it.identifier, it.product) }

    /** `null` for anything that isn't a subscription. */
    private fun plan(id: String, product: StoreProduct): PremiumPlan? {
        val period = product.period?.toPremium() ?: return null
        // Google Play only returns offers this account can still get.
        val option = product.defaultOption
        val free = option?.freePhase
        val intro = option?.introPhase
        return PremiumPlan(
            id = id, productId = product.id, period = period,
            priceMicros = product.price.amountMicros, priceText = product.price.formatted, currency = product.price.currencyCode,
            intro = when {
                free != null -> free.billingPeriod.toPremium()?.let(PremiumIntro::FreeTrial)
                intro != null -> intro.billingPeriod.toPremium()?.let {
                    PremiumIntro.Paid(intro.price.formatted, it, intro.billingCycleCount ?: 1)
                }
                else -> null
            },
        )
    }

    private fun Period.toPremium(): PremiumPeriod? = when (unit) {
        Period.Unit.DAY -> if (value % 7 == 0) PremiumPeriod(value / 7, PremiumPeriod.Unit.Week) else PremiumPeriod(value, PremiumPeriod.Unit.Day)
        Period.Unit.WEEK -> PremiumPeriod(value, PremiumPeriod.Unit.Week)
        Period.Unit.MONTH -> PremiumPeriod(value, PremiumPeriod.Unit.Month)
        Period.Unit.YEAR -> PremiumPeriod(value, PremiumPeriod.Unit.Year)
        Period.Unit.UNKNOWN -> null
    }

    private fun PurchasesErrorCode.toBillingError() = when (this) {
        PurchasesErrorCode.NetworkError -> BillingError.Network
        PurchasesErrorCode.PurchaseNotAllowedError -> BillingError.NotAllowed
        PurchasesErrorCode.ProductNotAvailableForPurchaseError, PurchasesErrorCode.ConfigurationError,
        PurchasesErrorCode.IneligibleError -> BillingError.PlanUnavailable
        PurchasesErrorCode.StoreProblemError -> BillingError.Store
        PurchasesErrorCode.OperationAlreadyInProgressError -> BillingError.InProgress
        PurchasesErrorCode.ReceiptAlreadyInUseError -> BillingError.OtherAccount
        else -> BillingError.Unknown
    }

    private companion object {
        /** The entitlement every Premium product unlocks. */
        const val ENTITLEMENT = "clean_me_pro"
        const val FALLBACK_OFFERING = "default"

        /** How our own paywall is named in RevenueCat's impression events. */
        const val PAYWALL_ID = "cleanme_paywall"
    }
}
