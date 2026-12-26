package com.cleanme.core.vault

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import androidx.core.content.edit
import dagger.hilt.android.qualifiers.ApplicationContext
import java.security.KeyStore
import java.security.MessageDigest
import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.PBEKeySpec
import javax.crypto.spec.SecretKeySpec
import javax.inject.Inject
import javax.inject.Singleton

/**
 * The vault's secrets: a random file key and the salted hash of the code. Both are sealed with a
 * key that never leaves the phone's secure hardware, so a copy of the app's files opens nothing.
 */
@Singleton
class VaultKeys @Inject constructor(@ApplicationContext context: Context) {
    private val preferences = context.getSharedPreferences("vault", Context.MODE_PRIVATE)
    private var cached: SecretKey? = null

    /** The key of the vault's files, created on first use. */
    @Synchronized
    internal fun fileKey(): SecretKey = cached ?: run {
        val bytes = read(FILE_KEY) ?: ByteArray(32).also {
            SecureRandom().nextBytes(it)
            write(FILE_KEY, it)
        }
        SecretKeySpec(bytes, "AES").also { cached = it }
    }

    val hasCode: Boolean get() = preferences.contains(CODE)

    fun setCode(code: String) {
        val salt = ByteArray(16).also { SecureRandom().nextBytes(it) }
        write(CODE, salt + hash(code, salt))
    }

    fun matches(code: String): Boolean {
        val stored = read(CODE) ?: return false
        val salt = stored.copyOf(16)
        return MessageDigest.isEqual(hash(code, salt), stored.copyOfRange(16, stored.size))
    }

    /** Whatever was sealed with the file key can't be opened after this. */
    @Synchronized
    fun clear() {
        cached = null
        preferences.edit(commit = true) { clear() }
        runCatching { KeyStore.getInstance(STORE).apply { load(null) }.deleteEntry(ALIAS) }
    }

    private fun hash(code: String, salt: ByteArray): ByteArray =
        SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256").generateSecret(PBEKeySpec(code.toCharArray(), salt, 120_000, 256)).encoded

    private fun read(name: String): ByteArray? = runCatching {
        val sealed = Base64.decode(preferences.getString(name, null) ?: return null, Base64.NO_WRAP)
        Cipher.getInstance(ALGORITHM).run {
            init(Cipher.DECRYPT_MODE, hardwareKey(), GCMParameterSpec(128, sealed, 0, 12))
            doFinal(sealed, 12, sealed.size - 12)
        }
    }.getOrNull()

    private fun write(name: String, value: ByteArray) {
        val cipher = Cipher.getInstance(ALGORITHM).apply { init(Cipher.ENCRYPT_MODE, hardwareKey()) }
        preferences.edit(commit = true) { putString(name, Base64.encodeToString(cipher.iv + cipher.doFinal(value), Base64.NO_WRAP)) }
    }

    private fun hardwareKey(): SecretKey {
        val store = KeyStore.getInstance(STORE).apply { load(null) }
        (store.getKey(ALIAS, null) as? SecretKey)?.let { return it }
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, STORE).run {
            init(
                KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .setKeySize(256)
                    .build(),
            )
            generateKey()
        }
    }

    private companion object {
        const val STORE = "AndroidKeyStore"
        const val ALIAS = "cleanme.vault"
        const val ALGORITHM = "AES/GCM/NoPadding"
        const val FILE_KEY = "fileKey"
        const val CODE = "code"
    }
}
