// Part of LibAtrac9 by Alex Barney (MIT License, see LICENSE.txt), https://github.com/Thealexbarney/LibAtrac9
package com.psmultitools.core.sound.atrac9

/**
 * A Huffman code. A symbol has one, two or four values, [valuesPower] is that number as power of two.
 * See [HuffmanTables] for the two texts.
 */
internal class HuffmanCodebook(private val valuesPower: Int, lengths: String, codes: String) {
    /** Bits of one value. */
    val valueBits: Int = Integer.numberOfTrailingZeros(lengths.length) shr valuesPower

    /** Length of the longest code. */
    private val maxBits: Int = lengths.maxOf { digit(it) }

    /** For every pattern of [maxBits] bits the symbol that it starts with, and the length of its code from bit 8 on. */
    private val symbols = ShortArray(1 shl maxBits)

    init {
        var next = 0
        lengths.forEachIndexed { symbol, sign ->
            val length = digit(sign)
            if (length == 0) return@forEachIndexed
            val code = digit(codes[next]) * 36 + digit(codes[next + 1])
            next += 2
            val first = code shl (maxBits - length)
            symbols.fill((symbol or (length shl 8)).toShort(), first, first + (1 shl (maxBits - length)))
        }
    }

    private fun digit(sign: Char): Int = Character.digit(sign, 36)

    /** Reads one symbol. */
    fun read(reader: BitReader): Int {
        val entry = symbols[reader.peek(maxBits)].toInt()
        reader.position += entry shr 8
        return entry and 0xFF
    }

    /** Reads symbols and writes their values with sign to a part of the array. */
    fun readValues(reader: BitReader, target: IntArray, start: Int, count: Int) {
        val perSymbol = 1 shl valuesPower
        val shift = 32 - valueBits
        var at = start
        repeat(count shr valuesPower) {
            var symbol = read(reader)
            for (i in 0 until perSymbol) {
                target[at++] = (symbol shl shift) shr shift
                symbol = symbol shr valueBits
            }
        }
    }
}
