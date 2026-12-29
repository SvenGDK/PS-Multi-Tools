// Part of LibAtrac9 by Alex Barney (MIT License, see LICENSE.txt), https://github.com/Thealexbarney/LibAtrac9
package com.psmultitools.core.sound.atrac9

/** Reads numbers of any width up to 25 bits, highest bit first. Behind the end of the data there are only zeros. */
internal class BitReader(private val size: Int) {
    // The three bytes behind the data let every number be read with the same four bytes.
    private val data = ByteArray(size + 3)

    /** Number of the next bit. */
    var position = 0

    /** Takes over new data and starts at its first bit. */
    fun load(source: ByteArray) {
        System.arraycopy(source, 0, data, 0, size)
        position = 0
    }

    fun peek(bits: Int): Int {
        val at = position ushr 3
        if (at >= size || bits == 0) return 0
        val window = (data[at].toInt() shl 24) or ((data[at + 1].toInt() and 0xFF) shl 16) or ((data[at + 2].toInt() and 0xFF) shl 8) or (data[at + 3].toInt() and 0xFF)
        return (window shl (position and 7)) ushr (32 - bits)
    }

    fun read(bits: Int): Int {
        val value = peek(bits)
        position += bits
        return value
    }

    fun readSigned(bits: Int): Int = signed(read(bits), bits)

    fun readFlag(): Boolean = read(1) == 1

    /** Continues at the next full byte. */
    fun align() {
        position = (position + 7) and 7.inv()
    }

    companion object {
        /** Reads the lowest bits of a number as number with sign. */
        fun signed(value: Int, bits: Int): Int = (value shl (32 - bits)) shr (32 - bits)
    }
}
