package com.cleanme.core.vault

import android.content.Context
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricManager.Authenticators.BIOMETRIC_STRONG
import androidx.biometric.BiometricManager.Authenticators.BIOMETRIC_WEAK
import androidx.biometric.BiometricManager.Authenticators.DEVICE_CREDENTIAL
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import androidx.fragment.app.FragmentActivity
import kotlin.coroutines.resume
import kotlinx.coroutines.suspendCancellableCoroutine

/** The phone's own fingerprint or face check. */
object VaultBiometrics {
    /** Set up on this phone and able to open the vault. */
    fun isAvailable(context: Context): Boolean =
        BiometricManager.from(context).canAuthenticate(BIOMETRIC_STRONG or BIOMETRIC_WEAK) == BiometricManager.BIOMETRIC_SUCCESS

    /** Fingerprint or face in place of the code. */
    suspend fun authenticate(activity: FragmentActivity, title: String, cancel: String): Boolean = prompt(
        activity,
        BiometricPrompt.PromptInfo.Builder().setTitle(title).setNegativeButtonText(cancel)
            .setAllowedAuthenticators(BIOMETRIC_STRONG or BIOMETRIC_WEAK).setConfirmationRequired(false).build(),
    )

    /** Biometrics or the phone's screen lock: the way back in after a forgotten code. */
    suspend fun authenticateOwner(activity: FragmentActivity, title: String): Boolean = prompt(
        activity,
        BiometricPrompt.PromptInfo.Builder().setTitle(title).setAllowedAuthenticators(BIOMETRIC_WEAK or DEVICE_CREDENTIAL).build(),
    )

    private suspend fun prompt(activity: FragmentActivity, info: BiometricPrompt.PromptInfo): Boolean = suspendCancellableCoroutine { continuation ->
        val prompt = BiometricPrompt(
            activity, ContextCompat.getMainExecutor(activity),
            object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) {
                    if (continuation.isActive) continuation.resume(true)
                }

                override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                    if (continuation.isActive) continuation.resume(false)
                }
            },
        )
        continuation.invokeOnCancellation { prompt.cancelAuthentication() }
        runCatching { prompt.authenticate(info) }.onFailure { if (continuation.isActive) continuation.resume(false) }
    }
}
