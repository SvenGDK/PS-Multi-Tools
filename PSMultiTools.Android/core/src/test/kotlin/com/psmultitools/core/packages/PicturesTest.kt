package com.psmultitools.core.packages

import com.psmultitools.core.imaging.DdsImage
import com.psmultitools.core.imaging.Picture
import com.psmultitools.core.imaging.PictureSize
import com.psmultitools.core.imaging.Pictures
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.describe
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.sha256
import com.psmultitools.core.io.toHex
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertSame
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayInputStream
import javax.imageio.ImageIO

class PicturesTest {
    private fun hashOf(picture: Picture): String {
        val bytes = ByteArray(picture.argb.size * 4)
        picture.argb.forEachIndexed { i, pixel ->
            bytes[i * 4] = (pixel shr 16).toByte()
            bytes[i * 4 + 1] = (pixel shr 8).toByte()
            bytes[i * 4 + 2] = pixel.toByte()
            bytes[i * 4 + 3] = (pixel ushr 24).toByte()
        }
        return sha256(bytes).toHex().take(32).uppercase()
    }

    private fun problem(block: () -> Unit): String = describe(assertThrows(UserException::class.java) { block() })

    @Test
    fun `reads the same pixels from textures as the desktop version`() {
        val pictures = PictureSamples.textures()
        assertEquals(hashes.keys, pictures.keys)
        assertEquals(hashes, pictures.mapValues { hashOf(DdsImage.decode(it.value)) })
    }

    @Test
    fun `reads all names of the same formats`() {
        fun picture(code: String, format: Int, blocks: Int) = hashOf(DdsImage.decode(PictureSamples.header(code = code, format = format) + TestData.noise(3, blocks * 272)))
        for ((codes, formats, blocks) in listOf(
            Triple(listOf("DXT1"), listOf(70, 71, 72), 8), Triple(listOf("DXT2", "DXT3"), listOf(73, 74, 75), 16), Triple(listOf("DXT4", "DXT5"), listOf(76, 77, 78), 16),
            Triple(listOf("ATI1", "BC4U"), listOf(79, 80), 8), Triple(listOf("ATI2", "BC5U"), listOf(82, 83), 16),
        )) assertEquals(1, (codes.map { picture(it, 0, blocks) } + formats.map { picture("", it, blocks) }).distinct().size)
    }

    @Test
    fun `tells the size of pictures`() {
        for ((name, data) in PictureSamples.files()) assertEquals(name, PictureSize(40, 30), Pictures.sizeOf(data))
        for ((name, data) in PictureSamples.textures()) assertEquals(name, if (name.startsWith("bc")) PictureSize(256, 256) else PictureSize(61, 67), Pictures.sizeOf(data))
        // The number 0 of an icon stands for 256 pixels.
        assertEquals(PictureSize(256, 256), Pictures.sizeOf(byteArrayOf(0, 0, 1, 0, 1, 0) + ByteArray(16)))
        assertTrue(Pictures.isPng(PictureSamples.files().getValue("png")))
        assertFalse(Pictures.isPng(PictureSamples.files().getValue("jpg")))
        assertFalse(Pictures.isPng(ByteArray(0)))
    }

    @Test
    fun `turns the size of photos`() {
        for (isLittle in listOf(true, false)) for (direction in 1..8) {
            assertEquals("$direction", if (direction < 5) PictureSize(40, 30) else PictureSize(30, 40), Pictures.sizeOf(PictureSamples.photo(direction, isLittle)))
        }
    }

    @Test
    fun `writes pictures as PNG`() {
        val noise = TestData.noise(9, 61 * 67 * 4)
        val colors = IntArray(61 * 67) { i -> (0 until 4).fold(0) { value, k -> (value shl 8) or (noise[i * 4 + k].toInt() and 0xFF) } }
        val smooth = IntArray(61 * 67) { i -> (0xFF shl 24) or (i % 61 * 4 shl 16) or (i / 61 * 3 shl 8) or (i % 7) }
        for ((pixels, isOpaque) in listOf(colors to false, smooth to true, IntArray(61 * 67) { -1 } to true)) {
            val picture = Picture(61, 67, pixels)
            assertEquals(isOpaque, picture.isOpaque)
            val png = picture.toPng()
            assertEquals(PictureSize(61, 67), Pictures.sizeOf(png))
            val image = ImageIO.read(ByteArrayInputStream(png))
            assertEquals(!isOpaque, image.colorModel.hasAlpha())
            assertArrayEquals(pixels, image.getRGB(0, 0, 61, 67, null, 0, 61))
        }
        // The rows are stored in the way that needs the least space.
        assertTrue(Picture(61, 67, smooth).toPng().size < 2000)
        assertThrows(IllegalArgumentException::class.java) { Picture(2, 2, IntArray(3)) }
    }

