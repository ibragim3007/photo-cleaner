package com.cleanme.core.analytics

import com.cleanme.core.common.AppDispatchers
import com.cleanme.core.common.AppJson
import kotlinx.coroutines.withContext
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL

internal class HttpTransport(private val url: String, private val dispatchers: AppDispatchers) : AnalyticsTransport {
    override suspend fun deliver(batch: AnalyticsBatch): Delivery = withContext(dispatchers.io) {
        val body = AppJson.encodeToString(AnalyticsBatch.serializer(), batch).encodeToByteArray()
        try {
            val connection = URL(url).openConnection() as HttpURLConnection
            try {
                connection.requestMethod = "POST"
                connection.connectTimeout = TIMEOUT_MS
                connection.readTimeout = TIMEOUT_MS
                connection.doOutput = true
                connection.setRequestProperty("Content-Type", "application/json")
                connection.setFixedLengthStreamingMode(body.size)
                connection.outputStream.use { it.write(body) }
                when (connection.responseCode) {
                    in 200..299 -> Delivery.Accepted
                    400, 413, 422 -> Delivery.Rejected
                    else -> Delivery.Failed
                }
            } finally {
                connection.disconnect()
            }
        } catch (_: IOException) {
            Delivery.Failed
        }
    }

    private companion object {
        const val TIMEOUT_MS = 15_000
    }
}
