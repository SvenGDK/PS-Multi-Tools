package com.psmultitools.core.imaging

import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.hasAt
import com.psmultitools.core.io.i32le
import com.psmultitools.core.io.u16le
import com.psmultitools.core.io.u32le
import com.psmultitools.core.io.u8
import com.psmultitools.core.text.t
import java.util.stream.IntStream

/** DDS textures: BC1 to BC7 and the common formats without compression. Only the first and largest picture of a file is read. */
object DdsImage {
    private const val HEADER_SIZE = 128
    private const val EXTENDED_HEADER_SIZE = 148

    /** A phone has not enough memory for more. The largest pictures of the consoles have 3840 x 2160 pixels. */
    private const val MAX_PIXELS = 1L shl 25

    /** Pixel layout: bits per pixel and the masks of red, green, blue and alpha. Grey formats use one mask for all colors. */
    private class Masks(val bits: Int, val red: Int, val green: Int, val blue: Int, val alpha: Int)

    /** The formats that store blocks of 4 x 4 pixels. [blockSize] is the number of bytes for one of them. */
    private enum class BlockFormat(val blockSize: Int) { Bc1(8), Bc2(16), Bc3(16), Bc4(8), Bc5(16), Bc6Unsigned(16), Bc6Signed(16), Bc7(16) }

    private class Header(val width: Int, val height: Int, val dataOffset: Int, val pitch: Int, val format: BlockFormat?, val masks: Masks?)

    fun isDds(data: ByteArray): Boolean = data.size >= HEADER_SIZE && data.hasAt(0, "DDS ")

    fun sizeOf(dds: ByteArray): PictureSize = readHeader(dds).run { PictureSize(width, height) }

    fun decode(dds: ByteArray): Picture {
        val header = readHeader(dds)
        Pictures.checkSize(header.width.toLong(), header.height.toLong(), MAX_PIXELS)
        return Picture(header.width, header.height, if (header.masks != null) readPlain(dds, header, header.masks) else readBlocks(dds, header, header.format!!))
    }

    private fun readBlocks(dds: ByteArray, header: Header, format: BlockFormat): IntArray {
        val columns = (header.width + 3) / 4
        val rows = (header.height + 3) / 4
        val line = columns * format.blockSize
        if (dds.size - header.dataOffset < line.toLong() * rows) throw FormatException(t("The DDS picture is incomplete."))
        val pixels = IntArray(header.width * header.height)
        IntStream.range(0, rows).parallel().forEach { row ->
            val decoder = decoderFor(format)
            val block = IntArray(16)
            for (column in 0 until columns) {
                decoder.decode(dds, header.dataOffset + row * line + column * format.blockSize, block)
                // The last blocks can be larger than the picture.
                val x = column * 4
                val count = minOf(4, header.width - x)
                for (y in 0 until minOf(4, header.height - row * 4)) block.copyInto(pixels, (row * 4 + y) * header.width + x, y * 4, y * 4 + count)
            }
        }
        return pixels
    }

    private fun decoderFor(format: BlockFormat): BlockDecoder = when (format) {
        BlockFormat.Bc1 -> Bc1Decoder()
        BlockFormat.Bc2 -> Bc2Decoder()
        BlockFormat.Bc3 -> Bc3Decoder()
        BlockFormat.Bc4 -> Bc4Decoder()
        BlockFormat.Bc5 -> Bc5Decoder()
        BlockFormat.Bc6Unsigned -> Bc6Decoder(isSigned = false)
        BlockFormat.Bc6Signed -> Bc6Decoder(isSigned = true)
        BlockFormat.Bc7 -> Bc7Decoder()
    }

    private fun readPlain(dds: ByteArray, header: Header, masks: Masks): IntArray {
        val bytes = masks.bits / 8
        val line = header.width * bytes
        val available = dds.size - header.dataOffset
        val pitch = if (header.pitch >= line && header.pitch.toLong() * header.height <= available) header.pitch else line
        if (pitch.toLong() * (header.height - 1) + line > available) throw FormatException(t("The DDS picture is incomplete."))
        val red = Channel(masks.red, 0)
        val green = Channel(masks.green, 0)
        val blue = Channel(masks.blue, 0)
        val alpha = Channel(masks.alpha, 255)
        val pixels = IntArray(header.width * header.height)
        var at = 0
        for (y in 0 until header.height) {
            var place = header.dataOffset + y * pitch
            for (x in 0 until header.width) {
                val value = when (bytes) {
                    1 -> dds.u8(place)
                    2 -> dds.u16le(place)
                    3 -> dds.u16le(place) or (dds.u8(place + 2) shl 16)
                    else -> dds.i32le(place)
                }
                pixels[at++] = (alpha.of(value) shl 24) or (red.of(value) shl 16) or (green.of(value) shl 8) or blue.of(value)
                place += bytes
            }
        }
        return pixels
    }

