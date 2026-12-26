package com.cleanme.core.premium

import com.cleanme.core.common.KeyValueStore
import com.cleanme.core.common.LaunchFlags
import javax.inject.Inject
import javax.inject.Singleton
import kotlin.time.Duration.Companion.hours

/**
 * When the paywall comes up on its own, and when the gift follows it.
 *
 * - **Every launch** opens the paywall over Home, except the first: that one ends onboarding with it.
 * - **The gift** (the month, for an hour) follows the first closed paywall of every third launch,
 *   starting with the second: launches 2, 5, 8, 11…
 */
@Singleton
class PaywallSchedule @Inject constructor(private val store: KeyValueStore, private val flags: LaunchFlags) {
    var launches: Int = store.int(LAUNCHES) ?: 0
        private set
    private var isLaunchPaywallClaimed = false
    private var isGiftClaimed = false

    /** Counts this launch. Call once, at launch. */
    fun recordLaunch() {
        if ("resetPaywallSchedule" in flags) launches = 0
        launches++
        store.put(LAUNCHES, launches)
    }

    val isGiftLaunch: Boolean
        get() = "giftLaunch" in flags ||
            launches >= FIRST_GIFT_LAUNCH && (launches - FIRST_GIFT_LAUNCH) % GIFT_EVERY_LAUNCHES == 0

    /** Whether Home opens the paywall now: once per launch, past onboarding, without Premium. */
    fun claimLaunchPaywall(onboardingCompleted: Boolean, isPremium: Boolean): Boolean {
        if (isLaunchPaywallClaimed) return false
        isLaunchPaywallClaimed = true
        return "noLaunchPaywall" !in flags && onboardingCompleted && !isPremium
    }

    /** A paywall was closed without buying. Returns whether the gift comes next: on a gift launch, once. */
    fun claimGift(isAvailable: Boolean): Boolean {
        if (!isAvailable || !isGiftLaunch || isGiftClaimed) return false
        isGiftClaimed = true
        return true
    }

    companion object {
        const val FIRST_GIFT_LAUNCH = 2
        const val GIFT_EVERY_LAUNCHES = 3

        /** How long the gift lasts on screen before it burns. */
        val GiftLifetime = 1.hours
        private const val LAUNCHES = "paywall.launches"
    }
}