    @Test
    fun `makes textures ready for the screen`() {
        val texture = PictureSamples.textures().getValue("bc7")
        val shown = Pictures.toDisplayable(texture)
        val image = ImageIO.read(ByteArrayInputStream(shown))
        assertArrayEquals(DdsImage.decode(texture).argb, image.getRGB(0, 0, 256, 256, null, 0, 256))
        val jpg = PictureSamples.files().getValue("jpg")
        assertSame(jpg, Pictures.toDisplayable(jpg))
    }

    @Test
    fun `says what is wrong with a picture`() {
        val texture = PictureSamples.textures().getValue("dxt5")
        assertEquals("The DDS picture is incomplete.", problem { DdsImage.decode(texture.copyOf(texture.size - 1)) })
        assertEquals("The DDS picture is incomplete.", problem { DdsImage.decode(PictureSamples.textures().getValue("masks24").copyOf(12000)) })
        assertEquals("This is not a DDS picture.", problem { DdsImage.decode(ByteArray(200)) })
        assertEquals("The DDS format DXT9 cannot be read.", problem { DdsImage.decode(PictureSamples.header(code = "DXT9")) })
        assertEquals("The DDS format 999 cannot be read.", problem { DdsImage.decode(PictureSamples.header(format = 999)) })
        assertEquals("DDS pictures with 12 bits per pixel cannot be read.", problem { DdsImage.decode(PictureSamples.header(flags = 0x40, bits = 12)) })
        assertEquals("The picture has a size that cannot be read (0 x 67).", problem { Pictures.sizeOf(PictureSamples.header(width = 0, code = "DXT1")) })
        assertEquals("The picture has a size that cannot be read (65535 x 65535).", problem { Pictures.sizeOf(PictureSamples.header(65535, 65535, "DXT1")) })
        val unknown = "The picture is damaged or has an unknown format. PNG, JPG, JPEG XR, BMP, WebP, GIF, ICO and DDS work."
        assertEquals(unknown, problem { Pictures.sizeOf(ByteArray(100)) })
        assertEquals(unknown, problem { Pictures.sizeOf(ByteArray(0)) })
        for ((name, data) in PictureSamples.files()) assertEquals(name, unknown, problem { Pictures.sizeOf(data.copyOf(8)) })
    }

    @Test
    fun `decodes large textures quickly`() {
        val content = TestData.noise(6, 1 shl 16)
        for ((name, format, block) in listOf(Triple("BC1", 71, 8), Triple("BC7", 98, 16))) {
            val data = PictureSamples.header(3840, 2160, format = format).copyOf(148 + 960 * 540 * block)
            for (at in 148 until data.size step content.size) content.copyInto(data, at, 0, minOf(content.size, data.size - at))
            data.putI32le(0x14, 0)
            val start = System.nanoTime()
            assertEquals(3840 * 2160, DdsImage.decode(data).argb.size)
            val milliseconds = (System.nanoTime() - start) / 1_000_000
            println("$name with 3840 x 2160 pixels: $milliseconds ms")
            assertTrue("$name needs $milliseconds ms", milliseconds < 4000)
        }
    }

    private companion object {
        /** The start of the SHA-256 of the pixels (red, green, blue, alpha), from the desktop program. */
        val hashes = linkedMapOf(
            "dxt1" to "2BE9413060D350229DD328F274299C28", "dxt3" to "729AC916D0D9521B575A45871DB92120", "dxt5" to "369C51D74B7ADAE976604E93334AF0D7",
            "ati1" to "8783BE1DB1D21892FD99B4029CFCC7EE", "ati2" to "885B2E0E40A744393A37FDC7E97CC54A", "bc7" to "2A3619C34B8576F18C7BFE1065DF0B78",
            "bc6u" to "08E7C5F0C4E1BCA3C15EB777C89B7912", "bc6s" to "6D635209F965766E2F24855FA501E63B", "plain28" to "C95BD73FE6D184B13D284FC1FCBEDE5F",
            "plain87" to "0D28D7275994F0FF4B5D87909FF8ADD9", "plain88" to "98CD142FB5EA68312BBC0656B1AB836D", "plain24" to "2F26E7E9436C154DAA0547F17D390C74",
            "plain61" to "F2742DB0004C540E1728489C00FE9828", "plain65" to "F87C6F521102D8854FA7687EA5E4E3C9", "plain49" to "F3FDAC77995EC8E6576CF6DDE8D29D6E",
            "plain85" to "2DC8BCF9501C27E3DA9C02B678029578", "plain86" to "03C18C3809AE4E5C9966B4BA78BC2486", "plain115" to "D98550A3F82F956F5A06A7792FD3037C",
            "masks24" to "0B01EC03BC788A35AD4A1BAE32447556", "masks32" to "F5EB33EAEF2EA09DE1B486A2F5DBF8F0", "masks16" to "EE997A8E40AFDC3060E7E9D74EA78A12",
            "grey8" to "F898BD2C922D35A8E85CB142529191D1", "greyalpha16" to "A3511A2A50137DBB3705F54C57D476C7", "pitch" to "7DA55DADB09D8A3261E6EA05B0195595",
        )
    }
}
