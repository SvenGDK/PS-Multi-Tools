package com.psmultitools.core.imaging

import com.psmultitools.core.io.i32be
import com.psmultitools.core.io.indexOf
import com.psmultitools.core.io.u16be
import com.psmultitools.core.io.u32be
import com.psmultitools.core.io.u8

/** Finds out if an ICC profile belongs to an HDR picture whose numbers follow the PQ curve (SMPTE ST 2084). */
internal object JpegXrProfile {
    private const val HEADER_SIZE = 128
    private const val ENTRY_SIZE = 12
    private const val MAX_TAGS = 200
    private const val MAX_TEXT = 4096
    private const val TABLE_OFFSET = 12

    private const val NAME_TAG = 0x64657363
    private const val CODES_TAG = 0x63696370
    private const val RED_CURVE_TAG = 0x72545243
    private const val GRAY_CURVE_TAG = 0x6B545243
    private const val CURVE_KIND = 0x63757276

    /** Place of the number for the curve in the tag cicp, and the number that stands for PQ. */
    private const val CURVE_OF_CODES = 9
    private const val PQ_CODE = 16

    fun isPq(profile: ByteArray): Boolean {
        if (profile.size < HEADER_SIZE + 4) return false
        var isNamed = false
        var hasCurve = false
        for (i in 0 until minOf(profile.u32be(HEADER_SIZE), MAX_TAGS.toLong()).toInt()) {
            val entry = HEADER_SIZE + 4 + i * ENTRY_SIZE
            if (entry + ENTRY_SIZE > profile.size) break
            if (profile.u32be(entry + 4) + profile.u32be(entry + 8) > profile.size) continue
            val start = profile.i32be(entry + 4)
            val length = profile.i32be(entry + 8)
            when (profile.i32be(entry)) {
                // Numbers for the kind of the colors, for the curve and for the matrix. They are more exact than everything else.
                CODES_TAG -> if (length > CURVE_OF_CODES) return profile.u8(start + CURVE_OF_CODES) == PQ_CODE
                NAME_TAG -> isNamed = hasPqName(profile, start, start + minOf(length, MAX_TEXT))
                RED_CURVE_TAG, GRAY_CURVE_TAG -> hasCurve = hasCurve || isPqCurve(profile, start, length)
            }
        }
        return isNamed || hasCurve
    }

    /** The PS5 names its profile "ScreenCapturePQ". The text has one or two bytes for each letter. */
    private fun hasPqName(profile: ByteArray, start: Int, end: Int): Boolean =
        profile.indexOf("PQ".toByteArray(), start, end) >= 0 || profile.indexOf("P\u0000Q".toByteArray(), start, end) >= 0

    /** The PQ curve is much darker in the middle than all other ones. */
    private fun isPqCurve(profile: ByteArray, start: Int, length: Int): Boolean {
        if (length < TABLE_OFFSET || profile.i32be(start) != CURVE_KIND) return false
        val count = profile.u32be(start + 8)
        if (count < 16 || TABLE_OFFSET + count * 2 > length) return false
        val table = start + TABLE_OFFSET
        val middle = profile.u16be(table + (count / 2).toInt() * 2) / 65535.0
        val upper = profile.u16be(table + (count * 3 / 4).toInt() * 2) / 65535.0
        return middle < 0.05 && upper < 0.45
    }
}
