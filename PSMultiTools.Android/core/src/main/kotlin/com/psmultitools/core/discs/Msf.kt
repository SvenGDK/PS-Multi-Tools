package com.psmultitools.core.discs

import com.psmultitools.core.io.u8

/** Positions on a CD as minutes, seconds and frames. One second has 75 frames (sectors). */
object Msf {
    const val PER_SECOND = 75
    const val PER_MINUTE = 60 * PER_SECOND

    /** The two seconds before the first track. Sector 0 of an image is at 00:02:00 on the disc. */
    const val LEAD_IN = 2 * PER_SECOND

    /** "MM:SS:FF" of a sector number. */
    fun format(sector: Long): String = "${two(sector / PER_MINUTE)}:${two(sector / PER_SECOND % 60)}:${two(sector % PER_SECOND)}"

    fun format(sector: Int): String = format(sector.toLong())

    /** Sector number of "MM:SS:FF", or null when the text has another form. */
    fun parse(text: String): Int? {
        val parts = text.split(':')
        if (parts.size != 3) return null
        val (minutes, seconds, frames) = parts.map { digits(it)?.takeIf { number -> number <= 9999 } ?: return null }
        return minutes * PER_MINUTE + seconds * PER_SECOND + frames
    }

    /** Two decimal digits in one byte, 59 becomes 0x59. */
    fun toBcd(number: Long): Byte = (number / 10 % 10 * 16 + number % 10).toByte()

    fun toBcd(number: Int): Byte = toBcd(number.toLong())

    fun fromBcd(number: Int): Int = (number shr 4) * 10 + (number and 15)

    /** Writes minute, second and frame as three BCD bytes. */
    fun writeBcd(target: ByteArray, offset: Int, sector: Long) {
        target[offset] = toBcd(sector / PER_MINUTE)
        target[offset + 1] = toBcd(sector / PER_SECOND % 60)
        target[offset + 2] = toBcd(sector % PER_SECOND)
    }

    /** Reads three BCD bytes. Null when they are no digits. */
    fun readBcd(source: ByteArray, offset: Int): Int? {
        for (i in offset until offset + 3) if ((source.u8(i) and 15) > 9 || (source.u8(i) shr 4) > 9) return null
        return fromBcd(source.u8(offset)) * PER_MINUTE + fromBcd(source.u8(offset + 1)) * PER_SECOND + fromBcd(source.u8(offset + 2))
    }

    private fun two(number: Long) = number.toString().padStart(2, '0')
}

/** A number that has only the digits 0 to 9. Null for signs, spaces, letters and numbers over 32 bits. */
internal fun digits(text: String): Int? = if (text.isNotEmpty() && text.all { it in '0'..'9' }) text.toIntOrNull() else null
