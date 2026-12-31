package com.psmultitools.core.ps5

import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.readAll
import com.psmultitools.core.io.write
import com.psmultitools.core.packages.SplitSamples
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.io.IOException
import java.util.concurrent.CancellationException

class GameUpdatesTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val operation = Operation()
    private val values = Ps5Samples.values
    private val updates = GameUpdates()
    private val folder get() = DiskFolder(temporary.root)

    private fun errorOf(block: () -> Unit): String = assertThrows(UserException::class.java) { block() }.message.orEmpty()

    private fun put(path: String, text: String = path) {
        val file = File(temporary.root, path)
        file.parentFile!!.mkdirs().let { file.writeText(text) }
    }

    private fun StorageFile.text() = open().use { it.readAll() }.toString(Charsets.UTF_8)

    private fun Boolean.shown() = if (this) "True" else "False"

    @Test
    fun `reads pages and names like the desktop program`() {
        values.compare("site") { html -> UpdateSite.parse(html, "PPSA99999")?.let { listOf(it.titleId, it.name, it.contentId, it.publisher, it.region, it.coverUrl ?: "null").joinToString("|") } ?: "null" }
        assertEquals(values["updates.out"], values.lines("updates.in").joinToString("\n") { name ->
            UpdatePackage.parse(name)?.let { "${it.titleId}|${it.set}|${it.part}|${it.isSource.shown()}|${it.isMerged.shown()}|${it.mergedName}" } ?: "null"
        })
        assertEquals(values["addresses.out"], values.lines("addresses.in").joinToString("\n") { UpdateSite.packageName(it) ?: "null" })
        assertEquals("https://prosperopatches.com/PPSA01325", UpdateSite.pageOf("PPSA01325"))
    }

    @Test
    fun `survives cut off and deep pages`() {
        val page = values["site.0.in"]
        for (length in 0..page.length) assertNotNull(length.toString(), UpdateSite.parse(page.take(length), "PPSA99999") ?: Unit)
        val deep = "<div>".repeat(150) + "<h1 class=\"bd-title\">Deep</h1>"
        assertEquals("Deep", UpdateSite.parse(deep, "PPSA99999")!!.name)
        assertNull(UpdateSite.parse("<div>".repeat(100_000), "PPSA99999"))
        assertNull(UpdateSite.parse("<".repeat(100_000), "PPSA99999"))
        assertNull(UpdateSite.parse("<a b='".repeat(20_000), "PPSA99999"))
    }

    @Test
    fun `keeps a list of packages`() {
        assertEquals("Enter a title ID with four letters and five digits, for example PPSA01650.", errorOf { updates.search("PPSA", operation).name.let {} })
        assertEquals("https://prosperopatches.com/PPSA01325", updates.browserPage(" ppsa01325 "))
        assertEquals("https://prosperopatches.com/", updates.browserPage("x"))
        assertEquals("Downloads", updates.state.value.downloadsLabel)
        assertNull(updates.addAddress("https://a.example/file.zip"))
        assertEquals("The text contains no address of a .pkg file.", errorOf { updates.addText("nothing here https://a.example/").size.let {} })
        val added = updates.addText("See \"https://a.example/${SET}_1.pkg?key=1\" and\nHTTPS://b.example/${SET}_0.pkg, https://b.example/${SET}_sc.pkg\thttps://a.example/${SET}_1.pkg")
        assertEquals(4, added.size)
        val state = updates.state.value
        assertEquals(listOf("${SET}_0.pkg", "${SET}_1.pkg", "${SET}_sc.pkg"), state.items.map { it.fileName })
        assertEquals("${SET}_1.pkg is already in the list.", state.message)
        assertEquals("Downloads (3 new)", state.downloadsLabel)
        assertEquals("PPSA01325", state.items[0].titleId)
        assertEquals(listOf(false, false, true), state.items.map { it.mayHaveCertificateProblem })
        assertEquals("Not merged", state.items[0].mergeText)
        assertTrue(updates.certificateQuestion(state.items[2], "b.example").startsWith("${SET}_sc.pkg comes from b.example. "))

        updates.setSize(state.items[1].id, 5000)
        updates.setSize(state.items[1].id, 7000)
        assertEquals("4.88 KB", updates.state.value.items[1].sizeText)
        updates.sort(UpdateColumn.Size)
        assertEquals(listOf("${SET}_0.pkg", "${SET}_sc.pkg", "${SET}_1.pkg"), updates.state.value.items.map { it.fileName })
        updates.sort(UpdateColumn.Size)
        assertTrue(updates.state.value.isDescending)
        assertEquals("${SET}_1.pkg", updates.state.value.items[0].fileName)
        updates.sort(UpdateColumn.File)
        assertEquals("${SET}_0.pkg", updates.state.value.items[0].fileName)
    }

    @Test
    fun `follows downloads`() {
        val items = updates.addText("https://b.example/${SET}_0.pkg https://b.example/${SET}_sc.pkg")
        assertEquals(items.map { it.id }.toSet(), updates.toLoad(emptyList()).map { it.id }.toSet())
        val file = updates.load(items[0].id, folder) { address, name ->
            assertEquals("https://b.example/${SET}_0.pkg", address)
            assertEquals(UpdateState.Loading, updates.state.value.items.first { it.id == items[0].id }.state)
            folder.write(name, ByteArray(2000))
        }
        assertEquals(2000L, file.size)
        fun state(index: Int) = updates.state.value.items.first { it.id == items[index].id }
        assertEquals("Downloaded", state(0).state.text)
        assertEquals("The selected packages are already downloaded.", errorOf { updates.toLoad(listOf(items[0].id)).size.let {} })
        assertThrows(IOException::class.java) {
            updates.load(items[1].id, folder) { _, _ ->
                assertEquals("Wait until all parts of this update are downloaded.", errorOf { updates.pieces(items[0].id).size.let {} })
                assertEquals(listOf("${SET}_sc.pkg is being downloaded. Cancel it on the Activity page first."), updates.delete(listOf(items[1].id)))
                throw IOException("lost")
            }
        }
        assertEquals(UpdateState.Failed, state(1).state)
        assertThrows(CancellationException::class.java) { updates.load(items[1].id, folder) { _, _ -> throw CancellationException() } }
        assertEquals(UpdateState.Waiting, state(1).state)

        assertEquals("This deletes ${file.location} from this device.", updates.deleteQuestion(listOf(items[0].id)))
        assertNull(updates.deleteQuestion(listOf(items[1].id)))
        assertEquals(emptyList<String>(), updates.delete(items.map { it.id }))
        assertTrue(updates.state.value.items.isEmpty())
        assertEquals(emptyList<String>(), temporary.root.list()!!.toList())
    }

    /** An address of the user can lead to a package without the name of an update. */
    @Test
    fun `keeps the file of another package`() {
        val added = updates.addAddress("https://b.example/homebrew.pkg")!!
        updates.load(added.id, folder) { _, name -> folder.write(name, ByteArray(100)) }
        assertEquals("homebrew.pkg", updates.state.value.items.single().file?.name)
        updates.scan(folder, operation)
        assertEquals(listOf("homebrew.pkg" to "Downloaded"), updates.state.value.items.map { it.fileName to it.state.text })
        assertEquals("Choose a downloaded part of the update, for example the last one with _sc.pkg.", errorOf { updates.pieces(added.id).size.let {} })
        assertNotNull(updates.deleteQuestion(listOf(added.id)))
        assertEquals(emptyList<String>(), updates.delete(listOf(added.id)))
        assertEquals(emptyList<String>(), temporary.root.list()!!.toList())
    }

    @Test
    fun `finds the packages of the download folder`() {
        for (name in listOf("${SET}_0.pkg", "sub/${SET}_1.pkg", "$OTHER-merged.pkg", "${OTHER}_0.pkg", "game.pkg")) put(name)
        val waiting = updates.addText("https://b.example/${SET}_0.pkg https://b.example/${SET}_sc.pkg")
        updates.scan(folder, operation)
        updates.scan(folder, operation)
        fun names() = updates.state.value.items.map { it.fileName }
        assertEquals(setOf("${SET}_0.pkg", "${SET}_1.pkg", "${SET}_sc.pkg", "$OTHER-merged.pkg", "${OTHER}_0.pkg"), names().toSet())
        assertEquals(5, names().size)
        assertEquals(UpdateState.Loaded, updates.state.value.items.first { it.id == waiting[0].id }.state)
        assertEquals(listOf("Merged", "Merged"), updates.state.value.items.filter { it.fileName.startsWith(OTHER) }.map { it.mergeText })
        val other = updates.state.value.items.first { it.fileName == "${OTHER}_0.pkg" }
        assertEquals("$OTHER-merged.pkg already exists.", updates.mergeQuestion(other.id))
        assertNull(updates.mergeQuestion(waiting[0].id))
        val merged = updates.state.value.items.first { it.fileName == "$OTHER-merged.pkg" }
        assertEquals("$OTHER-merged.pkg is already merged.", errorOf { updates.pieces(merged.id).size.let {} })
        assertEquals("Choose a downloaded part of the update, for example the last one with _sc.pkg.", errorOf { updates.pieces(waiting[1].id).size.let {} })
        // Deleted with another app.
        assertTrue(File(temporary.root, "${OTHER}_0.pkg").delete())
        updates.scan(folder, operation)
        assertFalse("${OTHER}_0.pkg" in names())
        val cancelled = Operation().also { it.cancel() }
        assertThrows(CancellationException::class.java) { updates.scan(folder, cancelled) }
    }

    private fun piecesOf(name: String) = UpdatePackage.find(folder, operation).first { it.update.fileName == name }.pieces()

    @Test
    fun `collects the pieces of an update`() {
        put("${SET}_0.pkg", "zero")
        put("${SET}_1.pkg", "one")
        assertEquals("${SET}_sc.pkg is missing. On the site it is the button SC.", errorOf { piecesOf("${SET}_0.pkg").size.let {} })
        put("${SET}_SC.pkg", "last")
        val pieces = piecesOf("${SET}_1.pkg")
        assertEquals(listOf("${SET}_0.pkg", "${SET}_1.pkg", "${SET}_2.pkg"), pieces.map { it.name })
        assertEquals(listOf("zero", "one", "last"), pieces.map { it.text() })
        assertEquals(3, temporary.root.list()!!.size)
        put("${SET}_3.pkg", "three")
        assertEquals("${SET}_2.pkg is missing. Download all pieces of the update first.", errorOf { piecesOf("${SET}_0.pkg").size.let {} })
        put("${OTHER}_sc.pkg")
        assertEquals("${OTHER}_0.pkg is missing. Download all pieces of the update first.", errorOf { piecesOf("${OTHER}_sc.pkg").size.let {} })
        put("$OTHER.pkg")
        assertEquals("$OTHER.pkg is not part of a split update.", errorOf { piecesOf("$OTHER.pkg").size.let {} })
    }

    @Test
    fun `finds pieces in the folder of the desktop program`() {
        put("$SET/${SET}_0.pkg", "zero")
        put("$SET/${SET}_1.pkg", "last")
        assertEquals(listOf("zero", "last"), piecesOf("${SET}_0.pkg").map { it.text() })
        // The last part was downloaded a second time.
        put("${SET}_sc.pkg", "LAST")
        assertEquals(listOf("zero", "last"), piecesOf("${SET}_sc.pkg").map { it.text() })
        put("${SET}_sc.pkg", "another")
        assertEquals(listOf("zero", "last", "another"), piecesOf("${SET}_sc.pkg").map { it.text() })
        put("${SET}_0.pkg", "zero")
        assertEquals(3, piecesOf("${SET}_sc.pkg").size)
        put("${SET}_0.pkg", "zero with another size")
        val error = errorOf { piecesOf("${SET}_sc.pkg").size.let {} }
        assertTrue(error, error.startsWith("${SET}_0.pkg exists twice with different sizes: in ") && error.endsWith(" Delete the wrong one."))
    }

    @Test
    fun `joins the pieces to one package`() {
        val parts = SplitSamples.packages()
        for ((from, to) in listOf("x_0.pkg" to "${SET}_0.pkg", "x_1.pkg" to "${SET}_1.pkg", "x_sc.pkg" to "${SET}_sc.pkg")) File(temporary.root, to).writeBytes(parts.getValue(from))
        updates.scan(folder, operation)
        val id = updates.state.value.items.last().id
        val outcome = updates.merge(id, folder, operation)
        assertEquals("3 parts were merged into $SET-merged.pkg.", outcome.message)
        assertArrayEquals(parts.getValue("x_0.pkg") + parts.getValue("x_1.pkg") + parts.getValue("x_sc.pkg"), File(temporary.root, "$SET-merged.pkg").readBytes())
        assertTrue(updates.state.value.items.all { it.isMerged })
        assertEquals("$SET-merged.pkg already exists.", updates.mergeQuestion(id))
        assertEquals("PPSA54321", updates.titleIdOf(outcome.files.single()))
        File(temporary.root, "${SET}_sc.pkg").writeBytes(ByteArray(100))
        val error = errorOf { updates.merge(id, folder, operation).message.let {} }
        assertTrue(error, error.startsWith("$SET cannot be merged. The last part"))
    }

    /** Some updates have only two files, and the first one has no number in its name. */
    @Test
    fun `joins an update with two files`() {
        val parts = SplitSamples.packages()
        val first = parts.getValue("x_0.pkg") + parts.getValue("x_1.pkg")
        val last = parts.getValue("x_sc.pkg")
        File(temporary.root, "$SET.pkg").writeBytes(first)
        updates.scan(folder, operation)
        val item = updates.state.value.items.single()
        assertEquals("Not merged", item.mergeText)
        assertEquals("${SET}_sc.pkg is missing. On the site it is the button SC.", errorOf { updates.pieces(item.id).size.let {} })
        // The last piece comes from the site.
        val waiting = updates.addText("https://b.example/${SET}_sc.pkg").single()
        updates.load(waiting.id, folder) { _, name -> folder.write(name, last) }
        updates.scan(folder, operation)
        for (chosen in updates.state.value.items) {
            assertEquals(listOf("${SET}_0.pkg" to first.size.toLong(), "${SET}_1.pkg" to last.size.toLong()), updates.pieces(chosen.id).map { it.name to it.size })
            assertEquals("2 parts were merged into $SET-merged.pkg.", updates.merge(chosen.id, folder, operation).message)
            assertArrayEquals(first + last, File(temporary.root, "$SET-merged.pkg").readBytes())
        }
        assertEquals(setOf("$SET.pkg", "${SET}_sc.pkg", "$SET-merged.pkg"), temporary.root.list()!!.toSet())
        updates.scan(folder, operation)
        assertTrue(updates.state.value.items.all { it.mergeText == "Merged" })

        // A complete package is no piece, whatever is next to it. That includes one that was loaded a moment ago.
        File(temporary.root, "$OTHER.pkg").writeBytes(first + last)
        File(temporary.root, "${OTHER}_sc.pkg").writeBytes(last)
        assertEquals("$OTHER.pkg is not part of a split update.", errorOf { piecesOf("$OTHER.pkg").size.let {} })
        assertEquals("${OTHER}_0.pkg is missing. Download all pieces of the update first.", errorOf { piecesOf("${OTHER}_sc.pkg").size.let {} })
    }

    @Test
    fun `finds the title ID of a game`() {
        put("Game/sce_sys/param.json", "{\"titleId\":\"PPSA07777\"}")
        assertEquals("PPSA07777", updates.titleIdOf(DiskFolder(File(temporary.root, "Game"))))
        put("Other/sce_sys/param.json", "{")
        put("PS4/sce_sys/param.json", "{\"titleId\":\"CUSA7\"}")
        for (name in listOf("Other", "PS4")) assertEquals("$name has no PS5 title ID.", errorOf { updates.titleIdOf(DiskFolder(File(temporary.root, name))).let {} })
        put("text.pkg")
        assertEquals("text.pkg has no PS5 title ID.", errorOf { updates.titleIdOf(DiskFile(File(temporary.root, "text.pkg"))).let {} })
    }

    private companion object {
        const val SET = "UP9000-PPSA01325_00-ASTROBOT00000000-A0110-V0100"
        const val OTHER = "UP9000-PPSA99999_00-OTHER00000000000-A0110-V0100"
    }
}
