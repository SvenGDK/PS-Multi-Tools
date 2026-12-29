// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
// The library names "ooz" by Powzix as the source of this part, https://github.com/powzix/ooz. License: GPL-3.0
package com.psmultitools.core.builder

/** Collects bits into bytes, the top bit first. */
internal class KrakenBitWriter {
    private var bytes = ByteArray(256)
    private var size = 0
    private var bits = 0L
    private var waiting = 0

    fun clear() {
        size = 0
        bits = 0
        waiting = 0
    }

    /** Writes the low [count] bits of a value, at most 32. */
    fun write(value: Int, count: Int) {
        bits = (bits shl count) or (value.toLong() and 0xFFFFFFFFL)
        waiting += count
        while (waiting >= 8) {
            waiting -= 8
            if (size == bytes.size) bytes = bytes.copyOf(2 * size)
            bytes[size++] = (bits shr waiting).toByte()
        }
    }

    /**
     * Writes a number of at least 1. The zeros in front of it tell how many bits it has.
     * @param saved How many bits of the longest form are left out. Numbers have a smallest length then.
     */
    fun writeNumber(value: Int, saved: Int) = write(value, bitsOfNumber(value, saved))

    /** Fills the last byte up with zeros and copies all bytes. Returns the end of them in [target]. */
    fun copyTo(target: ByteArray, start: Int): Int {
        if (waiting > 0) write(0, 8 - waiting)
        System.arraycopy(bytes, 0, target, start, size)
        return start + size
    }

    /** The same from the end on, for the part that is read from there. */
    fun copyBackwards(target: ByteArray, end: Int) {
        if (waiting > 0) write(0, 8 - waiting)
        for (i in 0 until size) target[end - 1 - i] = bytes[i]
    }

    companion object {
        /** Number of bits that [writeNumber] needs. */
        fun bitsOfNumber(value: Int, saved: Int) = 2 * (32 - value.countLeadingZeroBits()) - saved
    }
}

/** A part that is read from both ends: entries with an even number from the front, the others from the back. All entries are counted before they are written. */
internal class KrakenTwoWayBits {
    private var counted = 0
    private var written = 0
    private var front = 0
    private var back = 0
    private val frontBits = KrakenBitWriter()
    private val backBits = KrakenBitWriter()

    /** Size of the part in bytes. */
    val size get() = (front + 7 shr 3) + (back + 7 shr 3)

    fun clear() {
        counted = 0
        written = 0
        front = 0
        back = 0
        frontBits.clear()
        backBits.clear()
    }

    /** Counts an entry with this many bits. */
    fun add(bits: Int) {
        if (counted++ and 1 == 0) front += bits else back += bits
    }

    /** The writer for the next entry. */
    fun next() = if (written++ and 1 == 0) frontBits else backBits

    /** Copies the entries to [start]. */
    fun copyTo(target: ByteArray, start: Int) {
        backBits.copyBackwards(target, start + size)
        frontBits.copyTo(target, start)
    }
}
