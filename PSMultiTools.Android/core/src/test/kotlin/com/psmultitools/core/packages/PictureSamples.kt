package com.psmultitools.core.packages

import com.psmultitools.core.io.putI32be
import com.psmultitools.core.io.putI32le
import java.awt.image.BufferedImage
import java.io.ByteArrayOutputStream
import javax.imageio.ImageIO

/** Pictures of all formats, made without files. */
internal object PictureSamples {
    // 61 x 67 pixels need 16 x 17 blocks, the last ones only in part.
    const val WIDTH = 61
    const val HEIGHT = 67
    private const val BLOCKS = 16 * 17
    private const val SIDE = 256
    private const val MANY = 64 * 64

    /** The same DDS files as the desktop program writes with the command "textures". */
    fun textures(): Map<String, ByteArray> = buildMap {
        put("dxt1", header(code = "DXT1") + TestData.noise(1, BLOCKS * 8))
        put("dxt3", header(code = "DXT3") + TestData.noise(2, BLOCKS * 16))
        put("dxt5", header(code = "DXT5") + TestData.noise(3, BLOCKS * 16))
        put("ati1", header(code = "ATI1") + TestData.noise(4, BLOCKS * 8))
        put("ati2", header(code = "ATI2") + TestData.noise(5, BLOCKS * 16))

        // The first bits of a block name its mode.
        val bc7 = TestData.noise(6, MANY * 16)
        for (i in 0 until MANY) (i % 9).let { mode -> bc7[i * 16] = if (mode == 8) 0 else ((bc7[i * 16].toInt() and ((2 shl mode) - 1).inv()) or (1 shl mode)).toByte() }
        put("bc7", header(SIDE, SIDE, format = 98) + bc7)
        val bc6 = TestData.noise(7, MANY * 16)
        for (i in 0 until MANY) bc6[i * 16] = ((bc6[i * 16].toInt() and 0xE0) or (i % 32)).toByte()
        put("bc6u", header(SIDE, SIDE, format = 95) + bc6)
        put("bc6s", header(SIDE, SIDE, format = 96) + bc6)

        listOf(28 to 4, 87 to 4, 88 to 4, 24 to 4, 61 to 1, 65 to 1, 49 to 2, 85 to 2, 86 to 2, 115 to 2).forEachIndexed { i, (format, bytes) ->
            put("plain$format", header(format = format) + TestData.noise(20 + i, WIDTH * HEIGHT * bytes))
        }
        put("masks24", header(flags = 0x40, bits = 24, masks = intArrayOf(0xFF0000, 0xFF00, 0xFF, 0)) + TestData.noise(40, WIDTH * HEIGHT * 3))
        put("masks32", header(flags = 0x41, bits = 32, masks = intArrayOf(0xFF0000, 0xFF00, 0xFF, 0xFF shl 24)) + TestData.noise(41, WIDTH * HEIGHT * 4))
        put("masks16", header(flags = 0x41, bits = 16, masks = intArrayOf(0x7C00, 0x3E0, 0x1F, 0x8000)) + TestData.noise(42, WIDTH * HEIGHT * 2))
        put("grey8", header(flags = 0x20000, bits = 8, masks = intArrayOf(0xFF, 0, 0, 0)) + TestData.noise(43, WIDTH * HEIGHT))
        put("greyalpha16", header(flags = 0x20001, bits = 16, masks = intArrayOf(0xFF, 0, 0, 0xFF00)) + TestData.noise(44, WIDTH * HEIGHT * 2))
        put("pitch", header(flags = 0x40, bits = 24, masks = intArrayOf(0xFF, 0xFF00, 0xFF0000, 0), pitch = 192) + TestData.noise(45, 192 * HEIGHT))
    }

    fun header(width: Int = WIDTH, height: Int = HEIGHT, code: String = "", format: Int = 0, flags: Int = 4, bits: Int = 0, masks: IntArray = IntArray(4), pitch: Int = 0): ByteArray {
        val data = ByteArray(if (format == 0) 128 else 148)
        "DDS ".toByteArray().copyInto(data)
        data.putI32le(4, 124)
        data.putI32le(8, 0x1007 or if (pitch > 0) 8 else 0)
        data.putI32le(0x0C, height)
        data.putI32le(0x10, width)
        data.putI32le(0x14, pitch)
        data.putI32le(0x4C, 32)
        data.putI32le(0x50, flags)
        (if (format == 0) code else "DX10").toByteArray().copyInto(data, 0x54)
        data.putI32le(0x58, bits)
        masks.forEachIndexed { i, mask -> data.putI32le(0x5C + i * 4, mask) }
        if (format != 0) {
            data.putI32le(0x80, format)
            data.putI32le(0x84, 3)
            data.putI32le(0x8C, 1)
        }
        return data
    }

    /** Pictures of the common formats with 40 x 30 pixels, only WebP and ICO are nothing but headers. */
    fun files(): Map<String, ByteArray> = buildMap {
        for (format in listOf("png", "jpg", "bmp", "gif")) put(format, encode(format))
        put("bmp from top to bottom", encode("bmp").also { it.putI32le(22, -30) })
        put("bmp with short header", ByteArray(40).also {
            "BM".toByteArray().copyInto(it)
            it.putI32le(14, 12)
            it.putI32le(18, 40 or (30 shl 16))
        })
        put("webp", webp("VP8 ", 26, 40 or (30 shl 16)))
        put("webp without loss", webp("VP8L", 21, 39 or (29 shl 14)))
        put("webp with extras", webp("VP8X", 24, 39).also { it[27] = 29 })
        put("ico", byteArrayOf(0, 0, 1, 0, 2, 0) + ByteArray(32).also {
            it[0] = 16
            it[1] = 16
            it[16] = 40
            it[17] = 30
        })
    }

    /** A photo with the direction [direction] in its Exif data. */
    fun photo(direction: Int, isLittle: Boolean): ByteArray {
        val jpg = encode("jpg")
        fun short(value: Int) = if (isLittle) byteArrayOf(value.toByte(), (value shr 8).toByte()) else byteArrayOf((value shr 8).toByte(), value.toByte())
        fun int(value: Int) = ByteArray(4).also { if (isLittle) it.putI32le(0, value) else it.putI32be(0, value) }
        val list = (if (isLittle) "II" else "MM").toByteArray() + short(42) + int(8) + short(2) +
            short(0x0100) + short(3) + int(1) + short(40) + short(0) +
            short(0x0112) + short(3) + int(1) + short(direction) + short(0) + int(0)
        val content = "Exif\u0000\u0000".toByteArray() + list
        // The length of a segment is always stored from the highest byte on.
        val length = content.size + 2
        return jpg.copyOf(2) + byteArrayOf(-1, 0xE1.toByte(), (length shr 8).toByte(), length.toByte()) + content + jpg.copyOfRange(2, jpg.size)
    }

    private fun webp(kind: String, at: Int, value: Int): ByteArray {
        val data = ByteArray(40)
        "RIFF".toByteArray().copyInto(data)
        "WEBP$kind".toByteArray().copyInto(data, 8)
        data.putI32le(at, value)
        return data
    }

    private fun encode(format: String): ByteArray {
        val image = BufferedImage(40, 30, BufferedImage.TYPE_INT_RGB)
        for (y in 0 until 30) for (x in 0 until 40) image.setRGB(x, y, x * 6 shl 16 or (y * 8 shl 8))
        return ByteArrayOutputStream().also { check(ImageIO.write(image, format, it)) }.toByteArray()
    }
}
