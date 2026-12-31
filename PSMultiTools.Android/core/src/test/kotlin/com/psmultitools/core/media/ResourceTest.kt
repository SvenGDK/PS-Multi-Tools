package com.psmultitools.core.media

import com.psmultitools.core.Outcome
import com.psmultitools.core.OutcomeState
import com.psmultitools.core.formats.RcoDocument
import com.psmultitools.core.formats.RcoFile
import com.psmultitools.core.formats.RcoKind
import com.psmultitools.core.formats.RcoOptions
import com.psmultitools.core.formats.ResourceFile
import com.psmultitools.core.formats.ResourceFiles
import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.sound.PcmReader
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.CancellationException

/** system.rco has every kind of value and file. The lists and XML files next to it were written by the desktop version. */
class ResourceTest {
    private fun system(name: String = "system.rco") = MemoryFile(name, resource("system.rco"))

    private val everything = RcoOptions(texturesAsPng = true, textAsXml = true)

    @Test
    fun `lists and extracts files like the desktop version`() {
        val file = RcoFile.open(system())
        val rows = file.entries.map { listOf(it.path, it.kind, it.offset, it.storedSize, it.size, if (it.isPacked) "packed" else "plain", shortHash(file.read(it))).joinToString("|") }
        assertEquals(table("system-files.txt").map { it.joinToString("|") }, rows)
        assertEquals("texturetable", file.entries[0].folder)
        assertEquals("icon_ok.png", file.entries[0].name)
    }

    @Test
    fun `writes the same XML as the desktop version`() {
        val file = RcoFile.open(system())
        assertEquals(textOf("system-entries.xml"), file.toXml())
        val strings = RcoDocument.parse(file.read(file.entries.first { it.name == "en.cxml" }))
        assertEquals(textOf("strings.xml"), strings.toXml())
        assertEquals("Delete \"{0}\" & more?\nThis cannot be undone.", strings.root.children[0].children[1]["text"])
        assertEquals("", strings.root["missing"])
    }

    @Test
    fun `writes fractions with as few digits as the desktop version`() {
        val rows = table("fractions.txt")
        assertEquals(240, rows.size)
        for ((bits, text) in rows) assertEquals(bits, text, RcoDocument.fraction(java.lang.Float.intBitsToFloat(bits.toLong(16).toInt())))
    }

    @Test
    fun `extracts everything with pictures and texts in common formats`() {
        val output = MemoryFolder()
        val log = ArrayList<String>()
        val files = ResourceFiles.of(listOf(system("home.rco"), MemoryFile("bad.rco", ByteArray(100)), system("home.rco")))
        assertEquals(listOf("bad.rco", "home.rco", "home (2).rco"), files.map { it.path })
        assertFalse(ResourceFiles.isExtracted(files, output))
        val result = ResourceFiles.extract(files, output, everything, Operation(log::add))
        assertEquals("40 files were extracted. 1 resource file could not be read. See the log.", result.message)
        assertEquals(OutcomeState.Warning, result.state)
        assertTrue(ResourceFiles.isExtracted(files, output))
        assertEquals("bad.rco is not a PS Vita, PS4 or PS5 resource file.", log[0])
        assertEquals("texturetable/broken.dds: The DDS picture is incomplete.", log[1])
        assertEquals("home.rco: 20 files", log[2])

        val file = RcoFile.open(system())
        val folder = "Converted/home"
        for (entry in file.entries) assertArrayEquals(entry.path, file.read(entry), output.file("$folder/${entry.path}").data)
        assertEquals(textOf("system-entries.xml"), String(output.file("$folder/entries.xml").data))
        assertEquals(textOf("strings.xml"), String(output.file("$folder/stringtable/de.cxml.xml").data))
        assertTrue(output.file("$folder/texturetable/background.dds.png").size > 0)
        assertEquals(20 + 2 + 2 + 1, count(output.file("$folder/entries.xml").let { output.entries["Converted"] as MemoryFolder }.entries["home"] as MemoryFolder))

        val plain = MemoryFolder()
        assertEquals(Outcome("20 files were extracted.", files = listOf(plain.folder("Converted"))), ResourceFiles.extract(files.drop(1).take(1), plain, RcoOptions(), Operation()))
        assertEquals(20, count(plain))
        assertEquals(OutcomeState.Bad, ResourceFiles.extract(files.take(1), plain, RcoOptions(), Operation()).state)
    }

    private fun count(folder: MemoryFolder): Int = folder.entries.values.sumOf { if (it is MemoryFolder) count(it) else 1 }

    @Test
    fun `filters by kind and text`() {
        val file = RcoFile.open(system())
        assertEquals(20, file.filter(null, "").size)
        assertEquals(listOf("start.at9", "click.wav", "old.vag"), file.filter(RcoKind.Sound, " ").map { it.name })
        assertEquals(listOf("icon_ok.png", "Icon_OK (2).png"), file.filter(RcoKind.Picture, "ICON").map { it.name })
        assertEquals(listOf("Pictures", "Sounds", "Texts", "Other files"), RcoKind.entries.map { it.label })
    }

