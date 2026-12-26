package com.cleanme.core.analytics

import com.cleanme.core.common.AppTime
import com.cleanme.core.common.JsonFile
import com.cleanme.core.common.KeyValueStore
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonPrimitive
import java.util.UUID
import kotlin.math.max

/**
 * What people do in the app, for the dashboard in `analytics/` (events are listed in its
 * `EVENTS.md`) and for Firebase.
 *
 * Anonymous: an install is a random ID, replaced by a new one after “Delete Account”. Nothing about
 * the library is ever sent (no photos, names, counts or sizes of it): the app promises that the
 * analysis stays on the phone.
 *
 * Events wait in a file until the server takes them, so being offline loses nothing. Main thread only.
 */
class AppAnalytics internal constructor(
    private val store: KeyValueStore,
    private val file: JsonFile<List<AnalyticsEvent>>?,
    private val transport: AnalyticsTransport?,
    private val firebase: FirebaseSink?,
    private val device: DeviceFacts,
    private val scope: CoroutineScope,
    private val time: AppTime,
    /** Milliseconds that only go forward, for time on screen. */
    private val uptime: () -> Long,
) : Tracker {
    /** Filled in by Premium once it's up. */
    var revenueCatId: () -> String? = { null }
    var isPremium: () -> Boolean = { false }

    private val isEnabled = transport != null
    internal var queue: List<AnalyticsEvent> = if (isEnabled) file?.read().orEmpty() else emptyList()
        private set

    private var installId = readInstallId()
    private var sessionId = UUID.randomUUID().toString()
    private var activeSince: Long? = null
    private var leftAt: Long? = null
    private var tally: Tally? = null
    private var pendingFlush: Job? = null
    private var isSending = false

    private class Tally(val media: String, var count: Int = 0, var toDelete: Int = 0)

    /** This install in the dashboard; `null` while nothing is collected for it. */
    val linkId: String? get() = installId.takeIf { isEnabled }

    override fun track(name: String, params: Map<String, Any>, notForFirebase: Set<String>) {
        // First what came before it.
        sendSwipes()
        // Firebase counts sessions itself, and keeps this name for its own.
        if (name !in OWN_EVENTS) firebase?.log(name, params - notForFirebase)
        if (!isEnabled) return
        val seq = (store.int(SEQ) ?: 0) + 1
        store.put(SEQ, seq)
        saveActiveTime()
        val event = AnalyticsEvent(
            id = UUID.randomUUID().toString(), sessionId = sessionId, seq = seq, name = name,
            params = params.mapValues { (_, value) -> if (value is Number) JsonPrimitive(value) else JsonPrimitive(value.toString()) },
            activeSeconds = activeSeconds, appVersion = device.appVersion, occurredAt = time.millis(),
        )
        queue = (queue + event).takeLast(QUEUE_LIMIT)
        flushSoon()
    }

    override fun countSwipe(media: String, toDelete: Boolean) {
        if (tally?.media != media) sendSwipes()
        val tally = tally ?: Tally(media).also { tally = it }
        tally.count++
        if (toDelete) tally.toDelete++
        if (tally.count >= SWIPE_TALLY_LIMIT) sendSwipes()
    }

    private fun sendSwipes() {
        val sent = tally ?: return
        tally = null
        track("swipes_done", mapOf("mode" to sent.media, "count" to sent.count, "to_delete" to sent.toDelete))
    }

    // Visits

    fun appDidOpen() {
        if (activeSince != null) return
        activeSince = uptime()
        val left = leftAt
        if (left != null && time.millis() - left < SESSION_BREAK_MS) return
        if (left != null) sessionId = UUID.randomUUID().toString()
        track("session_start")
    }

    fun appDidLeave() {
        track("app_background")
        saveActiveTime()
        activeSince = null
        leftAt = time.millis()
        // The system may close the app from here on.
        save()
        scope.launch { flush() }
    }

    private val activeSeconds: Double
        get() = (store.double(ACTIVE) ?: 0.0) + (activeSince?.let { max(0, uptime() - it) / 1000.0 } ?: 0.0)

    /** With every event, not only on leaving: a crash must not turn the time back. */
    private fun saveActiveTime() {
        store.put(ACTIVE, activeSeconds)
        if (activeSince != null) activeSince = uptime()
    }

    // Starting over

    /** Forgets this install: whatever comes next belongs to a new one. */
    fun reset() {
        pendingFlush?.cancel()
        pendingFlush = null
        queue = emptyList()
        tally = null
        file?.delete()
        listOf(INSTALL, SEQ, ACTIVE).forEach(store::remove)
        installId = readInstallId()
        sessionId = UUID.randomUUID().toString()
        if (activeSince != null) activeSince = uptime()
        if (isEnabled) track("session_start")
    }

    private fun readInstallId(): String =
        store.string(INSTALL) ?: UUID.randomUUID().toString().also { store.put(INSTALL, it) }

    // Sending

    /** A few seconds later, so that events leave together. */
    private fun flushSoon() {
        if (pendingFlush?.isActive == true || activeSince == null) return
        pendingFlush = scope.launch {
            delay(FLUSH_DELAY_MS)
            pendingFlush = null
            save()
            flush()
        }
    }

    /** Sends what's waiting, batch by batch, until it's all gone or the server stops taking it. */
    internal suspend fun flush() {
        val transport = transport ?: return
        if (isSending) return
        isSending = true
        try {
            while (queue.isNotEmpty()) {
                val events = queue.take(BATCH_SIZE)
                val install = AnalyticsInstall(
                    id = installId, environment = device.environment, osVersion = device.osVersion,
                    locale = device.locale(), language = device.language(), country = device.country(),
                    deviceModel = device.model, isPremium = isPremium(), revenueCatId = revenueCatId(),
                )
                if (transport.deliver(AnalyticsBatch(time.millis(), install, events)) == Delivery.Failed) return
                // By ID: the queue may have moved on meanwhile.
                val sent = events.mapTo(HashSet()) { it.id }
                queue = queue.filterNot { it.id in sent }
                save()
            }
        } finally {
            isSending = false
        }
    }

    private fun save() {
        if (isEnabled) file?.write(queue)
    }

    companion object {
        /** Away for longer than this, coming back is a new visit. */
        const val SESSION_BREAK_MS = 30 * 60 * 1000L
        const val BATCH_SIZE = 100

        /** Swipes leave as one event per this many at most: a crash loses no more. */
        const val SWIPE_TALLY_LIMIT = 25

        /** Past this the oldest events give way. */
        const val QUEUE_LIMIT = 2000
        private const val FLUSH_DELAY_MS = 5000L
        private const val INSTALL = "analytics.install"
        private const val SEQ = "analytics.seq"
        private const val ACTIVE = "analytics.activeSeconds"
        private val OWN_EVENTS = setOf("session_start", "app_background")
    }
}
