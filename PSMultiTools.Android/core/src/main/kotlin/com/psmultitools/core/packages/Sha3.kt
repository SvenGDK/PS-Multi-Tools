// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.packages

import com.psmultitools.core.io.i64le
import com.psmultitools.core.io.putI64le

/** SHA3-256, the hash of all parts of a PS5 package. Android 8 has none. */
internal class Sha3 {
    private val state = LongArray(25)
    private val mixed = LongArray(25)
    private val waiting = ByteArray(RATE)
    private var filled = 0

    /** Adds the next part. */
    fun update(data: ByteArray, offset: Int = 0, count: Int = data.size - offset) {
        var at = offset
        val end = offset + count
        if (filled > 0) {
            val missing = minOf(RATE - filled, count)
            data.copyInto(waiting, filled, at, at + missing)
            filled += missing
            at += missing
            if (filled < RATE) return
            absorb(waiting, 0)
            filled = 0
        }
        while (end - at >= RATE) {
            absorb(data, at)
            at += RATE
        }
        data.copyInto(waiting, 0, at, end)
        filled = end - at
    }

    /** The hash of all parts. The object is ready for the next hash afterwards. */
    fun digest(): ByteArray {
        waiting.fill(0, filled)
        waiting[filled] = 0x06
        waiting[RATE - 1] = (waiting[RATE - 1].toInt() or 0x80).toByte()
        absorb(waiting, 0)
        val digest = ByteArray(SIZE)
        for (i in 0 until SIZE / 8) digest.putI64le(i * 8, state[i])
        state.fill(0)
        filled = 0
        return digest
    }

    /** Mixes one block into the state and runs the 24 rounds of Keccak-f[1600]. */
    private fun absorb(block: ByteArray, offset: Int) {
        val s = state
        val t = mixed
        for (i in 0 until RATE / 8) s[i] = s[i] xor block.i64le(offset + i * 8)
        for (constant in ROUNDS) {
            val c0 = s[0] xor s[5] xor s[10] xor s[15] xor s[20]
            val c1 = s[1] xor s[6] xor s[11] xor s[16] xor s[21]
            val c2 = s[2] xor s[7] xor s[12] xor s[17] xor s[22]
            val c3 = s[3] xor s[8] xor s[13] xor s[18] xor s[23]
            val c4 = s[4] xor s[9] xor s[14] xor s[19] xor s[24]
            val d0 = c4 xor c1.rotateLeft(1)
            val d1 = c0 xor c2.rotateLeft(1)
            val d2 = c1 xor c3.rotateLeft(1)
            val d3 = c2 xor c4.rotateLeft(1)
            val d4 = c3 xor c0.rotateLeft(1)

            t[0] = s[0] xor d0
            t[1] = (s[6] xor d1).rotateLeft(44)
            t[2] = (s[12] xor d2).rotateLeft(43)
            t[3] = (s[18] xor d3).rotateLeft(21)
            t[4] = (s[24] xor d4).rotateLeft(14)
            t[5] = (s[3] xor d3).rotateLeft(28)
            t[6] = (s[9] xor d4).rotateLeft(20)
            t[7] = (s[10] xor d0).rotateLeft(3)
            t[8] = (s[16] xor d1).rotateLeft(45)
            t[9] = (s[22] xor d2).rotateLeft(61)
            t[10] = (s[1] xor d1).rotateLeft(1)
            t[11] = (s[7] xor d2).rotateLeft(6)
            t[12] = (s[13] xor d3).rotateLeft(25)
            t[13] = (s[19] xor d4).rotateLeft(8)
            t[14] = (s[20] xor d0).rotateLeft(18)
            t[15] = (s[4] xor d4).rotateLeft(27)
            t[16] = (s[5] xor d0).rotateLeft(36)
            t[17] = (s[11] xor d1).rotateLeft(10)
            t[18] = (s[17] xor d2).rotateLeft(15)
            t[19] = (s[23] xor d3).rotateLeft(56)
            t[20] = (s[2] xor d2).rotateLeft(62)
            t[21] = (s[8] xor d3).rotateLeft(55)
            t[22] = (s[14] xor d4).rotateLeft(39)
            t[23] = (s[15] xor d0).rotateLeft(41)
            t[24] = (s[21] xor d1).rotateLeft(2)

            var row = 0
            while (row < 25) {
                val a = t[row]
                val b = t[row + 1]
                val c = t[row + 2]
                val d = t[row + 3]
                val e = t[row + 4]
                s[row] = a xor (b.inv() and c)
                s[row + 1] = b xor (c.inv() and d)
                s[row + 2] = c xor (d.inv() and e)
                s[row + 3] = d xor (e.inv() and a)
                s[row + 4] = e xor (a.inv() and b)
                row += 5
            }
            s[0] = s[0] xor constant
        }
    }

    companion object {
        /** Size of a hash in bytes. */
        const val SIZE = 32

        /** Number of bytes that go into the state at once. */
        private const val RATE = 136

        private val ROUNDS = longArrayOf(
            0x0000000000000001, 0x0000000000008082, 0x808AL or Long.MIN_VALUE, 0x80008000L or Long.MIN_VALUE, 0x000000000000808B, 0x0000000080000001,
            0x80008081L or Long.MIN_VALUE, 0x8009L or Long.MIN_VALUE, 0x000000000000008A, 0x0000000000000088, 0x0000000080008009, 0x000000008000000A,
            0x000000008000808B, 0x8BL or Long.MIN_VALUE, 0x8089L or Long.MIN_VALUE, 0x8003L or Long.MIN_VALUE, 0x8002L or Long.MIN_VALUE, 0x80L or Long.MIN_VALUE,
            0x000000000000800A, 0x8000000AL or Long.MIN_VALUE, 0x80008081L or Long.MIN_VALUE, 0x8080L or Long.MIN_VALUE, 0x0000000080000001, 0x80008008L or Long.MIN_VALUE,
        )

        /** The hash of several parts, one after the other. */
        fun hash(vararg parts: ByteArray): ByteArray = Sha3().run {
            parts.forEach { update(it) }
            digest()
        }

        fun hash(data: ByteArray, offset: Int, count: Int): ByteArray = Sha3().run {
            update(data, offset, count)
            digest()
        }
    }
}
