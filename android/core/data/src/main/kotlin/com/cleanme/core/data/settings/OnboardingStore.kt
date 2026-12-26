package com.cleanme.core.data.settings

import com.cleanme.core.common.KeyValueStore
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/** Whether the first launch is behind, and where it stopped. */
@Singleton
class OnboardingStore @Inject constructor(private val store: KeyValueStore) {
    private val state = MutableStateFlow(store.boolean(COMPLETED) ?: false)
    val completed: StateFlow<Boolean> = state.asStateFlow()
    val isCompleted: Boolean get() = state.value

    /** The step the flow was closed on, by name. */
    var step: String?
        get() = store.string(STEP)
        set(value) = store.put(STEP, value)

    fun complete() {
        step = null
        store.put(COMPLETED, true)
        state.value = true
    }

    fun reset() {
        step = null
        store.remove(COMPLETED)
        state.value = false
    }

    private companion object {
        const val COMPLETED = "onboarding.completed"
        const val STEP = "onboarding.step"
    }
}