    @Test
    fun `shows pictures, sounds and texts`() {
        val file = RcoFile.open(system())
        fun preview(name: String) = ResourceFiles.preview(file, file.entries.first { it.name == name })
        assertEquals("31 x 34", preview("icon_ok.png").note)
        assertNotNull(preview("icon_ok.png").pictureFile)
        assertEquals("31 x 34", preview("background.dds").note)
        assertEquals(31, preview("background.dds").picture!!.width)
        assertEquals("No preview. The DDS picture is incomplete.", preview("broken.dds").note)
        assertTrue(preview("photo.jpg").note.startsWith("No preview. "))
        assertEquals(textOf("strings.xml"), preview("en.cxml").text)
        assertEquals(" <?xml?><svg/>", preview("a-b-c_.svg").text)
        assertEquals("  <xml/>", preview("file3.xml").text)
        assertEquals("Sounds in this format can be saved, but not played here.", preview("old.vag").note)
        assertEquals("There is no preview for this kind of file.", preview("file4.bin").note)
        assertNull(preview("file4.bin").picture)
        val sound = file.entries.first { it.name == "start.at9" }
        assertTrue(ResourceFiles.preview(file, sound).canPlay)
        PcmReader.open(MemorySource(file.read(sound)), sound.name).use { assertEquals(1, it.channels) }
    }

    @Test
    fun `finds resource files below a folder`() {
        val folder = MemoryFolder()
        folder.put("b.RCO", ByteArray(1))
        folder.put("a.txt", ByteArray(1))
        (folder.folder("Assets") as MemoryFolder).put("c.rco", ByteArray(1))
        val found = ResourceFiles.find(folder, Operation())
        assertEquals(listOf("Assets/c.rco", "b.RCO"), found.map { it.path })
        assertEquals("There are no resource files (*.rco) in this folder.", errorOf { ResourceFiles.find(MemoryFolder(), Operation()) })
    }

    @Test
    fun `downloads the resource files of the console`() {
        val folder = MemoryFolder()
        SmallFtpServer(mapOf("/system_ex/vsh_asset/a.rco" to resource("system.rco"), "/system_ex/vsh_asset/b.txt" to ByteArray(3), "/system_ex/vsh_asset/c.RCO" to ByteArray(10))).use { server ->
            val log = ArrayList<String>()
            val result = ResourceFiles.download(server.address, folder, Operation(log::add))
            assertEquals("2 resource files were downloaded.", result.message)
            assertEquals("c.RCO, 10 B", log[1])
        }
        assertEquals(setOf("a.rco", "c.RCO"), folder.entries.keys)
        assertEquals(20, RcoFile.open(folder.file("a.rco")).entries.size)
        SmallFtpServer(mapOf("/system_ex/vsh_asset/b.txt" to ByteArray(3))).use { server ->
            assertEquals("There are no resource files in /system_ex/vsh_asset on the console.", errorOf { ResourceFiles.download(server.address, folder, Operation()) })
        }
    }

    @Test
    fun `names other kinds of files`() {
        assertEquals(
            "old.rco is a PSP or PS3 resource file. Open it with the tool \"PS3 and PSP resource files\".",
            errorOf { RcoFile.open(MemoryFile("old.rco", "\u0000PRF".toByteArray(Charsets.ISO_8859_1) + ByteArray(200))) },
        )
        assertEquals("x.rco is not a PS Vita, PS4 or PS5 resource file.", errorOf { RcoFile.open(MemoryFile("x.rco", ByteArray(2))) })
        assertEquals("This is not a PS Vita, PS4 or PS5 resource file.", errorOf { RcoDocument.parse("RCOF".toByteArray()) })
    }

    private fun pack(data: ByteArray): ByteArray = java.io.ByteArrayOutputStream().also { packed -> java.util.zip.DeflaterOutputStream(packed).use { it.write(data) } }.toByteArray()

    /** A resource file whose entries have these values. */
    private fun resourceOf(vararg entries: List<Pair<String, Any>>): ByteArray =
        SampleRco.build(SampleRco.Node("resource", emptyList(), SampleRco.Node("filetable", emptyList(), *entries.map { SampleRco.Node("file", it) }.toTypedArray())))

