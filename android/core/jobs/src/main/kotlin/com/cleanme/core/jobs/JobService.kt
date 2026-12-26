package com.cleanme.core.jobs

import com.cleanme.core.resources.R as Texts
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import com.cleanme.core.common.ApplicationScope
import com.cleanme.core.resources.Strings
import dagger.hilt.android.AndroidEntryPoint
import dagger.hilt.android.qualifiers.ApplicationContext
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import javax.inject.Inject
import javax.inject.Singleton

/**
 * Keeps long jobs running with the app minimized: a foreground service with a progress
 * notification lives exactly as long as there is an active job.
 */
@Singleton
class JobKeeper @Inject constructor(
    @param:ApplicationContext private val context: Context,
    private val jobs: BackgroundJobs,
    @param:ApplicationScope private val scope: CoroutineScope,
) {
    fun install() {
        scope.launch {
            jobs.active.map { it != null }.distinctUntilChanged().collectLatest { isWorking ->
                // The service stops itself: stopped from here before it's up, it would take the app down.
                if (!isWorking) return@collectLatest
                delay(700)
                // Refused when the app is already in the background; the job then goes on while it can.
                runCatching { ContextCompat.startForegroundService(context, Intent(context, JobService::class.java)) }
            }
        }
    }
}

@AndroidEntryPoint
class JobService : Service() {
    @Inject lateinit var jobs: BackgroundJobs

    @Inject lateinit var strings: Strings

    @Inject
    @ApplicationScope
    lateinit var scope: CoroutineScope
    private var updates: Job? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val manager = getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL, strings.get(Texts.string.progress), NotificationManager.IMPORTANCE_LOW)
                .apply { description = strings.get(Texts.string.long_jobs_in_progress) },
        )
        runCatching { ServiceCompat.startForeground(this, NOTIFICATION, notification(null), type) }.onFailure { stopSelf() }
        updates?.cancel()
        updates = scope.launch {
            var shown: Pair<String, Int>? = null
            jobs.active.collect { active ->
                val status = active?.second
                if (status == null) {
                    ServiceCompat.stopForeground(this@JobService, ServiceCompat.STOP_FOREGROUND_REMOVE)
                    stopSelf(startId)
                    return@collect
                }
                val now = status.title to ((status.progress ?: 0f) * 100).toInt()
                // The system drops updates that come too often.
                if (now != shown) manager.notify(NOTIFICATION, notification(status))
                shown = now
            }
        }
        return START_NOT_STICKY
    }

    private fun notification(status: JobStatus?): Notification {
        val open = packageManager.getLaunchIntentForPackage(packageName)?.let {
            PendingIntent.getActivity(this, 0, it, PendingIntent.FLAG_IMMUTABLE)
        }
        return NotificationCompat.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(status?.title ?: "CleanMe")
            .setContentText(status?.detail)
            .setProgress(100, ((status?.progress ?: 0f) * 100).toInt(), status == null || status.isQueued)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(open)
            .build()
    }

    /** The system gives this kind of work a few hours a day; past that the job waits for the app. */
    override fun onTimeout(startId: Int, fgsType: Int) = stopSelf()

    override fun onDestroy() {
        updates?.cancel()
        // An update still on its way to the system would stay there for good.
        getSystemService(NotificationManager::class.java).cancel(NOTIFICATION)
        super.onDestroy()
    }

    private val type: Int
        get() = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.VANILLA_ICE_CREAM) {
            ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROCESSING
        } else {
            ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
        }

    private companion object {
        const val CHANNEL = "jobs"
        const val NOTIFICATION = 1
    }
}
