package com.cleanme.core.common

import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.ProcessLifecycleOwner
import javax.inject.Inject
import javax.inject.Singleton

/** Tells the app's stores when the whole app comes to the screen or leaves it. */
@Singleton
class AppLifecycle @Inject constructor() {
    interface Listener {
        fun onForeground() {}
        fun onBackground() {}
    }

    private val listeners = mutableListOf<Listener>()
    var isForeground = false
        private set

    fun install() {
        ProcessLifecycleOwner.get().lifecycle.addObserver(object : DefaultLifecycleObserver {
            override fun onStart(owner: LifecycleOwner) {
                isForeground = true
                listeners.toList().forEach { it.onForeground() }
            }

            override fun onStop(owner: LifecycleOwner) {
                isForeground = false
                listeners.toList().forEach { it.onBackground() }
            }
        })
    }

    fun add(listener: Listener) {
        listeners += listener
    }

    fun onBackground(action: () -> Unit) = add(object : Listener {
        override fun onBackground() = action()
    })
}
