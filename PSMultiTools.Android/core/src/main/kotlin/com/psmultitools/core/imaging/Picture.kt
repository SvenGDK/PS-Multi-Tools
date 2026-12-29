package com.psmultitools.core.imaging

/**
 * A picture in memory.
 * @property argb One number for each pixel, row by row, with alpha, red, green and blue from the highest to the lowest byte. The bitmaps of Android use the same order.
 */
class Picture(val width: Int, val height: Int, val argb: IntArray) {
    init {
        require(width > 0 && height > 0 && argb.size.toLong() == width.toLong() * height)
    }

    /** True when no pixel is transparent. */
    val isOpaque: Boolean by lazy { argb.all { it ushr 24 == 255 } }

    /** The picture as PNG file. */
    fun toPng(): ByteArray = PngWriter.write(this)
}

/** Width and height in pixels. */
data class PictureSize(val width: Int, val height: Int)
