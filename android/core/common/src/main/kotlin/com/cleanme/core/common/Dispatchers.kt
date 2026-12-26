package com.cleanme.core.common

import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import javax.inject.Qualifier

/** Threads the app works on, replaceable in tests. */
class AppDispatchers(
    val main: CoroutineDispatcher = Dispatchers.Main.immediate,
    val default: CoroutineDispatcher = Dispatchers.Default,
    val io: CoroutineDispatcher = Dispatchers.IO,
)

/** A scope that lives as long as the process, on the main thread. */
@Qualifier
@Retention(AnnotationRetention.BINARY)
annotation class ApplicationScope
