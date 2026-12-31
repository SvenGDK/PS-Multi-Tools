package com.psmultitools.core.media

import com.psmultitools.core.cards.CardEntry
import com.psmultitools.core.cards.CardJobs
import com.psmultitools.core.cards.CardKind
import com.psmultitools.core.cards.CardPath
import com.psmultitools.core.cards.CardTransfer
import com.psmultitools.core.cards.ImageCard
import com.psmultitools.core.cards.NewCard
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.RandomTarget
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.fileAt
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.walk
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.time.ZoneOffset
import java.util.concurrent.CancellationException

class CardTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val changes = MemoryFolder("changes")

    private fun newCard(megabytes: Int = 1, withEcc: Boolean = true): ByteArray =
        ByteArrayOutputStream().also { NewCard(megabytes, withEcc, CardRuns.START).writeTo(it, Operation()) }.toByteArray()

    private fun open(data: ByteArray): ImageCard = ImageCard.open(MemoryFile("card.ps2", data), changes).also { card -> card.now = { CardRuns.START } }

    private fun file(name: String, size: Int, seed: Int = 1) = MemoryFile(name, CardRuns.content(size, seed))

    private fun ImageCard.add(folder: String, vararg files: StorageFile) = add(files.toList(), folder, Operation())

    private fun ImageCard.names(folder: String = ""): List<String> = list(folder).map { it.name }

    private fun ImageCard.read(path: String): ByteArray = extract(CardEntry(path, false, 0, null), MemoryFolder(), "file", Operation()).bytes()

    /** A card with files and folders. */
    private fun filledCard(withEcc: Boolean = true): ByteArray {
        val file = MemoryFile("card.ps2", newCard(withEcc = withEcc))
        val card = ImageCard.open(file, changes)
        card.now = { CardRuns.START }
        card.createFolder("BASLUS-20062", Operation())
        card.add("BASLUS-20062", file("icon.sys", 964), file("save.bin", 30_000))
        card.add("", file("list.icn", 100_000, 5), file("empty", 0))
        return file.data
    }

    @Test
    fun `repeats the changes of the desktop version`() {
        val runs = CardRuns()
        runs.run(textOf("cards.txt").lines().filter { it.isNotEmpty() })
        assertEquals("", runs.differences.joinToString("\n"))
        assertTrue(runs.steps > 600)
    }

    @Test
    fun `creates images for each program`() {
        val folder = MemoryFolder()
        for ((kind, size) in listOf(CardKind.Pcsx2 to 8_650_752L, CardKind.Ps3 to 8_650_752L, CardKind.OpenPs2Loader to 8_388_608L)) {
            val card = ImageCard.create(folder, "Memory card" + kind.extension, 8, changes, Operation())
            assertEquals(size, card.file.size)
            assertEquals(kind != CardKind.OpenPs2Loader, card.info().hasEcc)
            assertEquals(8_388_608L, card.info().size)
            // The console shows 8000 KB for an empty card, and the root folder uses one of them.
            assertEquals(8_000L * 1024, card.info().free)
            assertTrue(card.list("").isEmpty())
        }
        assertEquals("[8]", CardKind.Ps3.sizes.toString())
        assertEquals("Open PS2 Loader (.bin): 16 MB", CardKind.OpenPs2Loader.label + ": " + CardKind.sizeLabel(16))
    }

    @Test
    fun `reads what was written`() {
        val card = open(filledCard())
        assertEquals(listOf("BASLUS-20062", "list.icn", "empty"), card.names())
        assertEquals(listOf("icon.sys", "save.bin"), card.names("baslus-20062"))
        assertArrayEquals(CardRuns.content(30_000, 1), card.read("BASLUS-20062/SAVE.BIN"))
        assertArrayEquals(CardRuns.content(100_000, 5), card.read("list.icn"))
        assertEquals(0, card.read("empty").size)
        val entry = card.list("BASLUS-20062").last()
        assertEquals("BASLUS-20062/save.bin", entry.path)
        assertEquals(30_000L, entry.size)
        assertEquals(CardRuns.START, entry.modified)
        assertNull(card.list("").first().size)
    }

    @Test
    fun `uses the free space again`() {
        val card = open(filledCard())
        val free = card.info().free
        // Names are the same in upper and lower case, also inside of one call.
        repeat(20) { card.add("", file("big", 200_000, it), file("BIG", 150_000, it + 1)) }
        assertEquals(free - 147 * 1024, card.info().free)
        assertArrayEquals(CardRuns.content(150_000, 20), card.read("big"))
        card.delete(card.list("").single { it.name == "BIG" }, Operation())
        assertEquals(free, card.info().free)
        // The folder has two clusters for its list, and its files have one and thirty.
        card.delete(card.list("").single { it.isFolder }, Operation())
        assertEquals(free + 33 * 1024, card.info().free)
        card.format(Operation())
        assertTrue(card.list("").isEmpty())
        assertArrayEquals(newCard(), card.file.bytes())
    }

    @Test
    fun `keeps the card after errors`() {
        val file = MemoryFile("card.ps2", filledCard())
        val card = ImageCard.open(file, changes)
        val before = file.data.clone()
        assertEquals(
            "The memory card does not have enough space for second. Needed: 879 KB, free: 370 KB.",
            errorOf { card.add("", file("first", 480_000), file("second", 900_000)) }.replace(Regex("""free: \d+ KB"""), "free: 370 KB"),
        )
        assertEquals("huge is larger than the memory card.", errorOf { card.add("", file("huge", 1_100_000)) })
        assertEquals("BASLUS-20062 is already a folder on the memory card.", errorOf { card.add("", file("BASLUS-20062", 10)) })
        assertEquals("The folder missing is not on the memory card.", errorOf { card.add("missing", file("a", 10)) })
        assertEquals("The root folder cannot be deleted.", errorOf { card.delete(CardEntry("", true, null, null), Operation()) })
        assertEquals("list.icn is already on the memory card.", errorOf { card.createFolder("LIST.ICN", Operation()) }.replace("LIST.ICN", "list.icn"))
        val broken = object : StorageFile by file("broken", 50_000) {
            override fun open(): RandomSource = object : RandomSource by MemorySource(ByteArray(50_000)) {
                override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int = throw IOException("The drive is gone.")
            }
        }
        assertThrows(IOException::class.java) { card.add("", file("first", 1000), broken) }
        val operation = Operation()
        operation.cancel()
        assertThrows(CancellationException::class.java) { card.add(listOf(file("first", 1000)), "", operation) }
        assertThrows(CancellationException::class.java) { card.format(operation) }
        assertArrayEquals(before, file.data)
        assertTrue(changes.entries.isEmpty())
    }

    /** An image that can only take some more bytes. Then the app ends. */
    private class LimitedFile(data: ByteArray, var left: Int, override val location: String = "card") : StorageFile {
        val inner = MemoryFile("card.ps2", data)
        override val name = "card.ps2"
        override val size: Long get() = inner.size
        override val modified = 0L

        override fun open(): RandomSource = inner.open()

        override fun edit(): RandomTarget = object : RandomTarget by inner.edit() {
            override fun write(position: Long, buffer: ByteArray, offset: Int, count: Int) {
                val part = minOf(count, left)
                left -= part
                if (part > 0) inner.edit().write(position, buffer, offset, part)
                if (part < count) throw IOException("The app ends.")
            }
        }

        override fun replace(data: ByteArray) = inner.replace(data)
        override fun rename(name: String): StorageFile = this
        override fun delete() {}
    }

    @Test
    fun `completes a change after the app ended in the middle`() {
        val actions = listOf<Pair<String, (ImageCard) -> Unit>>(
            "add" to { card -> card.add("BASLUS-20062", file("new", 20_000, 7), file("save.bin", 40_000, 9)) },
            "delete" to { card -> card.delete(card.list("").first(), Operation()) },
            "folder" to { card -> card.createFolder("BASLUS-20062/new", Operation()) },
            "format" to { card -> card.format(Operation()) },
        )
        for (withEcc in listOf(true, false)) {
            val start = filledCard(withEcc)
            for ((name, action) in actions) {
                val complete = LimitedFile(start.clone(), Int.MAX_VALUE)
                action(ImageCard.open(complete, changes).also { card -> card.now = { CardRuns.START } })
                val written = Int.MAX_VALUE - complete.left
                val expected = CardRuns.state(complete.inner.data)
                assertFalse(expected == CardRuns.state(start))
                // Places in the middle of a page, at the start and at the end.
                for (left in setOf(0, 1, 100, 527, 528, 529, 700, 5000, 20_123, 60_000, written / 2, written - 1).filter { it < written }) {
                    val file = LimitedFile(start.clone(), left)
                    assertThrows(IOException::class.java) { action(ImageCard.open(file, changes).also { card -> card.now = { CardRuns.START } }) }
                    file.left = Int.MAX_VALUE
                    // Without a single other byte the card stays as it was.
                    val isSame = file.inner.data.contentEquals(start)
                    ImageCard.open(file, changes)
                    assertEquals("$name after $left bytes", if (isSame) CardRuns.state(start) else expected, CardRuns.state(file.inner.data))
                    assertTrue("$name after $left bytes", changes.entries.isEmpty())
                    if (name != "format" && !isSame) assertArrayEquals(complete.inner.data, file.inner.data)
                }
            }
        }
    }

    @Test
    fun `does not complete a change in another version of the image`() {
        val start = filledCard()
        val file = LimitedFile(start.clone(), 3000)
        assertThrows(IOException::class.java) { ImageCard.open(file, changes).add("", file("new", 20_000)) }
        assertEquals(1, changes.entries.size)
        val interrupted = file.inner.data.clone()
        file.left = Int.MAX_VALUE

        // Another image can have the same name, and a copy from before the change can be elsewhere.
        val other = open(start.clone()).also { it.add("", file("other", 20_000, 2)) }.file.bytes()
        file.replace(other.clone())
        assertEquals(listOf("BASLUS-20062", "list.icn", "empty", "other"), ImageCard.open(file, changes).names())
        assertArrayEquals(other, file.inner.data)
        val copy = open(start.clone())
        assertEquals(3, copy.names().size)
        assertArrayEquals(start, copy.file.bytes())
        assertEquals(1, changes.entries.size)

        // The right image is found at another place, too.
        val moved = open(interrupted)
        assertEquals(listOf("BASLUS-20062", "list.icn", "empty", "new"), moved.names())
        assertArrayEquals(CardRuns.content(20_000, 1), moved.read("new"))
        assertTrue(changes.entries.isEmpty())
    }

    @Test
    fun `removes saved changes that nobody needs`() {
        val start = filledCard()

        fun interrupt(left: Int, place: String = "card") = LimitedFile(start.clone(), left, place).also { file ->
            assertThrows(IOException::class.java) { ImageCard.open(file, changes).add("", file("new", 20_000)) }
            file.left = Int.MAX_VALUE
        }

        // The image was not changed yet.
        val untouched = interrupt(0)
        assertEquals(3, ImageCard.open(untouched, changes).names().size)
        assertTrue(changes.entries.isEmpty())

        // The saved change is damaged.
        for (size in listOf(0, 10, 24, 5000)) {
            val file = interrupt(3000)
            val saved = changes.entries.values.single() as MemoryFile
            saved.data = saved.data.copyOf(size)
            assertEquals(3, ImageCard.open(file, changes).names().size)
            assertTrue(changes.entries.isEmpty())
        }

        // Their images do not come back.
        repeat(14) { interrupt(3000, "card $it") }
        assertEquals(11, changes.entries.size)
        val card = ImageCard.create(MemoryFolder(), "new.ps2", 8, changes, Operation())
        assertTrue(card.names().isEmpty())
        assertEquals(10, changes.entries.size)

        // The app ended while a change was saved.
        val folder = MemoryFolder("own folder")
        folder.put(".change.card.part", ByteArray(100))
        ImageCard.open(MemoryFile("card.ps2", start), folder)
        assertTrue(folder.entries.isEmpty())
    }

    @Test
    fun `copies folders in both directions`() {
        val card = open(newCard())
        val source = MemoryFolder("BASLUS-20062")
        source.put("save.bin", CardRuns.content(5000, 3))
        (source.folder("data") as MemoryFolder).put("a.txt", "text".toByteArray())
        source.folder("empty")
        val single = file("list.icn", 2000)
        assertEquals((5 + 1 + 2) * 1024L + 3 * 512 + 3 * (1024 + 512), CardTransfer.spaceFor(listOf(source, single)))
        val added = CardJobs.add(card, listOf(source, single), "", Operation())
        assertEquals("3 files were added to the memory card.", added.message)
        assertEquals(listOf("data", "empty", "save.bin"), card.names("BASLUS-20062"))
        // A second time the folders exist and the files are replaced.
        source.put("save.bin", CardRuns.content(6000, 4))
        assertEquals("2 files were added to the memory card.", CardJobs.add(card, listOf(source), "", Operation()).message)
        assertEquals(listOf("BASLUS-20062", "list.icn"), card.names())

        val target = DiskFolder(temporary.newFolder())
        val entries = CardJobs.read(card, "").entries
        assertTrue(CardJobs.existing(entries, target).isEmpty())
        val extracted = CardJobs.extract(card, entries, target, Operation())
        assertEquals("3 files were extracted.", extracted.message)
        assertEquals(listOf("BASLUS-20062", "BASLUS-20062/data", "BASLUS-20062/data/a.txt", "BASLUS-20062/empty", "BASLUS-20062/save.bin", "list.icn"), target.walk().map { it.first }.toList())
        assertArrayEquals(CardRuns.content(6000, 4), target.fileAt("BASLUS-20062/save.bin")!!.bytes())
        assertEquals(CardRuns.START.toInstant(ZoneOffset.UTC).toEpochMilli(), target.fileAt("list.icn")!!.modified)
        assertEquals(listOf("BASLUS-20062", "list.icn"), CardJobs.existing(entries, target))
        val folder = CardJobs.extract(card, listOf(card.list("BASLUS-20062").first()), MemoryFolder(), Operation())
        assertEquals("1 file was extracted.", folder.message)
        assertEquals("data", folder.files.single().name)
    }

    /** A name on a card can begin and end with a space. It must not lead to another file. */
    @Test
    fun `keeps names with spaces apart`() {
        val card = open(newCard())
        card.createFolder("SAVE ", Operation())
        val names = listOf("a", "a ", " a")
        card.add("SAVE ", *names.map { MemoryFile(it, "[$it]".toByteArray()) }.toTypedArray())
        assertEquals(names, card.names("SAVE "))
        card.delete(card.list("SAVE ")[1], Operation())
        assertEquals(listOf("[a]", "[ a]"), card.list("SAVE ").map { String(card.read(it.path)) })
        assertEquals("A / b", CardPath.clean("/A / b"))
    }

    @Test
    fun `checks all names before the first change`() {
        val card = open(newCard())
        val source = MemoryFolder("save")
        source.put("good", ByteArray(10))
        (source.folder("inside") as MemoryFolder).put("schön.txt", ByteArray(10))
        assertEquals("\"schön.txt\" cannot be stored on a memory card. Only digits, simple symbols and letters without accents are allowed.", errorOf { CardJobs.add(card, listOf(source), "", Operation()) })
        assertTrue(card.list("").isEmpty())
        val info = card.info()
        assertEquals("a*b cannot be stored on a memory card. Only digits, simple symbols and letters without accents are allowed.", errorOf { CardJobs.check(listOf(file("a*b", 1)), info) })
        assertEquals("The files need 1.04 MB, but the memory card only has 994 KB free.", errorOf { CardJobs.check(listOf(file("a", 500_000), file("b", 590_000)), info) })
        assertEquals("Names on a memory card can have at most 31 characters.", CardPath.problem("a".repeat(32)))
        assertEquals("This name is reserved.", CardPath.problem(".."))
        assertEquals("Enter a name.", CardPath.problem(""))
        assertNull(CardPath.problem("a".repeat(31)))
        assertEquals("A/B", CardPath.clean("/A//B/"))
        assertEquals("A", CardPath.parent("A/B"))
        assertEquals("", CardPath.parent("A"))
    }

    @Test
    fun `describes a card for the page`() {
        val card = open(filledCard())
        CardJobs.createFolder(card, "/", "Aa", Operation()).let { assertEquals("The folder Aa was created.", it.message) }
        val page = CardJobs.read(card, "")
        assertEquals(listOf("Aa", "BASLUS-20062", "empty", "list.icn"), page.entries.map { it.name })
        assertEquals("Size: 1.00 MB|Free: 860 KB|Page: 512 bytes|Block: 16 pages|ECC: yes", page.facts.joinToString("|"))
        assertEquals("This name already exists.", page.problem("aA"))
        assertNull(page.problem("other"))
        assertEquals(listOf("empty"), page.find(listOf("EMPTY", "new")))
        assertEquals("BASLUS-20062", CardJobs.read(card, "/baslus-20062/").entries.first().path.substringBefore('/'))
        assertEquals("", CardJobs.read(card, "gone").path)

        assertEquals("empty is already in this folder. Files with the same name are replaced.", CardJobs.replaceQuestion(listOf("empty"), null))
        assertEquals("empty is already in Download. Files with the same name are replaced.", CardJobs.replaceQuestion(listOf("empty"), "Download"))
        assertEquals("2 of these names are already in this folder. Files with the same name are replaced.", CardJobs.replaceQuestion(listOf("a", "b"), null))
        assertEquals("2 of these names are already in Download. Files with the same name are replaced.", CardJobs.replaceQuestion(listOf("a", "b"), "Download"))
        assertEquals("The folder Aa and all files inside will be deleted from the memory card. This cannot be undone.", CardJobs.deleteQuestion(page.entries.take(1)))
        assertEquals("list.icn will be deleted from the memory card. This cannot be undone.", CardJobs.deleteQuestion(page.entries.takeLast(1)))
        assertEquals("4 entries will be deleted from the memory card. Folders are deleted with everything in them. This cannot be undone.", CardJobs.deleteQuestion(page.entries))
        assertEquals("Everything on the memory card (card.ps2) will be deleted, including all saved games. This cannot be undone.", CardJobs.formatQuestion(card))
        assertEquals("Aa was deleted.", CardJobs.delete(card, page.entries.take(1), Operation()).message)
        assertEquals("3 entries were deleted.", CardJobs.delete(card, page.entries.drop(1), Operation()).message)
        assertTrue(card.list("").isEmpty())
        assertEquals("The memory card was formatted.", CardJobs.format(card, Operation()).message)
        val folder = MemoryFolder()
        assertEquals("copy.bin was saved.", CardJobs.saveImage(card, folder, "copy.bin", Operation()).message)
        assertEquals(1L shl 20, folder.file("copy.bin").size)
        CardJobs.saveImage(card, folder, "copy.mcd", Operation())
        assertArrayEquals(card.file.bytes(), folder.file("copy.mcd").data)
    }

    @Test
    fun `refuses other files`() {
        fun message(data: ByteArray) = errorOf { open(data) }
        assertEquals("card.ps2 is an image of a PS1 memory card. Only PS2 cards can be opened.", message("MC".toByteArray().copyOf(128 * 1024)))
        assertEquals("card.ps2 is not an image of a PS2 memory card.", message("MC".toByteArray()))
        assertEquals("card.ps2 is not an image of a PS2 memory card.", message(ByteArray(0)))
        assertEquals("card.ps2 is not an image of a PS2 memory card, or the card is not formatted.", message(ByteArray(1 shl 20)))
        assertEquals("card.ps2: Memory cards with this page size are not supported.", message(newCard().also { it[40] = 1 }))
        assertEquals("card.ps2: The memory card image is damaged.", message(newCard().also { it.putI32le(52, 0) }))
        assertEquals("card.ps2: The memory card image is damaged.", message(newCard().also { it.putI32le(48, 0) }))
        assertEquals("card.ps2 is not an image of a PS2 memory card.", message(newCard().copyOf((1 shl 20) - 1)))
    }

    /** Position of an entry in an image without error correction data. */
    private fun placeOf(data: ByteArray, name: String): Int =
        (0 until data.size step 512).first { at -> data[at + 1] == 0x84.toByte() && String(data, at + 64, name.length + 1, Charsets.ISO_8859_1) == name + "\u0000" }

    /** Lets an entry lead to the clusters of another one, as on a damaged card. */
    private fun link(file: MemoryFile, entry: String, target: String) =
        System.arraycopy(file.data, placeOf(file.data, target), file.data, placeOf(file.data, entry), 20)

    /** On a damaged card two entries can lead to the same folder. Its files are there only once, so they are free after they were deleted. */
    @Test
    fun `frees the files of a folder with two entries`() {
        val file = MemoryFile("card.bin", newCard(withEcc = false))
        val card = ImageCard.open(file, changes)
        fun free() = card.info().free
        fun delete(path: String) = card.delete(CardEntry(path, true, null, null), Operation())
        card.createFolder("FIRST", Operation())
        val empty = free()
        card.createFolder("FIRST/SUB", Operation())
        card.add("FIRST", file("large", 300_000))
        card.add("FIRST/SUB", file("small", 5000, 2))
        card.createFolder("SECOND", Operation())
        link(file, "SECOND", "FIRST")
        assertArrayEquals(CardRuns.content(300_000, 1), card.read("SECOND/large"))
        var free = free()

        // It only fits when the old file makes room.
        card.add("SECOND", file("large", 800_000, 3))
        assertEquals(800_000L, card.list("FIRST").single { it.name == "large" }.size)
        delete("FIRST/large")
        assertEquals(listOf("SUB"), card.names("SECOND"))
        assertEquals(free + 293 * 1024, free())

        // The content stays as long as one of the entries leads to it.
        free = free()
        delete("FIRST")
        assertEquals(free to listOf("SECOND"), free() to card.names())
        card.add("", file("other", 300_000))
        assertArrayEquals(CardRuns.content(5000, 2), card.read("SECOND/SUB/small"))
        assertArrayEquals(CardRuns.content(300_000, 1), card.read("other"))
        delete("SECOND")
        delete("other")
        // The cluster of FIRST is free now. In its place counts the one that SECOND had before the damage, because nothing leads to it anymore.
        assertEquals(empty to emptyList<String>(), free() to card.names())
    }

    @Test
    fun `deletes a folder inside of itself without the folder around it`() {
        val file = MemoryFile("card.bin", newCard(withEcc = false))
        val card = ImageCard.open(file, changes)
        fun delete(path: String) = card.delete(CardEntry(path, true, null, null), Operation())
        card.createFolder("OUTER", Operation())
        val empty = card.info().free
        card.add("OUTER", file("file", 50_000))
        card.createFolder("OUTER/LOOP", Operation())
        card.createFolder("OUTER/TOP", Operation())
        card.add("", file("note", 3))
        link(file, "LOOP", "OUTER")
        link(file, "TOP", ".")
        assertEquals(listOf("OUTER", "note"), card.names("OUTER/TOP"))
        delete("OUTER/LOOP")
        delete("OUTER/file")
        assertEquals(3, card.read("OUTER/TOP/note").size)
        delete("OUTER")
        assertArrayEquals(CardRuns.content(3, 1), card.read("note"))
        delete("note")
        // The cluster of OUTER is free now, but nothing leads to those that LOOP and TOP had before the damage.
        assertEquals(empty + 1024 - 2 * 1024 to emptyList<String>(), card.info().free to card.names())
    }

    /** Free MC Boot stores one program under several names. */
    @Test
    fun `keeps data with several names`() {
        val file = MemoryFile("card.bin", newCard(withEcc = false))
        val card = ImageCard.open(file, changes)
        val empty = card.info().free
        card.add("", file("a.elf", 20_000), file("b.elf", 0))
        link(file, "b.elf", "a.elf")
        val free = card.info().free
        card.delete(card.list("")[0], Operation())
        assertEquals(free, card.info().free)
        assertArrayEquals(CardRuns.content(20_000, 1), card.read("b.elf"))
        card.delete(card.list("").single(), Operation())
        assertEquals(empty - 1024, card.info().free)
    }

    @Test
    fun `ends with folders that lead back to each other`() {
        val file = MemoryFile("card.bin", newCard(withEcc = false))
        val card = ImageCard.open(file, changes)
        card.createFolder("a", Operation())
        card.add("a", file("file", 3000))
        repeat(12) { card.createFolder("a/f$it", Operation()) }
        // Each of these folders shows the list that it is in.
        for (i in 0 until 12) for (part in listOf(4, 16)) System.arraycopy(file.data, placeOf(file.data, "a") + part, file.data, placeOf(file.data, "f$i") + part, 4)
        assertEquals(13, card.list("a/f3/f5").size)
        val copy = file.data.clone()
        assertEquals("The memory card image is damaged.", errorOf { CardTransfer.extract(card, card.list(""), MemoryFolder(), Operation()) })
        card.add("a", file("file", 2000))
        assertArrayEquals(CardRuns.content(2000, 1), card.read("a/file"))
        card.delete(card.list("").single(), Operation())
        assertTrue(card.list("").isEmpty())
        file.data = copy
        card.format(Operation())
        assertEquals(994L * 1024, card.info().free)
    }

    @Test
    fun `survives damaged images`() {
        val good = filledCard(withEcc = false)
        val tables = (0 until 384) + (8 * 1024 until 9 * 1024) + (9 * 1024 until 10 * 1024) + (placeOf(good, "icon.sys") until placeOf(good, "icon.sys") + 32) +
            (placeOf(good, "BASLUS-20062") until placeOf(good, "BASLUS-20062") + 32) + (13 * 1024 until 13 * 1024 + 32)
        val random = java.util.Random(4)
        var opened = 0
        repeat(400) { round ->
            val data = good.clone()
            repeat(1 + random.nextInt(4)) { data[tables[random.nextInt(tables.size)]] = if (random.nextInt(3) == 0) -1 else random.nextInt().toByte() }
            val file = MemoryFile("card.bin", data)
            val before = data.clone()

            fun attempt(action: (ImageCard) -> Unit) {
                val start = file.data.clone()
                try {
                    action(ImageCard.open(file, changes))
                } catch (_: com.psmultitools.core.io.UserException) {
                    assertArrayEquals("Round $round", start, file.data)
                } catch (error: Exception) {
                    throw AssertionError("Round $round ends with $error", error)
                }
            }

            attempt { CardTransfer.extract(it, CardJobs.read(it, "").entries, MemoryFolder(), Operation()) }
            assertArrayEquals(before, file.data)
            attempt { opened++; it.add("BASLUS-20062", file("save.bin", 60_000), file("other", 5000)) }
            attempt { it.createFolder("BASLUS-20062/new", Operation()) }
            attempt { card -> card.list("").forEach { card.delete(it, Operation()) } }
            attempt { it.format(Operation()) }
        }
        assertTrue("$opened", opened > 100)
        assertFalse(changes.entries.isNotEmpty())
    }
}
