package com.cleanme.core.analysis

import android.content.Context
import android.os.PowerManager
import dagger.hilt.android.qualifiers.ApplicationContext
import java.util.concurrent.atomic.AtomicInteger
import javax.inject.Inject
import javax.inject.Singleton
import kotlin.coroutines.coroutineContext
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive

/** How hard a scan may push the phone: fewer threads as it warms up, pauses when it's hot. */
interface ScanThermals {
    /** The scan has slowed down to let the phone cool: worth telling the user. */
    val isHot: Boolean

    /** Threads for the next batch. */
    suspend fun workers(): Int
}

@Singleton
class PhoneThermals @Inject constructor(@ApplicationContext context: Context) : ScanThermals {
    private val power = context.getSystemService(PowerManager::class.java)
    private val status: Int get() = power?.currentThermalStatus ?: PowerManager.THERMAL_STATUS_NONE

    override val isHot: Boolean get() = status >= PowerManager.THERMAL_STATUS_SEVERE

    override suspend fun workers(): Int {
        val status = status
        if (status >= PowerManager.THERMAL_STATUS_CRITICAL) delay(2000)
        val cap = when {
            status <= PowerManager.THERMAL_STATUS_NONE -> 4
            status == PowerManager.THERMAL_STATUS_LIGHT -> 3
            status == PowerManager.THERMAL_STATUS_MODERATE -> 2
            else -> 1
        }
        return cap.coerceAtMost(Runtime.getRuntime().availableProcessors() - 1).coerceAtLeast(1)
    }
}

/**
 * Runs [body] for every index in batches, so progress is reported and cancelling works between
 * them. The number of threads is asked again before every batch.
 */
internal suspend fun forEachParallel(
    count: Int,
    dispatcher: CoroutineDispatcher,
    thermals: ScanThermals,
    batch: Int = 48,
    onProgress: suspend (Int) -> Unit = {},
    body: suspend (Int) -> Unit,
) {
    var start = 0
    while (start < count) {
        coroutineContext.ensureActive()
        val end = minOf(start + batch, count)
        val next = AtomicInteger(start)
        coroutineScope {
            List(thermals.workers()) {
                async(dispatcher) {
                    while (true) {
                        val index = next.getAndIncrement()
                        if (index >= end) break
                        ensureActive()
                        body(index)
                    }
                }
            }.awaitAll()
        }
        start = end
        onProgress(start)
    }
}
