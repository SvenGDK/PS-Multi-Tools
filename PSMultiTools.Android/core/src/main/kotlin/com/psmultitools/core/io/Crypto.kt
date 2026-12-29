package com.psmultitools.core.io

import java.math.BigInteger
import java.security.MessageDigest
import javax.crypto.Cipher
import javax.crypto.Mac
import javax.crypto.spec.IvParameterSpec
import javax.crypto.spec.SecretKeySpec

fun sha1(vararg parts: ByteArray): ByteArray = MessageDigest.getInstance("SHA-1").run {
    parts.forEach { update(it) }
    digest()
}

fun md5(vararg parts: ByteArray): ByteArray = MessageDigest.getInstance("MD5").run {
    parts.forEach { update(it) }
    digest()
}

fun hmacSha1(key: ByteArray, data: ByteArray): ByteArray = Mac.getInstance("HmacSHA1").run {
    init(SecretKeySpec(key, "HmacSHA1"))
    doFinal(data)
}

fun hmacSha256(key: ByteArray, data: ByteArray): ByteArray = Mac.getInstance("HmacSHA256").run {
    init(SecretKeySpec(key, "HmacSHA256"))
    doFinal(data)
}

/** AES on blocks of 16 bytes without padding, each block on its own. Not for several threads at the same time. */
class AesEcb(key: ByteArray, decrypt: Boolean) {
    private val cipher = Cipher.getInstance("AES/ECB/NoPadding").apply { init(if (decrypt) Cipher.DECRYPT_MODE else Cipher.ENCRYPT_MODE, SecretKeySpec(key, "AES")) }

    /** The number of bytes is a multiple of 16. Source and target can be the same array at the same position. */
    fun process(source: ByteArray, sourceOffset: Int, count: Int, target: ByteArray, targetOffset: Int) {
        if (count > 0) cipher.update(source, sourceOffset, count, target, targetOffset)
    }

    fun process(data: ByteArray): ByteArray = ByteArray(data.size).also { process(data, 0, data.size, it, 0) }
}

/** AES-CBC without padding for a complete piece of data. */
fun aesCbc(key: ByteArray, iv: ByteArray, data: ByteArray, decrypt: Boolean, offset: Int = 0, count: Int = data.size - offset): ByteArray =
    Cipher.getInstance("AES/CBC/NoPadding").run {
        init(if (decrypt) Cipher.DECRYPT_MODE else Cipher.ENCRYPT_MODE, SecretKeySpec(key, "AES"), IvParameterSpec(iv))
        doFinal(data, offset, count)
    }

/** AES in counter mode with access to any position. The counter grows by one for every 16 bytes. Can be used from several threads. */
class AesCtr(key: ByteArray, counter: ByteArray) {
    private val keySpec = SecretKeySpec(key, "AES")
    private val start = BigInteger(1, counter)

    /** Decrypts or encrypts data that belongs to a position of the stream. */
    fun process(position: Long, data: ByteArray, offset: Int = 0, count: Int = data.size - offset) {
        if (count == 0) return
        val cipher = Cipher.getInstance("AES/CTR/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, keySpec, IvParameterSpec(counterAt(position ushr 4)))
        val skip = (position and 15).toInt()
        if (skip > 0) cipher.update(ByteArray(skip))
        cipher.update(data, offset, count, data, offset)
    }

    private fun counterAt(block: Long): ByteArray {
        val value = start.add(BigInteger.valueOf(block)).toByteArray()
        // toByteArray leaves out leading zeros or adds one for the sign.
        return ByteArray(16) { i -> value.getOrElse(value.size - 16 + i) { 0 } }
    }
}

/** AES-XTS-128 as the file systems of the consoles use it. Not for several threads at the same time. */
class AesXts(dataKey: ByteArray, tweakKey: ByteArray, decrypt: Boolean) {
    private val blocks = AesEcb(dataKey, decrypt)
    private val tweaks = AesEcb(tweakKey, decrypt = false)
    private val first = ByteArray(16)
    private var mask = ByteArray(0)

    /** Changes one sector in place. The size is a multiple of 16. */
    fun process(sector: Long, data: ByteArray, offset: Int, count: Int) {
        if (mask.size < count) mask = ByteArray(count)
        first.fill(0)
        first.putI64le(0, sector)
        tweaks.process(first, 0, 16, first, 0)
        var low = first.i64le(0)
        var high = first.i64le(8)
        for (i in 0 until count step 16) {
            mask.putI64le(i, low)
            mask.putI64le(i + 8, high)
            val carry = (high shr 63) and 0x87
            high = (high shl 1) or (low ushr 63)
            low = (low shl 1) xor carry
        }
        xor(data, offset, count)
        blocks.process(data, offset, count, data, offset)
        xor(data, offset, count)
    }

    private fun xor(data: ByteArray, offset: Int, count: Int) {
        for (i in 0 until count) data[offset + i] = (data[offset + i].toInt() xor mask[i].toInt()).toByte()
    }
}
