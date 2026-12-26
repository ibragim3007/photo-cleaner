package com.cleanme.core.common

import android.util.AtomicFile
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.KSerializer
import kotlinx.serialization.json.Json
import java.io.File
import kotlin.time.Duration
import kotlin.time.Duration.Companion.seconds

val AppJson = Json {
    ignoreUnknownKeys = true
    encodeDefaults = true
    explicitNulls = false
}

/** One value kept in a JSON file. Broken or missing files read as `null`. */
class JsonFile<T : Any>(private val file: File, private val serializer: KSerializer<T>) {
    fun read(): T? = runCatching {
        AppJson.decodeFromString(serializer, AtomicFile(file).readFully().decodeToString())
    }.getOrNull()

    fun write(value: T) {
        file.parentFile?.mkdirs()
        val atomic = AtomicFile(file)
        val stream = atomic.startWrite()
        try {
            stream.write(AppJson.encodeToString(serializer, value).encodeToByteArray())
            atomic.finishWrite(stream)
        } catch (error: Exception) {
            atomic.failWrite(stream)
        }
    }

    fun delete() = AtomicFile(file).delete()
}

/**
 * Writes the latest value a moment after the first change, off the main thread: a run of swipes
 * becomes one write, and the wait is bounded from the first of them.
 */
class DelayedWriter(
    private val scope: CoroutineScope,
    private val dispatchers: AppDispatchers,
    private val wait: Duration = 1.seconds,
    private val write: () -> Unit,
) {
    private var pending: Job? = null
    private val mutex = Mutex()

    fun schedule() {
        if (pending?.isActive == true) return
        pending = scope.launch {
            delay(wait)
            pending = null
            save()
        }
    }

    /** Doesn't wait: the app is about to leave the screen. */
    fun flush() {
        val waiting = pending ?: return
        pending = null
        waiting.cancel()
        scope.launch { save() }
    }

    private suspend fun save() = mutex.withLock {
        kotlinx.coroutines.withContext(dispatchers.io) { write() }
    }
}
