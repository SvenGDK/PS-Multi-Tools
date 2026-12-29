package com.psmultitools.core.builder

import com.psmultitools.core.extract.Ps5Image
import com.psmultitools.core.extract.TestPackages
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.media.MemoryFile
import com.psmultitools.core.media.MemoryFolder
import com.psmultitools.core.media.bytes
import com.psmultitools.core.media.errorOf
import com.psmultitools.core.packages.CheckState
import com.psmultitools.core.packages.Ps5Package
import com.psmultitools.core.packages.Ps5PackageCheck
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.random.Random

class Ps5ShortcutTest {
    /** The pictures of these samples have the right form already. */
    private val noConverter = PictureConverter { _, _, _ -> throw AssertionError("The picture fits.") }

    @Test
    fun `packages are the same as those of the desktop program`() {
        val expected = BuildData.groups("shortcuts-expected.txt")
        val differences = ArrayList<String>()
        for ((name, values) in BuildData.groups("shortcuts.txt")) {
            val lines = ArrayList<String>()
            val target = MemoryFolder()
            try {
                val result = read(values).build(target, "$name.pkg", Ps5PackageOptions(), noConverter, Operation(), BuildData::encrypt)
                lines += result.notes.map { "note $it" }
                lines += "file ${result.file.size} ${TestPackages.hash(result.file.bytes())}"
            } catch (error: UserException) {
                lines += "error ${error.message}"
                assertEquals(emptySet<String>(), target.entries.keys)
            }
            differences += BuildData.compare(name, expected[name], lines)
        }
        assertEquals("", differences.joinToString("\n"))
    }

    private fun read(values: List<String>) = Ps5Shortcut().apply {
        for (value in values) {
            val text = value.substringAfter(' ', "")
            val spec = text.split(' ')
            when (value.substringBefore(' ')) {
                "title" -> title = text
                "link" -> link = if (text.startsWith("homebrew ")) Ps5Shortcut.homebrewLink(text.substring(9).substringBefore('|'), text.substringAfter('|')) else text
                "media" -> isMedia = true
                "id" -> contentId = text
                "version" -> version = text
                "firmware" -> requiredFirmware = Ps5Shortcut.parseFirmware(text)!!
                "cache" -> usesHttpCache = true
                "turbo" -> isTwinTurbo = true
                "icon" -> icon = SamplePng.make(spec[0], spec[1].toInt())
                "background" -> background = SamplePng.make(spec[0], spec[1].toInt())
                "music" -> music = MemoryFile("music.at9", Samples.sound(spec[0].toInt(), spec[1].toInt()))
            }
        }
    }

    @Test
    fun `the console accepts the package`() {
        val shortcut = Ps5Shortcut().apply {
            title = "Web page"
            link = "https://example.org"
            contentId = Ps5Shortcut.newContentId(Random(1))
            icon = SamplePng.make("512:512:soft:2:8:0", 1)
        }
        val result = shortcut.build(MemoryFolder(), "Web page.pkg", noConverter, Operation())
        assertEquals(emptyList<String>(), result.notes)
        Ps5Package.open(result.file).use { pack ->
            val report = Ps5PackageCheck.run(pack, shortcut.contentId, withContent = true, Operation())
            assertEquals(report.summary, CheckState.Right, report.state)
            assertEquals("Web page", pack.title)
            assertEquals(shortcut.contentId, pack.contentId)
            assertEquals("https://example.org", pack.param!!.deeplinkUri)
            assertArrayEquals(shortcut.icon, pack.readIcon())
        }
        Ps5Image.open(result.file, Ps5PackageOptions.DEFAULT_PASSCODE, Operation()).use { image ->
            assertEquals(listOf("manifest.json", "sce_sys/about/right.sprx", "sce_sys/keystone"), image.files.map { it.path })
        }
    }

