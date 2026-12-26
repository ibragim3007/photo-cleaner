package com.cleanme.core.vault

import com.cleanme.core.common.AppDispatchers
import com.cleanme.core.common.AppLifecycle
import com.cleanme.core.common.AppTime
import com.cleanme.core.common.KeyValueStore
import java.time.Instant
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.withContext

/**
 * Whether the vault is set up, and open right now. Opening needs the code or a fingerprint; it
 * closes the moment the app leaves the screen. Adding to the vault never needs it open, like
 * dropping a letter into a mailbox.
 */
@Singleton
class VaultLock @Inject constructor(
    private val keys: VaultKeys,
    private val files: VaultStore,
    private val store: KeyValueStore,
    private val time: AppTime,
    private val dispatchers: AppDispatchers,
    lifecycle: AppLifecycle,
) {
    data class State(
        val isSetUp: Boolean,
        val isUnlocked: Boolean = false,
        /** Off the home screen: no card, no “Hide” on photos. Settings bring it back, with the code. */
        val isHidden: Boolean = false,
        val usesBiometrics: Boolean = false,
        /** Too many wrong codes: nothing is accepted until then. */
        val pausedUntil: Instant? = null,
    )

    sealed interface Attempt {
        data object Unlocked : Attempt

        /** [left]: free tries before a pause. */
        data class Wrong(val left: Int) : Attempt
        data object Paused : Attempt
    }

    private val state = MutableStateFlow(
        State(
            isSetUp = keys.hasCode, isHidden = store.boolean(HIDDEN) == true, usesBiometrics = store.boolean(BIOMETRICS) == true,
            pausedUntil = store.instant(PAUSED),
        ),
    )
    val flow: StateFlow<State> = state.asStateFlow()
    val current: State get() = state.value

    /** The system's own screens (share, trash confirmation) put the app aside for a moment. */
    private var keepOpen = 0

    init {
        lifecycle.onBackground { if (keepOpen == 0) lock() }
    }

    /** Leaving for a system screen during [block] doesn't lock the vault. */
    suspend fun <T> stayingOpen(block: suspend () -> T): T {
        keepOpen++
        try { return block() } finally { keepOpen-- }
    }

    suspend fun setUp(code: String, biometrics: Boolean) {
        withContext(dispatchers.default) {
            // The key is made now, not on the first hide, so a failure shows up right here.
            keys.fileKey()
            keys.setCode(code)
        }
        setBiometrics(biometrics)
        resetFailures()
        state.value = state.value.copy(isSetUp = true, isUnlocked = true)
    }

    suspend fun changeCode(code: String) {
        withContext(dispatchers.default) { keys.setCode(code) }
        resetFailures()
    }

    suspend fun unlock(code: String): Attempt = verify(code).also { if (it == Attempt.Unlocked) unlockVerified() }

    /** After a fingerprint. */
    fun unlockVerified() {
        resetFailures()
        state.value = state.value.copy(isUnlocked = true)
    }

    /** Checks the code without opening the vault. Wrong guesses count toward the same pause. */
    suspend fun verify(code: String): Attempt {
        if (isPaused()) return Attempt.Paused
        if (withContext(dispatchers.default) { keys.matches(code) }) {
            resetFailures()
            return Attempt.Unlocked
        }
        val failures = (store.int(FAILURES) ?: 0) + 1
        store.put(FAILURES, failures)
        if (failures < FREE_ATTEMPTS) return Attempt.Wrong(FREE_ATTEMPTS - failures)
        // From the fifth one on, each adds a longer pause.
        val until = time.now().plusSeconds(PAUSES[(failures - FREE_ATTEMPTS).coerceAtMost(PAUSES.lastIndex)])
        store.put(PAUSED, until)
        state.value = state.value.copy(pausedUntil = until)
        return Attempt.Paused
    }

    fun isPaused(): Boolean = state.value.pausedUntil?.isAfter(time.now()) == true

    fun setBiometrics(isOn: Boolean) {
        store.put(BIOMETRICS, isOn)
        state.value = state.value.copy(usesBiometrics = isOn)
    }

    /** Bringing it back ([isHidden] false) comes only after the code. */
    fun setHidden(isHidden: Boolean) {
        store.put(HIDDEN, isHidden)
        state.value = state.value.copy(isHidden = isHidden)
    }

    fun lock() {
        if (!state.value.isUnlocked) return
        state.value = state.value.copy(isUnlocked = false)
        files.clearScratch()
    }

    /** Back to “not set up”. Only together with erasing what's inside. */
    internal fun reset() {
        lock()
        keys.clear()
        listOf(HIDDEN, BIOMETRICS).forEach(store::remove)
        resetFailures()
        state.value = State(isSetUp = false)
    }

    private fun resetFailures() {
        store.remove(FAILURES)
        store.remove(PAUSED)
        state.value = state.value.copy(pausedUntil = null)
    }

    companion object {
        const val CODE_LENGTH = 4
        private const val FREE_ATTEMPTS = 5
        private val PAUSES = longArrayOf(30, 60, 300, 900, 3600)
        private const val HIDDEN = "vault.hidden"
        private const val BIOMETRICS = "vault.biometrics"
        private const val FAILURES = "vault.failures"
        private const val PAUSED = "vault.pausedUntil"
    }
}
