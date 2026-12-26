package com.cleanme.app

import android.os.Bundle
import com.cleanme.core.analytics.AppAnalytics
import com.cleanme.core.common.AppLifecycle
import com.cleanme.core.common.ApplicationScope
import com.cleanme.core.common.BuildInfo
import com.cleanme.core.common.LaunchFlags
import com.cleanme.core.data.activity.ActivityLog
import com.cleanme.core.data.reminders.ReminderScheduler
import com.cleanme.core.data.settings.OnboardingStore
import com.cleanme.core.data.swipe.SwipeLimitsSource
import com.cleanme.core.jobs.JobKeeper
import com.cleanme.core.premium.PaywallSchedule
import com.cleanme.core.premium.PremiumAccess
import dagger.Lazy
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.launch

/**
 * What has to run once per launch, in this order. Started by the main screen rather than by the
 * process: a reminder or a file shared from the gallery wakes the process too, and that's no launch.
 */
@Singleton
class AppStartup @Inject constructor(
    private val flags: LaunchFlags,
    private val build: BuildInfo,
    private val lifecycle: AppLifecycle,
    // Lazy: most of these read the launch flags as they are made.
    private val onboarding: Lazy<OnboardingStore>,
    private val analytics: Lazy<AppAnalytics>,
    private val premium: Lazy<PremiumAccess>,
    private val schedule: Lazy<PaywallSchedule>,
    private val limits: Lazy<SwipeLimitsSource>,
    private val jobs: Lazy<JobKeeper>,
    private val reminders: Lazy<ReminderScheduler>,
    private val activity: Lazy<ActivityLog>,
    @param:ApplicationScope private val scope: CoroutineScope,
) {
    private var isStarted = false

    /** [extras] of the intent the app was opened with; debug builds take their switches from there. */
    fun start(extras: Bundle?) {
        if (isStarted) return
        isStarted = true
        if (build.isDebug && extras != null) {
            @Suppress("DEPRECATION")
            flags.load(extras.keySet().associateWith { extras.get(it).toString() })
            if ("resetOnboarding" in flags) onboarding.get().reset()
        }
        premium.get().start()
        schedule.get().recordLaunch()
        limits.get().start()
        jobs.get().install()
        reminders.get().install()
        activity.get().install(lifecycle)
        lifecycle.add(object : AppLifecycle.Listener {
            override fun onForeground() = analytics.get().appDidOpen()
            override fun onBackground() = analytics.get().appDidLeave()
        })
        // Bought Premium: the gift reminders already planned are no longer true.
        scope.launch { premium.get().premium.drop(1).collect { reminders.get().reschedule() } }
    }
}
