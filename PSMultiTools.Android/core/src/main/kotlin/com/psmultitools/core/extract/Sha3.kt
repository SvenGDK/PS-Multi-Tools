// The hash function of LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GPL-3.0
package com.psmultitools.core.extract

import com.psmultitools.core.io.putI64le
import com.psmultitools.core.io.u8
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * SHA3-256 (FIPS 202). Android 8 has no such hash. PS5 packages have one for every 64 KB, so it works on whole numbers of 64 bits.
 * One object belongs to one thread at a time.
 */
internal class Sha3 {
    private val state = LongArray(25)
    private var words = LongArray(0)

    fun hash(data: ByteArray, offset: Int = 0, count: Int = data.size - offset): ByteArray = ByteArray(SIZE).also { hash(data, offset, count, it) }

    /** Writes the 32 bytes of the hash to the start of [result]. */
    fun hash(data: ByteArray, offset: Int, count: Int, result: ByteArray) {
        val whole = count / 8
        if (words.size < whole) words = LongArray(whole)
        ByteBuffer.wrap(data, offset, whole * 8).order(ByteOrder.LITTLE_ENDIAN).asLongBuffer().get(words, 0, whole)
        state.fill(0)
        var at = 0
        while (whole - at >= RATE) {
            for (i in 0 until RATE) state[i] = state[i] xor words[at + i]
            permute(state)
            at += RATE
        }
        // The rest of the data has at least one byte of space, because a full part was taken in above.
        val rest = whole - at
        for (i in 0 until rest) state[i] = state[i] xor words[at + i]
        var last = 0L
        val bytes = count - whole * 8
        for (i in 0 until bytes) last = last or (data.u8(offset + whole * 8 + i).toLong() shl (8 * i))
        last = last or (0x06L shl (8 * bytes))
        state[rest] = state[rest] xor last
        state[RATE - 1] = state[RATE - 1] xor Long.MIN_VALUE
        permute(state)
        for (i in 0 until SIZE / 8) result.putI64le(i * 8, state[i])
    }

