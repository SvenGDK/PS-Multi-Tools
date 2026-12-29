package com.psmultitools.core.imaging

import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.hasAt
import com.psmultitools.core.io.i32be
import com.psmultitools.core.io.i32le
import com.psmultitools.core.io.u16be
import com.psmultitools.core.io.u16le
import com.psmultitools.core.io.u32be
import com.psmultitools.core.io.u32le
import com.psmultitools.core.io.u8
import com.psmultitools.core.text.t
import kotlin.math.abs

/** Tells the size of a picture from its first bytes. Android decodes all common formats itself. The textures of the consoles (DDS) need [DdsImage], HDR screenshots need [JpegXrImage]. */
object Pictures {
    private const val MAX_SIDE = 65535L
    private const val MAX_PIXELS = 16384L * 16384

    fun isPng(picture: ByteArray): Boolean = picture.size > 8 && picture.u32be(0) == 0x89504E47L && picture.u32be(4) == 0x0D0A1A0AL

    /** Size of a PNG, JPG, JPEG XR, BMP, WebP, GIF, ICO or DDS file, for photos of phones after they were turned upright. */
    fun sizeOf(picture: ByteArray): PictureSize {
        if (DdsImage.isDds(picture)) return DdsImage.sizeOf(picture)
        if (JpegXrImage.isJpegXr(picture)) return JpegXrImage.sizeOf(picture)
        val size = try {
            readSize(picture)
        } catch (_: IndexOutOfBoundsException) {
            null
        }
        val (width, height) = size ?: throw FormatException(t("The picture is damaged or has an unknown format. PNG, JPG, JPEG XR, BMP, WebP, GIF, ICO and DDS work."))
        checkSize(width, height)
        return PictureSize(width.toInt(), height.toInt())
    }

    /** A picture that Android can show: DDS textures and HDR screenshots become PNG files, all others stay as they are. Fails when the picture is damaged. */
    fun toDisplayable(picture: ByteArray): ByteArray {
        if (DdsImage.isDds(picture)) return DdsImage.decode(picture).toPng()
        if (JpegXrImage.isJpegXr(picture)) return JpegXrImage.decode(picture).toPng()
        sizeOf(picture)
        return picture
    }

    /** Stops at sizes that no console picture has. */
    internal fun checkSize(width: Long, height: Long, maxPixels: Long = MAX_PIXELS) {
        if (width !in 1..MAX_SIDE || height !in 1..MAX_SIDE || width * height > maxPixels) throw FormatException(t("The picture has a size that cannot be read ({0} x {1}).", width, height))
    }

    private fun readSize(data: ByteArray): Pair<Long, Long>? = when {
        isPng(data) -> if (data.hasAt(12, "IHDR")) data.u32be(16) to data.u32be(20) else null
        data.hasAt(0, "\u00FF\u00D8\u00FF") -> readJpg(data)
        data.hasAt(0, "GIF8") -> data.u16le(6).toLong() to data.u16le(8).toLong()
        // The height of a BMP is negative when its first row is the upper one.
        data.hasAt(0, "BM") -> if (data.u32le(14) == 12L) data.u16le(18).toLong() to data.u16le(20).toLong() else data.i32le(18).toLong() to abs(data.i32le(22).toLong())
        data.hasAt(0, "RIFF") && data.hasAt(8, "WEBP") -> readWebp(data)
        data.i32be(0) == 0x00000100 -> readIco(data)
        else -> null
    }

    private fun readWebp(data: ByteArray): Pair<Long, Long>? = when {
        data.hasAt(12, "VP8 ") -> (data.u16le(26) and 0x3FFF).toLong() to (data.u16le(28) and 0x3FFF).toLong()
        data.hasAt(12, "VP8L") -> data.i32le(21).let { ((it and 0x3FFF) + 1L) to (((it ushr 14) and 0x3FFF) + 1L) }
        data.hasAt(12, "VP8X") -> ((data.u32le(24) and 0xFFFFFF) + 1) to ((data.u32le(26) ushr 8) + 1)
        else -> null
    }

    /** The largest picture of an icon. The number 0 stands for 256 pixels. */
    private fun readIco(data: ByteArray): Pair<Long, Long>? = (0 until data.u16le(4))
        .map { sideOf(data.u8(6 + it * 16)) to sideOf(data.u8(7 + it * 16)) }
        .maxByOrNull { it.first * it.second }

    private fun sideOf(value: Int): Long = if (value == 0) 256 else value.toLong()

    private fun readJpg(data: ByteArray): Pair<Long, Long>? {
        var isTurned = false
        var at = 2
        while (at + 4 <= data.size) {
            if (data.u8(at) != 0xFF) return null
            val marker = data.u8(at + 1)
            // Fill bytes and markers without content.
            if (marker == 0xFF) {
                at++
                continue
            }
            if (marker == 0x01 || marker in 0xD0..0xD8) {
                at += 2
                continue
            }
            val length = data.u16be(at + 2)
            if (length < 2 || marker == 0xD9 || marker == 0xDA) return null
            if (marker == 0xE1 && data.hasAt(at + 4, "Exif\u0000\u0000")) isTurned = isTurned || isTurned(data, at + 10, minOf(data.size, at + 2 + length))
            // C4, C8 and CC are tables, all others from C0 to CF are the start of the picture.
            if (marker in 0xC0..0xCF && marker != 0xC4 && marker != 0xC8 && marker != 0xCC) {
                val height = data.u16be(at + 5).toLong()
                val width = data.u16be(at + 7).toLong()
                return if (isTurned) height to width else width to height
            }
            at += 2 + length
        }
        return null
    }

    /** Photos of phones are stored lying and carry the direction as a number. From 5 on width and height change places. */
    private fun isTurned(data: ByteArray, start: Int, end: Int): Boolean {
        val isLittle = data.hasAt(start, "II")
        if (!isLittle && !data.hasAt(start, "MM")) return false
        fun short(at: Int) = if (at + 2 > end) 0 else if (isLittle) data.u16le(at) else data.u16be(at)
        fun int(at: Int) = if (at + 4 > end) 0L else if (isLittle) data.u32le(at) else data.u32be(at)
        val list = start + int(start + 4)
        if (list + 2 > end) return false
        for (i in 0 until short(list.toInt())) {
            val item = list.toInt() + 2 + i * 12
            if (item + 12 > end) return false
            if (short(item) == 0x0112) return short(item + 8) in 5..8
        }
        return false
    }
}
