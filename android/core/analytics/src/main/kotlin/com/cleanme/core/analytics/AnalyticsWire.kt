package com.cleanme.core.analytics

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonPrimitive

/** What the dashboard's server takes (`analytics/server/src/ingest.ts`). */
@Serializable
internal data class AnalyticsEvent(
    val id: String,
    val sessionId: String,
    /** Number within the install: the order that doesn't depend on the clock. */
    val seq: Int,
    val name: String,
    val params: Map<String, JsonPrimitive>,
    /** Seconds the app has been on screen since it was installed. */
    val activeSeconds: Double,
    val appVersion: String,
    val occurredAt: Long,
)

@Serializable
internal data class AnalyticsInstall(
    val id: String,
    val environment: String,
    val osVersion: String,
    val locale: String,
    val language: String?,
    /** The region set on the phone. Not a location: nothing asks where the person is. */
    val country: String?,
    val deviceModel: String,
    val isPremium: Boolean,
    val revenueCatId: String?,
)

@Serializable
internal data class AnalyticsBatch(val sentAt: Long, val install: AnalyticsInstall, val events: List<AnalyticsEvent>)

internal enum class Delivery {
    Accepted,

    /** The server will never take this batch: there's no use keeping it. */
    Rejected,

    /** No connection, or the server is down: try again later. */
    Failed,
}

internal fun interface AnalyticsTransport {
    suspend fun deliver(batch: AnalyticsBatch): Delivery
}