    /** Cuts out one color and scales it to 0 to 255. */
    private class Channel(private val mask: Int, private val missing: Int) {
        private val shift = if (mask == 0) 0 else Integer.numberOfTrailingZeros(mask)
        private val highest = (mask ushr shift).toLong() and 0xFFFFFFFFL

        fun of(value: Int): Int = when {
            mask == 0 -> missing
            highest == 255L -> (value ushr shift) and 0xFF
            else -> ((((value and mask) ushr shift).toLong() and 0xFFFFFFFFL) * 255 + highest / 2).let { it / highest }.toInt()
        }
    }

    private fun readHeader(dds: ByteArray): Header {
        if (!isDds(dds)) throw FormatException(t("This is not a DDS picture."))
        val height = dds.u32le(0x0C)
        val width = dds.u32le(0x10)
        Pictures.checkSize(width, height)
        val pixelFlags = dds.i32le(0x50)
        val pitch = if (dds.i32le(8) and 0x8 != 0) maxOf(0, dds.i32le(0x14)) else 0
        fun blocks(offset: Int, format: BlockFormat) = Header(width.toInt(), height.toInt(), offset, pitch, format, null)
        fun plain(offset: Int, masks: Masks) = Header(width.toInt(), height.toInt(), offset, pitch, null, masks)

        if (pixelFlags and 0x4 == 0) {
            val bits = dds.i32le(0x58)
            if (bits != 8 && bits != 16 && bits != 24 && bits != 32) throw FormatException(t("DDS pictures with {0} bits per pixel cannot be read.", bits))
            val red = dds.i32le(0x5C)
            // Grey pictures use only the red mask.
            val isGrey = pixelFlags and 0x20000 != 0
            return plain(HEADER_SIZE, Masks(bits, red, if (isGrey) red else dds.i32le(0x60), if (isGrey) red else dds.i32le(0x64), if (pixelFlags and 0x3 != 0) dds.i32le(0x68) else 0))
        }

        val name = String(dds, 0x54, 4, Charsets.ISO_8859_1)
        when (name) {
            "DXT1" -> return blocks(HEADER_SIZE, BlockFormat.Bc1)
            "DXT2", "DXT3" -> return blocks(HEADER_SIZE, BlockFormat.Bc2)
            "DXT4", "DXT5" -> return blocks(HEADER_SIZE, BlockFormat.Bc3)
            "ATI1", "BC4U" -> return blocks(HEADER_SIZE, BlockFormat.Bc4)
            "ATI2", "BC5U" -> return blocks(HEADER_SIZE, BlockFormat.Bc5)
        }
        if (name != "DX10" || dds.size < EXTENDED_HEADER_SIZE) throw FormatException(t("The DDS format {0} cannot be read.", if (name.all { it in '!'..'~' }) name else dds.u32le(0x54).toString()))

        val format = dds.u32le(0x80)
        fun extended(blocks: BlockFormat) = blocks(EXTENDED_HEADER_SIZE, blocks)
        fun masks(bits: Int, red: Int, green: Int, blue: Int, alpha: Int) = plain(EXTENDED_HEADER_SIZE, Masks(bits, red, green, blue, alpha))
        return when (format) {
            in 70..72 -> extended(BlockFormat.Bc1)
            in 73..75 -> extended(BlockFormat.Bc2)
            in 76..78 -> extended(BlockFormat.Bc3)
            79L, 80L -> extended(BlockFormat.Bc4)
            82L, 83L -> extended(BlockFormat.Bc5)
            94L, 95L -> extended(BlockFormat.Bc6Unsigned)
            96L -> extended(BlockFormat.Bc6Signed)
            in 97..99 -> extended(BlockFormat.Bc7)
            in 27..30 -> masks(32, 0xFF, 0xFF00, 0xFF0000, 0xFF shl 24)
            87L, 90L, 91L -> masks(32, 0xFF0000, 0xFF00, 0xFF, 0xFF shl 24)
            88L, 92L, 93L -> masks(32, 0xFF0000, 0xFF00, 0xFF, 0)
            24L -> masks(32, 0x3FF, 0xFFC00, 0x3FF00000, 0x3 shl 30)
            61L -> masks(8, 0xFF, 0xFF, 0xFF, 0)
            65L -> masks(8, 0, 0, 0, 0xFF)
            49L -> masks(16, 0xFF, 0xFF00, 0, 0)
            85L -> masks(16, 0xF800, 0x7E0, 0x1F, 0)
            86L -> masks(16, 0x7C00, 0x3E0, 0x1F, 0x8000)
            115L -> masks(16, 0xF00, 0xF0, 0xF, 0xF000)
            else -> throw FormatException(t("The DDS format {0} cannot be read.", format))
        }
    }
}
