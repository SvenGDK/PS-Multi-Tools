package com.psmultitools.core.formats

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.Expected
import com.psmultitools.core.at
import com.psmultitools.core.int
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.parseHex
import com.psmultitools.core.io.toHex
import com.psmultitools.core.io.write
import com.psmultitools.core.items
import com.psmultitools.core.strings
import com.psmultitools.core.textAt
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotSame
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class SfoFormTest {
    @get:Rule
    val folder = TemporaryFolder()

    private val form = SfoForm()

    private fun rows(): List<SfoRow> = form.state.value.groups.flatMap { it.rows } + form.state.value.languages

    private inline fun <reified R : SfoRow> row(key: String): R = rows().first { it.key == key } as R

    private fun preset(name: String): SfoFile = SfoPresets.all.first { it.name == name }.create()

    @Test
    fun `shows and changes the same rows as the desktop program`() {
        val differences = ArrayList<String>()
        for (case in Expected.read("formats/sfo-form.json").items) {
            val form = SfoForm()
            val name = case.textAt("name")!!
            val sfo = SfoFile.parse(parseHex(case.textAt("data")!!)!!)
            if (case.textAt("isNew") == "True" || case.textAt("isNew") == "true") form.create(sfo) else form.open(sfo)
            var before = linesOf(form)
            assertEquals(name, case.at("steps").items[0].at("lines").strings.joinToString("\n"), before.joinToString("\n"))
            for (step in case.at("steps").items.drop(1)) {
                val action = step.textAt("action")!!
                val message = play(form, action)
                val now = linesOf(form)
                val expected = step.at("lines").strings
                val fresh = now.filter { it !in before }.distinct()
                if (expected != fresh) differences += "$name, $action:\n  expected ${(expected - fresh.toSet()).joinToString("\n           ")}\n  but was  ${(fresh - expected.toSet()).joinToString("\n           ")}"
                val gone = before.filter { it !in now }.distinct().size
                if (step.at("gone").int != gone) differences += "$name, $action: ${step.at("gone").int} lines gone expected, but was $gone"
                if (step.textAt("message") != message) differences += "$name, $action: ${step.textAt("message")} expected, but was $message"
                before = now
            }
            assertEquals(name, case.textAt("result"), form.toBytes().toHex().uppercase())
        }
        assertEquals("", differences.joinToString("\n"))
    }

    @Test
    fun `creates the same new files as the desktop program`() {
        val expected = Expected.read("formats/sfo-presets.json").items
        assertEquals(expected.map { it.textAt("Name") }, SfoPresets.all.map { it.name })
        assertEquals(expected.map { it.textAt("console") }, SfoPresets.all.map { it.console.name })
        assertEquals(expected.map { it.textAt("data") }, SfoPresets.all.map { it.create().toBytes().toHex().uppercase() })
    }

    @Test
    fun `takes changes back`() {
        form.open(preset("PS4 game or app"))
        val start = form.toBytes()
        assertFalse(form.state.value.isChanged || form.state.value.canUndo)
        for (text in listOf("N", "Na", "Name")) row<SfoTextRow>("TITLE").set(text)
        row<SfoFlagsRow>("ATTRIBUTE").let { row -> row.set(row.switches[0], true) }
        row<SfoTextRow>("APP_VER").remove()
        assertFalse(row<SfoTextRow>("APP_VER").isSet)
        form.undo()
        assertEquals("01.00", row<SfoTextRow>("APP_VER").text)
        form.undo()
        assertEquals("0x00000000", row<SfoFlagsRow>("ATTRIBUTE").text)
        assertEquals("Name", row<SfoTextRow>("TITLE").text)
        form.undo()
        assertArrayEquals(start, form.toBytes())
        assertFalse(form.state.value.isChanged || form.state.value.canUndo)
        repeat(5) { form.redo() }
        assertFalse(row<SfoTextRow>("APP_VER").isSet)
        assertFalse(form.state.value.canRedo)
        form.undo()
        row<SfoTextRow>("TITLE").set("Other")
        assertFalse(form.state.value.canRedo)
        form.markSaved(form.toBytes())
        assertFalse(form.state.value.isChanged)
    }

    @Test
    fun `keeps a wrong value until it is corrected`() {
        form.create(preset("PSP UMD game"))
        assertTrue(form.state.value.isChanged)
        assertEquals("PARAM.SFO", form.fileName)
        row<SfoNumberRow>("DISC_NUMBER").set("two")
        row<SfoTextRow>("DISC_ID").set("x".repeat(20))
        row<SfoTextRow>("DISC_VERSION").remove()
        // Other changes do not lose what was typed.
        assertEquals("two", row<SfoNumberRow>("DISC_NUMBER").text)
        assertEquals(1L, form.file.number("DISC_NUMBER"))
        val problem = form.checkBeforeSaving()!!
        assertEquals("These values were not applied: Disc ID, Disc number. Correct them, then save again.", problem.message)
        assertEquals("DISC_ID", problem.key)
        row<SfoNumberRow>("DISC_NUMBER").set("2")
        row<SfoTextRow>("DISC_ID").set("ULES00001")
        assertNull(form.checkBeforeSaving())
        assertEquals(2L, SfoFile.parse(form.toBytes()).number("DISC_NUMBER"))
        // An empty text of a missing parameter is no error and adds nothing.
        row<SfoTextRow>("DISC_VERSION").set("")
        assertFalse(row<SfoTextRow>("DISC_VERSION").isSet)
    }

    @Test
    fun `applies the open editor before saving`() {
        form.open(preset("PS Vita app"))
        assertEquals("param.sfo", form.fileName)
        form.startNew()
        val editor = form.state.value.editor!!
        assertTrue("PUBTOOLINFO" in editor.knownKeys && "TITLE" !in editor.knownKeys)
        assertEquals(editor.knownKeys.sorted(), editor.knownKeys)
        editor.setKey("NEW_KEY")
        form.state.value.editor!!.setKind(SfoKind.Data)
        form.state.value.editor!!.setValue("0")
        // The user does not see the table, so its input does not count.
        assertNull(form.checkBeforeSaving())
        val problem = form.checkBeforeSaving(isTableShown = true)!!
        assertTrue(problem.isInEditor)
        assertEquals("Enter pairs of hexadecimal digits, for example 01 A0 FF.", problem.message)
        form.state.value.editor!!.setValue("01")
        assertNull(form.checkBeforeSaving(isTableShown = true))
        assertArrayEquals(byteArrayOf(1), form.file.find("NEW_KEY")?.data)
        assertFalse(form.state.value.editor!!.isDirty)
        form.state.value.editor!!.remove()
        assertNull(form.state.value.editor)
        assertFalse(form.state.value.isChanged)
    }

    @Test
    fun `keeps the objects of rows that look the same`() {
        form.open(preset("PS3 disc game"))
        val before = rows()
        row<SfoTextRow>("TITLE").set("Name")
        for ((old, new) in before.zip(rows())) if (old.key == "TITLE") assertNotSame(old, new) else assertSame(old.key, old, new)
    }

    @Test
    fun `finds the file of a game`() {
        val game = DiskFolder(folder.root)
        val error = assertThrows(UserException::class.java) { SfoForm.findIn(game) }
        assertEquals("${game.name} contains no PARAM.SFO.", error.message)
        game.write("PARAM.SFO", byteArrayOf(1))
        assertEquals(1L, SfoForm.findIn(game).size)
        game.folder("sce_sys").write("param.sfo", byteArrayOf(1, 2))
        assertEquals(2L, SfoForm.findIn(game).size)
        game.folder("PS3_GAME").write("PARAM.SFO", byteArrayOf(1, 2, 3))
        assertEquals(3L, SfoForm.findIn(game).size)
    }

    /** Does what the user would do on the page. Returns the message that is shown. */
    private fun play(form: SfoForm, action: String): String? {
        val parts = action.split(' ', limit = 3)
        val key = parts.getOrElse(1) { "" }
        val value = parts.getOrElse(2) { "" }
        val state = form.state.value
        val row = (state.groups.flatMap { it.rows } + state.languages).firstOrNull { it.key == key }
        val editor = state.editor
        when (parts[0]) {
            "text" -> (row as? SfoTextRow)?.set(value)
            "number" -> (row as? SfoNumberRow)?.set(value)
            "version" -> (row as? SfoVersionRow)?.set(value)
            "choose" -> (row as? SfoChoiceRow)?.let { choices -> choices.choices.firstOrNull { it.value == value }?.let { choices.choose(it) } }
            "flags" -> (row as? SfoFlagsRow)?.set(value)
            "flag" -> (row as? SfoFlagsRow)?.let { flags -> flags.set(flags.switches.first { it.tip == "0x" + value.substringBefore(' ') }, value.endsWith("on")) }
            "remove" -> form.remove(key)
            "console" -> form.showConsole(ConsoleId.valueOf(key))
            "language" -> {
                state.missingLanguages.firstOrNull { it.key == key }?.let { form.addLanguage(it) }
                form.closeEditor()
            }
            "select" -> form.select(key)
            "new" -> form.startNew()
            "apply" -> return editor?.apply()?.let { null }
            "save" -> return form.checkBeforeSaving()?.let { "${it.title}|${it.message}" }
            "editor" -> when (key) {
                "key" -> editor?.setKey(value)
                "kind" -> editor?.setKind(SfoKind.valueOf(value))
                "value" -> editor?.setValue(value)
                else -> editor?.setSize(value.toIntOrNull())
            }
        }
        return null
    }

    private fun Boolean.shown() = if (this) "True" else "False"

    private fun linesOf(form: SfoForm): List<String> {
        val state = form.state.value
        val lines = ArrayList<String>()
        lines += "console ${state.console}"
        lines += "missing ${state.missingLanguages.size} ${state.missingLanguages.filterIndexed { i, _ -> i % 13 == 0 }.joinToString(", ") { it.label }}"
        for (group in state.groups) for (row in group.rows) lines += "${group.name}: ${lineOf(row)}"
        for (row in state.languages) lines += "language ${lineOf(row)}"
        for (row in state.table) lines += "row ${row.key}|${row.value}|${row.label}|${row.kind}|${row.size}"
        state.editor?.let {
            val size = if (it.hasSize) it.size?.toString().orEmpty() else ""
            val known = if (it.key.isEmpty()) it.knownKeys.size else 0
            lines += "editor ${it.heading}|${it.applyLabel}|${it.key}|${it.kind.label}|${it.value}|$size|${it.valueLabel}|${it.description}|${it.meaning}|${it.error.orEmpty()}|$known"
        }
        return lines
    }

    private fun lineOf(row: SfoRow): String {
        val value = when (row) {
            is SfoTextRow -> "text ${row.text}|${row.size}|${row.isMultiline.shown()}|${row.example}"
            is SfoNumberRow -> "number ${row.text}"
            is SfoVersionRow -> "version ${row.text}|${row.meaning}|${row.example}"
            is SfoChoiceRow -> row.choices.filter { !it.isUnknown }.let { known -> "choice ${row.selected?.value.orEmpty()}|${row.selected?.label.orEmpty()}|${known.size}|${known.take(2).joinToString(", ") { it.label }}" }
            is SfoFlagsRow -> "flags ${row.text}|${row.switches.size}|${row.switches.filter { it.isOn }.joinToString(", ") { "${it.tip} ${it.label}" }}"
        }
        return "${row.key}|${row.label}|${row.isSet.shown()}|$value|${row.error.orEmpty()}|${row.hint.orEmpty()}"
    }
}
