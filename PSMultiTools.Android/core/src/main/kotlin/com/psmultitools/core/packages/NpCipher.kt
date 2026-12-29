package com.psmultitools.core.packages

import com.psmultitools.core.io.AesCtr
import com.psmultitools.core.io.i32be
import java.util.stream.IntStream

/** Changes the bytes of a package. The same step encrypts and decrypts. Can be used from several threads. */
internal interface NpCipher {
    /** Changes bytes in place. [position] is their place in the data area of the package. */
    fun process(position: Long, data: ByteArray, offset: Int, count: Int)
}

/** AES-128 in counter mode, which finished packages use. The counter is a value of the header and grows by one for every 16 bytes. */
internal class NpAesCipher(key: ByteArray, counter: ByteArray) : NpCipher {
    private val stream = AesCtr(key, counter)

    override fun process(position: Long, data: ByteArray, offset: Int, count: Int) = stream.process(position, data, offset, count)
}

/**
 * Debug packages, which includes homebrew made with the free tools, use no secret key: every 16 bytes are combined with a SHA-1 of the
 * digest in the header (each half twice) and the number of the block.
 *
 * Only the last eight of the 64 hashed bytes change from block to block. A general SHA-1 would repeat most of its work, so this one
 * calculates the parts that stay the same only once, and large pieces are split over the cores.
 */
internal class NpDebugCipher(digest: ByteArray) : NpCipher {
    /** The 16 words of the first hash block. The last two are the number of the block of data. */
    private val message = IntArray(16)

    /** State of the hash behind the 14 words that never change. */
    private val state = IntArray(5)

    init {
        for (half in 0..1) for (copy in 0..1) for (word in 0..1) message[half * 4 + copy * 2 + word] = digest.i32be(half * 8 + word * 4)
        var a = H0
        var b = H1
        var c = H2
        var d = H3
        var e = H4
        for (i in 0 until FIXED_WORDS) {
            val next = a.rotateLeft(5) + ((b and c) or (b.inv() and d)) + e + K0 + message[i]
            e = d
            d = c
            c = b.rotateLeft(30)
            b = a
            a = next
        }
        intArrayOf(a, b, c, d, e).copyInto(state)
    }

    override fun process(position: Long, data: ByteArray, offset: Int, count: Int) {
        if (count <= PART) {
            processPart(position, data, offset, count)
            return
        }
        val parts = (count + PART - 1) / PART
        IntStream.range(0, parts).parallel().forEach { i ->
            val start = i * PART
            processPart(position + start, data, offset + start, minOf(PART, count - start))
        }
    }

    private fun processPart(position: Long, data: ByteArray, offset: Int, count: Int) {
        val words = message.copyOf(80)
        val hash = IntArray(4)
        var at = offset
        val end = offset + count
        var block = position ushr 4
        var skip = (position and 15).toInt()
        while (at < end) {
            calculate(block++, words, hash)
            if (skip == 0 && end - at >= 16) {
                for (i in 0 until 4) {
                    val word = hash[i]
                    data[at] = (data[at].toInt() xor (word ushr 24)).toByte()
                    data[at + 1] = (data[at + 1].toInt() xor (word ushr 16)).toByte()
                    data[at + 2] = (data[at + 2].toInt() xor (word ushr 8)).toByte()
                    data[at + 3] = (data[at + 3].toInt() xor word).toByte()
                    at += 4
                }
            } else {
                while (skip < 16 && at < end) {
                    data[at] = (data[at].toInt() xor (hash[skip ushr 2] ushr (24 - (skip and 3) * 8))).toByte()
                    skip++
                    at++
                }
                skip = 0
            }
        }
    }

    /** Writes the first 16 bytes of the SHA-1 for one block of data to [result]. [w] has the fixed words at its start and room for all 80. */
    private fun calculate(block: Long, w: IntArray, result: IntArray) {
        w[14] = (block ushr 32).toInt()
        w[15] = block.toInt()
        for (i in 16 until 80) w[i] = (w[i - 3] xor w[i - 8] xor w[i - 14] xor w[i - 16]).rotateLeft(1)

        var a = state[0]
        var b = state[1]
        var c = state[2]
        var d = state[3]
        var e = state[4]
        for (i in FIXED_WORDS until 20) {
            val next = a.rotateLeft(5) + ((b and c) or (b.inv() and d)) + e + K0 + w[i]
            e = d
            d = c
            c = b.rotateLeft(30)
            b = a
            a = next
        }
        for (i in 20 until 40) {
            val next = a.rotateLeft(5) + (b xor c xor d) + e + K1 + w[i]
            e = d
            d = c
            c = b.rotateLeft(30)
            b = a
            a = next
        }
        for (i in 40 until 60) {
            val next = a.rotateLeft(5) + ((b and c) or (b and d) or (c and d)) + e + K2 + w[i]
            e = d
            d = c
            c = b.rotateLeft(30)
            b = a
            a = next
        }
        for (i in 60 until 80) {
            val next = a.rotateLeft(5) + (b xor c xor d) + e + K3 + w[i]
            e = d
            d = c
            c = b.rotateLeft(30)
            b = a
            a = next
        }

        // The second hash block only has the end mark and the length, so its words are the same every time.
        val h0 = H0 + a
        val h1 = H1 + b
        val h2 = H2 + c
        val h3 = H3 + d
        val h4 = H4 + e
        a = h0
        b = h1
        c = h2
        d = h3
        e = h4
        for (i in 0 until 20) {
            val next = a.rotateLeft(5) + ((b and c) or (b.inv() and d)) + e + END[i]
            e = d
            d = c
            c = b.rotateLeft(30)
            b = a
            a = next
        }
        for (i in 20 until 40) {
            val next = a.rotateLeft(5) + (b xor c xor d) + e + END[i]
            e = d
            d = c
            c = b.rotateLeft(30)
            b = a
            a = next
        }
        for (i in 40 until 60) {
            val next = a.rotateLeft(5) + ((b and c) or (b and d) or (c and d)) + e + END[i]
            e = d
            d = c
            c = b.rotateLeft(30)
            b = a
            a = next
        }
        for (i in 60 until 80) {
            val next = a.rotateLeft(5) + (b xor c xor d) + e + END[i]
            e = d
            d = c
            c = b.rotateLeft(30)
            b = a
            a = next
        }
        result[0] = h0 + a
        result[1] = h1 + b
        result[2] = h2 + c
        result[3] = h3 + d
    }

    private companion object {
        /** Bytes that one core works on at a time. */
        const val PART = 1 shl 16

        const val FIXED_WORDS = 14

        const val H0 = 0x67452301
        const val H1 = 0xEFCDAB89.toInt()
        const val H2 = 0x98BADCFE.toInt()
        const val H3 = 0x10325476
        const val H4 = 0xC3D2E1F0.toInt()
        const val K0 = 0x5A827999
        const val K1 = 0x6ED9EBA1
        const val K2 = 0x8F1BBCDC.toInt()
        const val K3 = 0xCA62C1D6.toInt()

        /** The words of the second hash block together with the constants of the rounds. */
        val END = IntArray(80).also { words ->
            words[0] = 0x80000000.toInt()
            words[15] = 64 * 8
            for (i in 16 until 80) words[i] = (words[i - 3] xor words[i - 8] xor words[i - 14] xor words[i - 16]).rotateLeft(1)
            for (i in 0 until 80) words[i] += if (i < 20) K0 else if (i < 40) K1 else if (i < 60) K2 else K3
        }
    }
}
