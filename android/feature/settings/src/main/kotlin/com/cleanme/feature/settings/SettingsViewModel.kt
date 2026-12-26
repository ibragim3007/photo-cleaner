package com.cleanme.feature.settings

import com.cleanme.core.data.activity.ActivityRecord
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.cleanme.core.data.activity.ActivityLog
import com.cleanme.core.data.cleanup.CleanupProgress
import com.cleanme.core.data.cleanup.CleanupStats
import com.cleanme.core.data.settings.AppLinks
import com.cleanme.core.data.settings.AppReset
import com.cleanme.core.premium.PremiumAccess
import com.cleanme.core.premium.RestoreOutcome
import com.cleanme.core.premium.message
import com.cleanme.core.resources.R
import com.cleanme.core.resources.Strings
import com.cleanme.core.vault.VaultLibrary
import com.cleanme.core.vault.VaultLock
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch

@HiltViewModel
class SettingsViewModel @Inject constructor(
    progress: CleanupProgress,
    log: ActivityLog,
    private val vault: VaultLibrary,
    private val premium: PremiumAccess,
    private val reset: AppReset,
    private val strings: Strings,
    val links: AppLinks,
) : ViewModel() {
    val stats: StateFlow<CleanupStats> = progress.stats
    val activity: StateFlow<ActivityRecord> = log.activity
    val lock: VaultLock get() = vault.lock
    val vaultCount: Int get() = vault.flow.value.count

    var isRestoring by mutableStateOf(false)
        private set

    /** How the last restore ended; stays in the row, since an error can take two lines. */
    var restoreNote by mutableStateOf<String?>(null)
        private set

    /** Premium bought earlier on this account comes back. [onUnlocked] when it did. */
    fun restore(onUnlocked: () -> Unit) {
        if (isRestoring) return
        isRestoring = true
        restoreNote = null
        viewModelScope.launch {
            val outcome = premium.restore()
            isRestoring = false
            restoreNote = when (outcome) {
                RestoreOutcome.Unlocked -> strings.get(R.string.premium_is_active).also { onUnlocked() }
                RestoreOutcome.NothingFound -> strings.get(R.string.no_purchases_found)
                is RestoreOutcome.Failed -> strings.get(outcome.error.message)
            }
        }
    }

    fun eraseEverything() = reset.eraseEverything()
}