    /** A packed file that cannot be unpacked completely is named. Its packed bytes are no good to anybody, but all other files are. */
    @Test
    fun `names damaged entries and extracts the others`() {
        val text = ("{ \"list\": [" + (0 until 400).joinToString { "${it * it}" } + "] }").toByteArray()
        for ((damage, hasSize) in listOf("middle", "checksum", "cut").flatMap { listOf(it to true, it to false) } + ("start" to true)) {
            var packed = pack(text)
            when (damage) {
                "middle" -> packed[packed.size / 2] = (packed[packed.size / 2].toInt() xor 0xFF).toByte()
                "checksum" -> packed[packed.size - 1]++
                "cut" -> packed = packed.copyOf(packed.size - 20)
                else -> packed.fill(0, 0, 2)
            }
            val size = if (hasSize) listOf("compress" to "on", "origsize" to text.size) else emptyList()
            val data = resourceOf(listOf("src" to text, "id" to "first"), size + listOf("src" to packed, "id" to "lost"), listOf("src" to pack(text), "id" to "last"))
            val file = RcoFile.open(MemoryFile("home.rco", data))
            // The kind of a file is in its first bytes.
            val name = if (damage == "start") "lost.bin" else "lost.json"
            assertEquals("$damage $hasSize", listOf("first.json", name, "last.json"), file.entries.map { it.name })
            assertEquals("$name is damaged or uses an unknown compression method.", errorOf { file.read(file.entries[1]) })
            assertEquals("No preview. $name is damaged or uses an unknown compression method.", ResourceFiles.preview(file, file.entries[1]).note)
            assertEquals("1 part could not be read: filetable/$name.", ResourceFiles.damageOf(file))
            val some = ResourceFiles.extract(file, file.entries.take(2), MemoryFolder(), RcoOptions(), Operation())
            assertEquals("1 file was extracted. 1 part could not be read: filetable/$name." to OutcomeState.Warning, some.message to some.state)

            val output = MemoryFolder()
            val log = ArrayList<String>()
            val result = ResourceFiles.extract(ResourceFiles.of(listOf(MemoryFile("home.rco", data), system())), output, RcoOptions(), Operation(log::add))
            assertEquals("22 files were extracted. 1 part could not be read: home/filetable/$name.", result.message)
            assertEquals(OutcomeState.Warning, result.state)
            assertEquals(listOf("filetable/$name is damaged or uses an unknown compression method.", "home.rco: 2 files", "system.rco: 20 files"), log)
            for (good in listOf("first", "last")) assertArrayEquals(text, output.file("Converted/home/filetable/$good.json").data)
            assertEquals(22, count(output))
        }
    }

    /** Some files only look like packed ones, and some packed ones are fine although a value next to them is wrong. */
    @Test
    fun `does not call files damaged that are fine`() {
        val text = "{ \"list\": [1, 2, 3] }".toByteArray()
        val other = byteArrayOf(0x08, 0x1D) + "nothing that is packed".toByteArray()
        val same = byteArrayOf(0x78, 0x9C.toByte()) + "nothing that is packed".toByteArray()
        val data = resourceOf(
            listOf("src" to other, "id" to "other"), listOf("origsize" to same.size, "src" to same, "id" to "same"), listOf("origsize" to 7, "src" to pack(text), "id" to "size"),
            listOf("src" to pack(text) + ByteArray(20), "id" to "filled"), listOf("origsize" to 0, "src" to pack(ByteArray(0)), "id" to "empty"),
        )
        val file = RcoFile.open(MemoryFile("a.rco", data))
        assertEquals(listOf("other.bin", "same.bin", "size.json", "filled.json", "empty.bin"), file.entries.map { it.name })
        for ((entry, expected) in file.entries.zip(listOf(other, same, text, text, ByteArray(0)))) assertArrayEquals(entry.name, expected, file.read(entry))
        val log = ArrayList<String>()
        assertEquals(5, file.extract(MemoryFolder(), file.entries, RcoOptions(), Operation(log::add)))
        assertEquals(emptyList<String>(), log)
    }

    /** The size in the table can be damaged, too. */
    @Test
    fun `does not show impossible sizes`() {
        for (size in listOf(-5, Int.MAX_VALUE)) {
            val entry = RcoFile.open(MemoryFile("a.rco", resourceOf(listOf("origsize" to size, "src" to ByteArray(100), "id" to "a")))).entries.single()
            assertEquals(true to 100L, entry.isDamaged to entry.size)
        }
    }

    @Test
    fun `answers damaged resource files with an error`() {
        checkDamaged(resource("system.rco"), 1500) { data ->
            val file = RcoFile.open(MemoryFile("a.rco", data))
            file.toXml()
            file.extract(MemoryFolder(), file.entries, everything, Operation())
        }
        // A list that leads back to its start.
        val data = resource("system.rco")
        data.putI32le(0x50 + 20, 0)
        assertTrue(isFormatError { RcoFile.open(MemoryFile("a.rco", data)) })
    }

    @Test
    fun `stops when the job is cancelled`() {
        val output = MemoryFolder()
        val operation = Operation()
        operation.cancel()
        assertThrows(CancellationException::class.java) { ResourceFiles.extract(listOf(ResourceFile(system(), "a.rco")), output, everything, operation) }
        assertThrows(CancellationException::class.java) { RcoFile.open(system()).let { it.extract(output, it.entries, everything, operation) } }
        assertEquals(0, count(output))
    }
}
