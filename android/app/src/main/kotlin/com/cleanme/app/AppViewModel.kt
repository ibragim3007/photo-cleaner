package com.cleanme.app

import android.content.Intent
import androidx.lifecycle.ViewModel
import com.cleanme.core.analytics.HomeEvents
import com.cleanme.core.common.KeyValueStore
import com.cleanme.core.data.activity.ActivityLog
import com.cleanme.core.data.reminders.ReminderWorker
import com.cleanme.core.data.settings.OnboardingStore
import com.cleanme.core.data.swipe.SwipePeriod
import com.cleanme.core.jobs.BackgroundJobs
import com.cleanme.core.media.SystemPrompts
import com.cleanme.core.model.AppMode
import com.cleanme.core.premium.PaywallSchedule
import com.cleanme.core.premium.PremiumAccess
import com.cleanme.core.ui.SeenFlags
import com.cleanme.core.vault.VaultLibrary
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/** What the root needs from the layers below. */
@HiltViewModel
class AppViewModel @Inject constructor(
    store: KeyValueStore,
    private val premiumAccess: PremiumAccess,
    private val schedule: PaywallSchedule,
    private val onboarding: OnboardingStore,
    private val activity: ActivityLog,
    private val events: HomeEvents,
    val vault: VaultLibrary,
    val jobs: BackgroundJobs,
    val prompts: SystemPrompts,
) : ViewModel() {
    val isOnboarded: StateFlow<Boolean> = onboarding.completed
    val isPremium: StateFlow<Boolean> = premiumAccess.premium
    val seen = SeenFlags(store)

    /** Where a tapped reminder leads; taken once by the root. */
    private val requested = MutableStateFlow<Route?>(null)
    val request: StateFlow<Route?> = requested.asStateFlow()

    fun opened(intent: Intent) {
        if (!onboarding.isCompleted || !intent.hasExtra(ReminderWorker.EXTRA_ROUTE)) return
        val mode = ReminderWorker.mode(intent)
        if (mode != null) events.modeOpened(mode, HomeEvents.Origin.Notification)
        requested.value = if (mode == null) Route.Home else {
            Route.Mode(mode, if (intent.getBooleanExtra(ReminderWorker.EXTRA_OLD_SCREENSHOTS, false)) SwipePeriod.OldScreenshots else null)
        }
    }

    fun requestTaken() {
        requested.value = null
    }

    fun modeShown(mode: AppMode) = activity.opened(mode)

    /** Whether Home opens with the paywall now. */
    fun claimLaunchPaywall(): Boolean = schedule.claimLaunchPaywall(onboarding.isCompleted, premiumAccess.isPremium)
}
