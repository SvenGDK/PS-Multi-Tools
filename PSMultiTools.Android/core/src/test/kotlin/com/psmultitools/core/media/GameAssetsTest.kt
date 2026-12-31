package com.psmultitools.core.media

import com.psmultitools.core.OutcomeState
import com.psmultitools.core.imaging.DdsImage
import com.psmultitools.core.imaging.Picture
import com.psmultitools.core.imaging.shrinkInto
import com.psmultitools.core.imaging.smaller
import com.psmultitools.core.io.Operation
import com.psmultitools.core.net.ConsoleFtp
import com.psmultitools.core.ps5.AssetKind
import com.psmultitools.core.ps5.FontSample
import com.psmultitools.core.ps5.GameAssets
import com.psmultitools.core.ps5.SystemLibraries
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayOutputStream
import java.io.DataOutputStream
import java.util.Random

class GameAssetsTest {
    private fun game(): MemoryFolder = MemoryFolder("PPSA01234-app0").also { game ->
        game.put("eboot.bin", ByteArray(4))
        game.put("Z.png", ByteArray(4))
        val media = game.folder("media") as MemoryFolder
        for (name in listOf("intro.MP4", "b.at9", "A.ogg", "font.otf", "wood.dds", "photo.jpeg", "photo.txt")) media.put(name, ByteArray(10))
    }

    @Test
    fun `lists videos, sounds, pictures and fonts`() {
        val assets = GameAssets.find(game(), Operation())
        assertEquals(listOf("media/intro.MP4", "media/A.ogg", "media/b.at9", "media/photo.jpeg", "media/wood.dds", "Z.png", "media/font.otf"), assets.map { it.path })
        assertEquals("intro.MP4", assets[0].name)
        assertEquals("media", assets[0].folder)
        assertEquals("", assets[5].folder)
        assertEquals(listOf("All (7)", "Videos (1)", "Sounds (2)", "Pictures (3)", "Fonts (1)"), GameAssets.filters(assets).map { it.label })
        assertEquals(listOf("media/photo.jpeg"), GameAssets.filter(assets, AssetKind.Picture, "PHOTO").map { it.path })
        assertEquals(6, GameAssets.filter(assets, null, "media/").size)
        assertEquals("PPSA01234-app0 contains no videos, sounds, pictures or fonts that can be shown.", GameAssets.emptyText(game()))
    }

    @Test
    fun `reads size and pixels of pictures`() {
        val folder = MemoryFolder()
        folder.put("a.dds", resource("bc7.dds"))
        folder.put("b.png", DdsImage.decode(resource("bc7.dds")).toPng())
        val (dds, png) = GameAssets.find(folder, Operation())
        val picture = GameAssets.readPicture(dds)
        assertEquals("31 x 34 pixels", picture.sizeText)
        assertArrayEquals(DdsImage.decode(resource("bc7.dds")).argb, picture.texture!!.argb)
        assertEquals(11, GameAssets.readPicture(dds, 12).texture!!.height)
        assertEquals("31 x 34 pixels", GameAssets.readPicture(png).sizeText)
        assertNull(GameAssets.readPicture(png).texture)
    }

    @Test
    fun `makes pictures smaller without dark edges`() {
        val red = 0xFFFF0000.toInt()
        val picture = Picture(4, 2, intArrayOf(red, red, red, 0, red, red, 0, 0)).smaller(2)
        assertEquals(2, picture.width)
        assertEquals(1, picture.height)
        assertArrayEquals(intArrayOf(red, 0x40FF0000), picture.argb)
        assertEquals(1, Picture(100, 3, IntArray(300)).smaller(10).height)
    }

    @Test
    fun `makes large pictures smaller strip by strip`() {
        val random = Random(7)
        val picture = Picture(60, 44, IntArray(60 * 44) { random.nextInt() })
        val result = IntArray(20 * 14)
        for (row in 0 until 44 step 12) {
            val lines = minOf(12, 44 - row)
            Picture(60, lines, picture.argb.copyOfRange(row * 60, (row + lines) * 60)).shrinkInto(result, 20, row / 3, 3)
        }
        assertArrayEquals(picture.smaller(20).argb, result)

        // The short side of a flat texture has fewer pixels than one square. Its small picture was completely transparent.
        val green = 0xFF00FF00.toInt()
        val flat = IntArray(204)
        Picture(2048, 8, IntArray(2048 * 8) { green }).shrinkInto(flat, 204, 0, 10)
        assertArrayEquals(IntArray(204) { green }, flat)
    }

