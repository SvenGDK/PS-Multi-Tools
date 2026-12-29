package com.psmultitools.core.imaging

import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.hasAt
import com.psmultitools.core.io.u16le
import com.psmultitools.core.io.u32le
import com.psmultitools.core.io.u8
import com.psmultitools.core.text.t

/**
 * The outer part of a JPEG XR file: a list of tags as in TIFF files, it tells where the picture, its transparency and its color profile are.
 * @property width Size that the tags tell, 0 when there is none. The one of the picture itself counts.
 * @property orientation How the picture has to be turned: 0 not at all, 1 to 3 mirrored (1: upside down, 2: left and right), 4 a quarter to the right, 5 to 7 the same and mirrored after it.
 * @property imageOffset Place of the picture in the file.
 * @property alphaOffset Place of the transparency when it is stored as a picture of its own, otherwise 0.
 * @property isPremultiplied The colors were multiplied with the transparency.
 */
internal class JpegXrContainer private constructor(
    val width: Int = 0, val height: Int = 0, val orientation: Int = 0, val imageOffset: Int = 0, val alphaOffset: Int = 0,
    val profileOffset: Int = 0, val profileLength: Int = 0, val isPremultiplied: Boolean = false,
) {
    companion object {
        private const val HEADER_SIZE = 8
        private const val ENTRY_SIZE = 12
        private const val FORMAT_SIZE = 16

        private const val FORMAT_TAG = 0xBC01
        private const val ORIENTATION_TAG = 0xBC02
        private const val WIDTH_TAG = 0xBC80
        private const val HEIGHT_TAG = 0xBC81
        private const val IMAGE_TAG = 0xBCC0
        private const val ALPHA_TAG = 0xBCC2
        private const val ALPHA_SIZE_TAG = 0xBCC3
        private const val PROFILE_TAG = 0x8773

        /** Most pixel formats only differ in the last byte of their number. */
        private const val COMMON_FORMAT = "\u0024\u00C3\u00DD\u006F\u0003\u004E\u00FE\u004B\u00B1\u0085\u003D\u0077\u0076\u008D\u00C9"

        /** PRGBA with 32 bits: 3CC4A650-A527-4D37-A916-3142C7EBEDBA. */
        private const val PREMULTIPLIED_RGBA = "\u0050\u00A6\u00C4\u003C\u0027\u00A5\u0037\u004D\u00A9\u0016\u0031\u0042\u00C7\u00EB\u00ED\u00BA"

        /** PRGBA with half floating point numbers: 58AD26C2-C623-4D9D-B320-387E49F8C442. */
        private const val PREMULTIPLIED_HALF = "\u00C2\u0026\u00AD\u0058\u0023\u00C6\u009D\u004D\u00B3\u0020\u0038\u007E\u0049\u00F8\u00C4\u0042"

        fun isJpegXr(file: ByteArray): Boolean = (file.size >= 4 && file.hasAt(0, "II\u00BC") && file.u8(3) <= 1) || file.hasAt(0, JpegXrHeader.SIGNATURE)

        /** Reads the tags of a file, or gives null when it is something else. */
        fun read(file: ByteArray): JpegXrContainer? {
            // Some programs only write the picture without the tags.
            if (file.hasAt(0, JpegXrHeader.SIGNATURE)) return JpegXrContainer()
            if (!isJpegXr(file) || file.size < HEADER_SIZE) return null

            val list = file.u32le(4)
            if (list + 2 > file.size) throw incompletePicture()
            val count = file.u16le(list.toInt())
            if (list + 2 + count * ENTRY_SIZE > file.size) throw incompletePicture()

            var width = 0L
            var height = 0L
            var image = 0L
            var alpha = 0L
            var alphaSize = 0L
            var profile = 0L
            var profileLength = 0L
            var orientation = 0L
            var format = 0L
            for (i in 0 until count) {
                val entry = list.toInt() + 2 + i * ENTRY_SIZE
                val value = when (file.u16le(entry + 2)) {
                    1 -> file.u8(entry + 8).toLong()
                    3 -> file.u16le(entry + 8).toLong()
                    else -> file.u32le(entry + 8)
                }
                when (file.u16le(entry)) {
                    // This value is the place of 16 bytes, the kind of the tag does not matter.
                    FORMAT_TAG -> format = file.u32le(entry + 8)
                    ORIENTATION_TAG -> orientation = value
                    WIDTH_TAG -> width = value
                    HEIGHT_TAG -> height = value
                    IMAGE_TAG -> image = value
                    ALPHA_TAG -> alpha = value
                    ALPHA_SIZE_TAG -> alphaSize = value
                    PROFILE_TAG -> {
                        profile = file.u32le(entry + 8)
                        profileLength = file.u32le(entry + 4)
                    }
                }
            }
            if (image == 0L) throw damagedPicture()

            val number = if (format + FORMAT_SIZE <= file.size) format.toInt() else 0
            val kind = if (file.hasAt(number, COMMON_FORMAT)) file.u8(number + FORMAT_SIZE - 1) else 0
            if (kind in 0x43..0x56) throw FormatException(t("PS Multi Tools cannot read the JPEG XR format {0}.", "%02X".format(kind)))
            val hasProfile = profile + profileLength <= file.size
            return JpegXrContainer(
                toInt(width), toInt(height), if (orientation in 1..7) orientation.toInt() else 0,
                toInt(image), if (alphaSize > 0) toInt(alpha) else 0, if (hasProfile) profile.toInt() else 0, if (hasProfile) profileLength.toInt() else 0,
                // The common formats are PBGRA with 32 bits, PRGBA with 64 bits and PRGBA with 128 bits.
                kind == 0x10 || kind == 0x17 || kind == 0x1A || file.hasAt(number, PREMULTIPLIED_RGBA) || file.hasAt(number, PREMULTIPLIED_HALF),
            )
        }

        /** Numbers that are too large are always outside of the file. */
        private fun toInt(value: Long): Int = minOf(value, Int.MAX_VALUE.toLong()).toInt()
    }
}