    @Test
    fun `pictures with another size or format are converted`() {
        val calls = ArrayList<String>()
        val converted = SamplePng.make("8:8:soft:2:8:0", 1)
        val converter = PictureConverter { _, width, height ->
            calls += "$width x $height"
            converted
        }
        fun convert(icon: ByteArray?, background: ByteArray?): List<String> {
            calls.clear()
            val files = Ps5Shortcut().apply { link = "https://example.org"; this.icon = icon; this.background = background }.createFiles(converter, Operation())
            if (icon != null) assertArrayEquals(if (calls.isEmpty()) icon else converted, files.find("sce_sys/icon0.png")!!.read())
            return calls.toList()
        }
        fun png(width: Int, height: Int) = SamplePng.make("$width:$height:soft:2:8:0", 2)
        // A small BMP file.
        fun bmp(width: Int, height: Int) = ByteArray(54 + width * height * 4).also {
            "BM".toByteArray().copyInto(it)
            it[10] = 54
            it[14] = 40
            it[18] = width.toByte()
            it[22] = height.toByte()
            it[26] = 1
            it[28] = 32
        }
        assertEquals(listOf("512 x 512"), convert(png(64, 64), null))
        assertEquals(listOf("512 x 512"), convert(png(512, 511), null))
        assertEquals(emptyList<String>(), convert(png(512, 512), png(64, 36)))
        assertEquals(listOf("3840 x 2160"), convert(null, png(64, 48)))
        assertEquals(listOf("64 x 36"), convert(null, bmp(64, 36)))
        assertEquals(listOf("3840 x 2160"), convert(null, bmp(64, 37)))
    }

    @Test
    fun `texts instead of pictures and music are refused`() {
        val text = "This is not a picture.".toByteArray()
        val shortcut = Ps5Shortcut().apply { link = "https://example.org"; icon = text }
        errorOf { shortcut.createFiles(noConverter, Operation()) }
        shortcut.icon = null
        shortcut.music = MemoryFile("music.at9", text)
        errorOf { shortcut.createFiles(noConverter, Operation()) }
    }

    @Test
    fun `every new content ID is another one`() {
        val ids = List(200) { Ps5Shortcut.newContentId() }
        assertEquals(ids.size, ids.toSet().size)
        for (id in ids) {
            assertNull(Ps5Shortcut.checkContentId(id))
            assertTrue(id, Regex("IV9999-NPXS1[0-9]{4}_00-[A-Z0-9]{16}").matches(id))
        }
        assertNotEquals(Ps5Shortcut.newContentId(Random(1)), Ps5Shortcut.newContentId(Random(2)))
        assertEquals(Ps5Shortcut.newContentId(Random(1)), Ps5Shortcut.newContentId(Random(1)))
    }

    @Test
    fun `firmware versions are read in all forms`() {
        assertEquals("0x0000000000000000", Ps5Shortcut.parseFirmware(" "))
        assertEquals("0x0900000000000000", Ps5Shortcut.parseFirmware("9.00"))
        assertEquals("0x1240000000000000", Ps5Shortcut.parseFirmware("12.40 "))
        assertEquals("0x09A0000000000000", Ps5Shortcut.parseFirmware("0x09a0"))
        for (wrong in listOf("9", "9.0", "9,00", "123.00", "0x", "0x12345678901234567", "new")) assertNull(wrong, Ps5Shortcut.parseFirmware(wrong))
    }

    @Test
    fun `links need a scheme and no blanks`() {
        for (right in listOf("https://example.org", "pssettings:play?function=debug_settings", "psdlmgmt:show?tab", "a+b-c.d:x")) assertNull(right, Ps5Shortcut.checkLink(right))
        for (wrong in listOf("", "example.org", "https://example.org/a b", "1a:b", "https:", " https://example.org")) assertTrue(wrong, Ps5Shortcut.checkLink(wrong) != null)
    }

    @Test
    fun `the address of websrv has the program, its arguments and its folder`() {
        assertEquals(
            "http://127.0.0.1:8080/hbldr?pipe=0&daemon=1&path=/data/homebrew/My%20App/a%2Bb.elf&args=/data/homebrew/My%20App/a%2Bb.elf+-f+%C3%A4%26&cwd=/data/homebrew/My%20App",
            Ps5Shortcut.homebrewLink("/data/homebrew/My App/a+b.elf", " -f  ä& "),
        )
        assertEquals("http://127.0.0.1:8080/hbldr?pipe=0&daemon=1&path=/a.elf&args=/a.elf&cwd=/", Ps5Shortcut.homebrewLink("/a.elf", ""))
    }
}