    /** A font file that only has names. */
    private fun font(vararg names: Triple<Int, Int, String>): ByteArray {
        val table = ByteArrayOutputStream()
        val texts = ByteArrayOutputStream()
        DataOutputStream(table).run {
            writeShort(0)
            writeShort(names.size)
            writeShort(6 + names.size * 12)
            for ((platform, language, name) in names) {
                val data = name.toByteArray(if (platform == 1) Charsets.ISO_8859_1 else Charsets.UTF_16BE)
                for (value in listOf(platform, 1, language, 1, data.size, texts.size())) writeShort(value)
                texts.write(data)
            }
            write(texts.toByteArray())
        }
        val file = ByteArrayOutputStream()
        DataOutputStream(file).run {
            writeInt(0x00010000)
            writeShort(1)
            write(ByteArray(6))
            writeBytes("name")
            for (value in listOf(0, 28, table.size())) writeInt(value)
            write(table.toByteArray())
        }
        return file.toByteArray()
    }

    @Test
    fun `reads the name of a font`() {
        val file = font(Triple(1, 0, "Mac"), Triple(3, 0x407, "Überschrift"), Triple(3, 0x409, "Headline"))
        assertEquals("Headline", FontSample.nameOf(MemoryFile("a.ttf", file)))
        assertEquals("Mac", FontSample.nameOf(MemoryFile("a.ttf", font(Triple(1, 0, "Mac")))))
        assertEquals("This file is not a readable font.", errorOf { FontSample.nameOf(MemoryFile("a.ttf", ByteArray(500))) })
        checkDamaged(file) { FontSample.nameOf(MemoryFile("a.ttf", it)) }
    }

    @Test
    fun `copies system libraries and continues later`() {
        val elf = byteArrayOf(0x7F, 0x45, 0x4C, 0x46, 1, 2, 3)
        val self = byteArrayOf(0x4F, 0x15, 0x3D, 0x1D, 0)
        val files = mapOf("/system/common/lib/libc.sprx" to elf, "/system/common/lib/readme.txt" to elf, "/system/priv/lib/a.sbin" to self, "/system/priv/lib/b.self" to elf)
        val target = MemoryFolder()
        val log = ArrayList<String>()
        SmallFtpServer(files, setOf("/system/priv/lib/b.self")).use { server ->
            val result = ConsoleFtp.connect(server.address, Operation()).use { SystemLibraries.download(it, target, Operation(log::add)) }
            assertEquals(2, result.files)
            assertEquals(12, result.bytes)
            val outcome = result.toOutcome()
            assertEquals(OutcomeState.Warning, outcome.state)
            assertEquals(
                "2 files were copied (12 B). 1 file could not be copied: b.self. The log shows the reason. 1 file is still encrypted. Use the FTP payload ftpsrv, which decrypts it.",
                outcome.message,
            )
        }
        assertEquals("libc.sprx: 7 B", log[0])
        assertEquals("a.sbin: 5 B (still encrypted)", log[1])
        // The decrypted file has another size than the list of the console.
        target.file("common/lib/libc.sprx").data = elf + elf
        SmallFtpServer(files).use { server ->
            val result = ConsoleFtp.connect(server.address, Operation()).use { SystemLibraries.download(it, target, Operation()) }
            assertEquals(listOf("/system/priv/lib/b.self"), server.sent)
            assertEquals("1 file was copied (7 B). 2 files were already complete.", result.toOutcome().message)
        }
        SmallFtpServer(mapOf("/system/common/lib/a.txt" to elf, "/system/priv/lib/a.txt" to elf)).use { server ->
            val error = errorOf { ConsoleFtp.connect(server.address, Operation()).use { SystemLibraries.download(it, target, Operation()) } }
            assertTrue(error, error.startsWith("No libraries were found."))
        }
    }
}
