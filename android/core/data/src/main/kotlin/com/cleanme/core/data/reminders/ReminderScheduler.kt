package com.cleanme.core.data.reminders

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.work.CoroutineWorker
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import androidx.work.workDataOf
import com.cleanme.core.common.AppLifecycle
import com.cleanme.core.common.AppTime
import com.cleanme.core.common.ApplicationScope
import com.cleanme.core.data.cleanup.TrashLedger
import com.cleanme.core.data.library.LibraryMeasurements
import com.cleanme.core.data.settings.OnboardingStore
import com.cleanme.core.data.swipe.DailySwipeQuota
import com.cleanme.core.media.DeviceStorage
import com.cleanme.core.model.AppMode
import com.cleanme.core.resources.R
import com.cleanme.core.resources.Strings
import dagger.hilt.android.qualifiers.ApplicationContext
import java.util.concurrent.TimeUnit
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch

/**
 * Plans the app's local notifications. Runs whenever the app is left: pending reminders are replaced
 * with fresh ones, so opening the app always resets the clock and nothing goes stale.
 *
 * WorkManager rather than exact alarms: a reminder may come some minutes late, but it survives a
 * restart of the phone and needs no special permission.
 */
@Singleton
class ReminderScheduler @Inject constructor(
    @param:ApplicationContext private val context: Context,
    private val quota: DailySwipeQuota,
    private val measurements: LibraryMeasurements,
    private val trash: TrashLedger,
    private val onboarding: OnboardingStore,
    private val time: AppTime,
    private val lifecycle: AppLifecycle,
    strings: Strings,
    @param:ApplicationScope private val scope: CoroutineScope,
) {
    private val gifts = GiftReminders(strings, time)
    private val tips = CleanupTips(strings, time)
    private var planning: Job? = null

    fun install() {
        lifecycle.onBackground(::reschedule)
    }

    val isAllowed: Boolean get() = isAllowed(context)

    /** What the app would say right now, for the sample banners of onboarding. */
    suspend fun currentTips(): List<Reminder> = tips.make(measurements.digest(), DeviceStorage.current(), trash.pending())

    fun reschedule() {
        planning?.cancel()
        planning = scope.launch {
            val work = WorkManager.getInstance(context)
            work.cancelAllWorkByTag(TAG)
            if (!isAllowed || !onboarding.isCompleted) return@launch
            quota.rollOver()
            gifts.make(quota.current).forEach { plan(work, it) }
            val waiting = trash.pending()
            for (tip in tips.make(measurements.digest(), DeviceStorage.current(), waiting)) {
                plan(work, tip)
                if (tip.id.endsWith(CleanupTips.TRASH) && waiting != null) trash.noteScheduled(waiting.latest, tip.at)
            }
        }
    }

    private fun plan(work: WorkManager, reminder: Reminder) {
        val request = OneTimeWorkRequestBuilder<ReminderWorker>()
            .setInitialDelay(reminder.at.toEpochMilli() - time.millis(), TimeUnit.MILLISECONDS)
            .addTag(TAG)
            .setInputData(
                workDataOf(
                    ReminderWorker.ID to reminder.id, ReminderWorker.TITLE to reminder.title, ReminderWorker.BODY to reminder.body,
                    ReminderWorker.MODE to reminder.mode?.id, ReminderWorker.OLD_SCREENSHOTS to reminder.opensOldScreenshots,
                ),
            )
            .build()
        work.enqueueUniqueWork(reminder.id, ExistingWorkPolicy.REPLACE, request)
    }

    companion object {
        private const val TAG = "reminders"

        fun isAllowed(context: Context): Boolean =
            (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
                ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) &&
                NotificationManagerCompat.from(context).areNotificationsEnabled()
    }
}

/** Shows one reminder. */
class ReminderWorker(context: Context, parameters: WorkerParameters) : CoroutineWorker(context, parameters) {
    override suspend fun doWork(): Result {
        val context = applicationContext
        if (!ReminderScheduler.isAllowed(context)) return Result.success()
        val id = inputData.getString(ID) ?: return Result.success()
        val manager = context.getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL, context.getString(R.string.reminders), NotificationManager.IMPORTANCE_DEFAULT)
                .apply { description = context.getString(R.string.gifts_and_tidying_tips) },
        )
        val open = context.packageManager.getLaunchIntentForPackage(context.packageName)
            ?.addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP)
            ?.putExtra(EXTRA_ROUTE, inputData.getString(MODE) ?: ROUTE_HOME)
            ?.putExtra(EXTRA_OLD_SCREENSHOTS, inputData.getBoolean(OLD_SCREENSHOTS, false))
            ?: return Result.success()
        val body = inputData.getString(BODY)
        manager.notify(
            id.hashCode(),
            NotificationCompat.Builder(context, CHANNEL)
                .setSmallIcon(com.cleanme.core.jobs.R.drawable.ic_notification)
                .setContentTitle(inputData.getString(TITLE))
                .setContentText(body)
                .setStyle(NotificationCompat.BigTextStyle().bigText(body))
                .setAutoCancel(true)
                .setContentIntent(
                    PendingIntent.getActivity(context, id.hashCode(), open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT),
                )
                .build(),
        )
        return Result.success()
    }

    companion object {
        /** Extras of the intent a tapped reminder opens the app with. */
        const val EXTRA_ROUTE = "reminder.route"
        const val EXTRA_OLD_SCREENSHOTS = "reminder.oldScreenshots"
        const val ROUTE_HOME = "home"
        internal const val ID = "id"
        internal const val TITLE = "title"
        internal const val BODY = "body"
        internal const val MODE = "mode"
        internal const val OLD_SCREENSHOTS = "oldScreenshots"
        private const val CHANNEL = "reminders"

        /** The mode a tapped reminder asks for. */
        fun mode(intent: Intent): AppMode? = AppMode.of(intent.getStringExtra(EXTRA_ROUTE))
    }
}
