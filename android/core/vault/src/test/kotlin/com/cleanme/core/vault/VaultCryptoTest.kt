package com.cleanme.core.vault

import java.security.GeneralSecurityException
import javax.crypto.KeyGenerator
import kotlin.random.Random
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Test

class VaultCryptoTest {
    private fun crypto() = KeyGenerator.getInstance("AES").apply { init(256) }.generateKey().let { key -> VaultCrypto { key } }
    private val crypto = crypto()
    private val chunk = 1 shl 20

    @Test
    fun `gives back exactly what was put in, at every edge of a chunk`() {
        for (size in listOf(0, 1, chunk - 1, chunk, chunk + 1, chunk * 2 + 77)) {
            val data = Random(size).nextBytes(size)
            assertArrayEquals(data, crypto.open(crypto.seal(data)))
        }
    }

    @Test
    fun `nothing readable is left inside`() {
        val sealed = crypto.seal("a very private photo".encodeToByteArray())
        assertFalse("private" in sealed.decodeToString())
    }

    @Test
    fun `a changed, cut or foreign file doesn't open`() {
        val sealed = crypto.seal(Random(1).nextBytes(chunk + 100))
        fun fails(bytes: ByteArray, with: VaultCrypto = crypto) = assertThrows(GeneralSecurityException::class.java) { with.open(bytes) }
        fails(sealed.copyOf().also { it[500] = (it[500] + 1).toByte() })
        // Cut right after the first chunk: every byte that's left is genuine.
        fails(sealed.copyOf(4 + 5 + 12 + chunk + 16))
        fails(sealed + 0)
        fails(sealed, with = crypto())
        fails("not a vault file".encodeToByteArray())
    }
}
