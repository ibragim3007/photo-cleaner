package com.cleanme.core.vault

import java.io.DataInputStream
import java.io.EOFException
import java.io.InputStream
import java.io.OutputStream
import java.nio.ByteBuffer
import java.security.GeneralSecurityException
import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * AES-256-GCM in 1 MB chunks, so a 2 GB video never has to fit in memory. Every chunk carries its
 * index and a “last” flag as authenticated data: chunks can't be reordered, swapped or cut off.
 *
 *     PCV1  { last flag: 1 byte | length: 4 bytes | nonce + ciphertext + tag }…
 */
internal class VaultCrypto(private val key: () -> SecretKey) {
    class Corrupt : GeneralSecurityException("The vault file is damaged")

    private val random = SecureRandom()

    fun seal(input: InputStream, output: OutputStream) {
        val key = key()
        output.write(MAGIC)
        var index = 0L
        var chunk = input.readChunk()
        while (true) {
            val next = if (chunk.size < CHUNK) ByteArray(0) else input.readChunk()
            val isLast = next.isEmpty()
            val nonce = ByteArray(NONCE).also(random::nextBytes)
            val cipher = cipher(Cipher.ENCRYPT_MODE, key, nonce, index, isLast)
            val body = cipher.doFinal(chunk)
            output.write(if (isLast) 1 else 0)
            output.write(ByteBuffer.allocate(4).putInt(nonce.size + body.size).array())
            output.write(nonce)
            output.write(body)
            if (isLast) return
            chunk = next
            index++
        }
    }

    fun open(input: InputStream, output: OutputStream) {
        val key = key()
        val data = DataInputStream(input)
        val magic = ByteArray(MAGIC.size)
        try {
            data.readFully(magic)
            if (!magic.contentEquals(MAGIC)) throw Corrupt()
            var index = 0L
            while (true) {
                val isLast = data.readByte().toInt() == 1
                val length = data.readInt()
                if (length !in NONCE..CHUNK + NONCE + 16) throw Corrupt()
                val body = ByteArray(length).also(data::readFully)
                val cipher = cipher(Cipher.DECRYPT_MODE, key, body.copyOf(NONCE), index, isLast)
                output.write(cipher.doFinal(body, NONCE, length - NONCE))
                index++
                if (isLast) {
                    if (data.read() >= 0) throw Corrupt()
                    return
                }
            }
        } catch (_: EOFException) {
            throw Corrupt()
        }
    }

    fun seal(data: ByteArray): ByteArray = java.io.ByteArrayOutputStream().also { seal(data.inputStream(), it) }.toByteArray()
    fun open(sealed: ByteArray): ByteArray = java.io.ByteArrayOutputStream().also { open(sealed.inputStream(), it) }.toByteArray()

    private fun cipher(mode: Int, key: SecretKey, nonce: ByteArray, index: Long, isLast: Boolean) =
        Cipher.getInstance("AES/GCM/NoPadding").apply {
            init(mode, key, GCMParameterSpec(128, nonce))
            updateAAD(ByteBuffer.allocate(9).putLong(index).put(if (isLast) 1 else 0).array())
        }

    private fun InputStream.readChunk(): ByteArray {
        val buffer = ByteArray(CHUNK)
        var read = 0
        while (read < CHUNK) {
            val step = read(buffer, read, CHUNK - read)
            if (step < 0) break
            read += step
        }
        return if (read == CHUNK) buffer else buffer.copyOf(read)
    }

    private companion object {
        val MAGIC = "PCV1".encodeToByteArray()
        const val CHUNK = 1 shl 20
        const val NONCE = 12
    }
}