    companion object {
        const val SIZE = 32

        /** 136 bytes are taken in at once. */
        private const val RATE = 17

        private val ROUNDS = longArrayOf(
            0x0000000000000001L, 0x0000000000008082L, 0x800000000000808AuL.toLong(), 0x8000000080008000uL.toLong(),
            0x000000000000808BL, 0x0000000080000001L, 0x8000000080008081uL.toLong(), 0x8000000000008009uL.toLong(),
            0x000000000000008AL, 0x0000000000000088L, 0x0000000080008009L, 0x000000008000000AL,
            0x000000008000808BL, 0x800000000000008BuL.toLong(), 0x8000000000008089uL.toLong(), 0x8000000000008003uL.toLong(),
            0x8000000000008002uL.toLong(), 0x8000000000000080uL.toLong(), 0x000000000000800AL, 0x800000008000000AuL.toLong(),
            0x8000000080008081uL.toLong(), 0x8000000000008080uL.toLong(), 0x0000000080000001L, 0x8000000080008008uL.toLong(),
        )

        /** The hash of several parts as if they were one. */
        fun of(vararg parts: ByteArray): ByteArray {
            val all = ByteArray(parts.sumOf { it.size })
            var at = 0
            for (part in parts) {
                part.copyInto(all, at)
                at += part.size
            }
            return Sha3().hash(all)
        }

        /** Keccak-f[1600]. The 25 numbers are local variables, because the access to an array would take most of the time. */
        private fun permute(state: LongArray) {
            var a00 = state[0]
            var a01 = state[1]
            var a02 = state[2]
            var a03 = state[3]
            var a04 = state[4]
            var a05 = state[5]
            var a06 = state[6]
            var a07 = state[7]
            var a08 = state[8]
            var a09 = state[9]
            var a10 = state[10]
            var a11 = state[11]
            var a12 = state[12]
            var a13 = state[13]
            var a14 = state[14]
            var a15 = state[15]
            var a16 = state[16]
            var a17 = state[17]
            var a18 = state[18]
            var a19 = state[19]
            var a20 = state[20]
            var a21 = state[21]
            var a22 = state[22]
            var a23 = state[23]
            var a24 = state[24]
            for (constant in ROUNDS) {
                val c0 = a00 xor a05 xor a10 xor a15 xor a20
                val c1 = a01 xor a06 xor a11 xor a16 xor a21
                val c2 = a02 xor a07 xor a12 xor a17 xor a22
                val c3 = a03 xor a08 xor a13 xor a18 xor a23
                val c4 = a04 xor a09 xor a14 xor a19 xor a24
                val d0 = c4 xor c1.rotateLeft(1)
                val d1 = c0 xor c2.rotateLeft(1)
                val d2 = c1 xor c3.rotateLeft(1)
                val d3 = c2 xor c4.rotateLeft(1)
                val d4 = c3 xor c0.rotateLeft(1)

                val b00 = a00 xor d0
                val b10 = (a01 xor d1).rotateLeft(1)
                val b20 = (a02 xor d2).rotateLeft(62)
                val b05 = (a03 xor d3).rotateLeft(28)
                val b15 = (a04 xor d4).rotateLeft(27)
                val b16 = (a05 xor d0).rotateLeft(36)
                val b01 = (a06 xor d1).rotateLeft(44)
                val b11 = (a07 xor d2).rotateLeft(6)
                val b21 = (a08 xor d3).rotateLeft(55)
                val b06 = (a09 xor d4).rotateLeft(20)
                val b07 = (a10 xor d0).rotateLeft(3)
                val b17 = (a11 xor d1).rotateLeft(10)
                val b02 = (a12 xor d2).rotateLeft(43)
                val b12 = (a13 xor d3).rotateLeft(25)
                val b22 = (a14 xor d4).rotateLeft(39)
                val b23 = (a15 xor d0).rotateLeft(41)
                val b08 = (a16 xor d1).rotateLeft(45)
                val b18 = (a17 xor d2).rotateLeft(15)
                val b03 = (a18 xor d3).rotateLeft(21)
                val b13 = (a19 xor d4).rotateLeft(8)
                val b14 = (a20 xor d0).rotateLeft(18)
                val b24 = (a21 xor d1).rotateLeft(2)
                val b09 = (a22 xor d2).rotateLeft(61)
                val b19 = (a23 xor d3).rotateLeft(56)
                val b04 = (a24 xor d4).rotateLeft(14)

                a00 = b00 xor (b01.inv() and b02) xor constant
                a01 = b01 xor (b02.inv() and b03)
                a02 = b02 xor (b03.inv() and b04)
                a03 = b03 xor (b04.inv() and b00)
                a04 = b04 xor (b00.inv() and b01)
                a05 = b05 xor (b06.inv() and b07)
                a06 = b06 xor (b07.inv() and b08)
                a07 = b07 xor (b08.inv() and b09)
                a08 = b08 xor (b09.inv() and b05)
                a09 = b09 xor (b05.inv() and b06)
                a10 = b10 xor (b11.inv() and b12)
                a11 = b11 xor (b12.inv() and b13)
                a12 = b12 xor (b13.inv() and b14)
                a13 = b13 xor (b14.inv() and b10)
                a14 = b14 xor (b10.inv() and b11)
                a15 = b15 xor (b16.inv() and b17)
                a16 = b16 xor (b17.inv() and b18)
                a17 = b17 xor (b18.inv() and b19)
                a18 = b18 xor (b19.inv() and b15)
                a19 = b19 xor (b15.inv() and b16)
                a20 = b20 xor (b21.inv() and b22)
                a21 = b21 xor (b22.inv() and b23)
                a22 = b22 xor (b23.inv() and b24)
                a23 = b23 xor (b24.inv() and b20)
                a24 = b24 xor (b20.inv() and b21)
            }
            state[0] = a00
            state[1] = a01
            state[2] = a02
            state[3] = a03
            state[4] = a04
            state[5] = a05
            state[6] = a06
            state[7] = a07
            state[8] = a08
            state[9] = a09
            state[10] = a10
            state[11] = a11
            state[12] = a12
            state[13] = a13
            state[14] = a14
            state[15] = a15
            state[16] = a16
            state[17] = a17
            state[18] = a18
            state[19] = a19
            state[20] = a20
            state[21] = a21
            state[22] = a22
            state[23] = a23
            state[24] = a24
        }
    }
}
