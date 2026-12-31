package com.psmultitools.core.json

import com.psmultitools.core.Expected
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.write
import com.psmultitools.core.textAt
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNotSame
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class JsonFormTest {
    @get:Rule
    val folder = TemporaryFolder()

    private val errors = ArrayList<String>()
    private val form = JsonForm(JsonFileType.param) { errors += it }
    private val real = Expected.read("json/texts.json").textAt("real")!!

    private inline fun <reified R : JsonRow> row(key: String): R = form.state.value.groups.flatMap { it.rows }.first { it.keyName == key } as R

    private fun open(text: String) = form.open(text.toByteArray(), "param.json")

    @Test
    fun `shows the rows of a file`() {
        open(real)
        val state = form.state.value
        assertTrue(state.canEditRows)
        assertEquals("Game ü\uD83D\uDE00  PPSA01234", state.title)
        assertEquals(listOf("General", "Versions", "Titles", "Age limits", "Attributes", "Memory", "Sharing", "Activities", "Creation", "Other values"), state.groups.map { it.name })
        assertEquals(listOf(4, 1, 2, 2, 1, 0, 1, 0, 0, 1), state.groups.map { it.count })
        val title = row<JsonTextRow>("titleId")
        assertEquals(listOf("Title ID", "PPSA01234", null, null), listOf(title.label, title.text, title.help, title.error))
        assertEquals("0x30000000", row<JsonTextRow>("attribute").meaning)
        assertEquals("Game", row<JsonChoiceRow>("applicationCategoryType").selected?.label)
        assertFalse(row<JsonTextRow>("masterVersion").isSet)
        assertEquals("1.50e+3", row<JsonRawRow>("newKey").text)
        assertEquals(listOf("default" to "0", "US" to "17"), row<JsonAgesRow>("ageLevel").entries.map { it.country.code to it.text })
        assertEquals(listOf("UP9000-PPSA01234_00", ""), row<JsonListRow>("addcont.serviceIdForSharing").entries.map { it.text })
        assertFalse(state.isChanged || state.hasUnsavedChanges || state.canUndo || state.canRedo)
        assertArrayEquals(real.toByteArray(), form.toBytes())
    }

    @Test
    fun `changes only the part of the text that belongs to a row`() {
        open(real)
        row<JsonTextRow>("titleId").set("PPSA99999")
        assertEquals(real.replace("\"titleId\": \"PPSA01234\"", "\"titleId\": \"PPSA99999\""), form.state.value.text)
        assertEquals(listOf("contentId"), form.state.value.issues.map { it.path })
        assertEquals("General", form.groupOf("contentId")?.name)
        assertTrue(form.state.value.isChanged)
        form.undo()
        assertEquals(real, form.state.value.text)
        assertFalse(form.state.value.isChanged)
        form.redo()
        assertEquals("PPSA99999", row<JsonTextRow>("titleId").text)
    }

    @Test
    fun `shows the changes of an earlier run again`() {
        val changed = real.replace("PPSA01234", "PPSA99999")
        form.restore(changed, real.toByteArray(), "param.json")
        assertEquals("PPSA99999", row<JsonTextRow>("titleId").text)
        assertTrue(form.state.value.isChanged && form.state.value.hasUnsavedChanges)
        assertTrue(form.isUntouched(real.toByteArray()))
        form.undo()
        assertEquals(real, form.state.value.text)
        assertFalse(form.state.value.hasUnsavedChanges)
    }

    @Test
    fun `shows no values for a restored text with an error`() {
        form.create()
        form.restore(real.replace("PPSA01234\"", "PPSA01234"), null, "param.json")
        val state = form.state.value
        assertNotNull(state.problem)
        assertEquals("", state.title)
        assertEquals(0, state.groups.sumOf { it.count })
        assertTrue(state.hasUnsavedChanges)
        assertFalse(state.canEditRows || state.canUndo)
        form.typeText(real)
        form.read()
        assertEquals("PPSA01234", row<JsonTextRow>("titleId").text)
    }

    @Test
    fun `takes typing in one row back in one step`() {
        open(real)
        for (text in listOf("PPSA0123", "PPSA012", "PPSA0129", "PPSA01299")) row<JsonTextRow>("titleId").set(text)
        row<JsonTextRow>("contentVersion").set("01.005.000")
        row<JsonTextRow>("titleId").set("PPSA00000")
        form.undo()
        assertEquals("PPSA01299", row<JsonTextRow>("titleId").text)
        form.undo()
        assertEquals("01.004.000", row<JsonTextRow>("contentVersion").text)
        form.undo()
        assertEquals(real, form.state.value.text)
        assertFalse(form.state.value.canUndo)
        repeat(4) { form.redo() }
        assertEquals("PPSA00000", row<JsonTextRow>("titleId").text)
    }

    @Test
    fun `keeps the typed form of a number until another row changes`() {
        open(real)
        row<JsonTextRow>("attribute").set("0x100")
        assertEquals("0x100", row<JsonTextRow>("attribute").text)
        assertEquals("0x100", row<JsonTextRow>("attribute").meaning)
        assertTrue("\"attribute\": 256," in form.state.value.text)
        row<JsonTextRow>("attribute").set("0x1g")
        val wrong = row<JsonTextRow>("attribute")
        assertEquals(listOf("0x1g", "Enter a whole number.", true), listOf(wrong.text, wrong.error, wrong.isInvalid))
        assertTrue("\"attribute\": 256," in form.state.value.text)
        val check = form.checkBeforeSaving() as JsonSaveCheck.Refused
        assertEquals(listOf("A value is not complete", "Correct \"Attribute 1\" first.", "attribute"), listOf(check.title, check.message, check.path))
        row<JsonTextRow>("contentVersion").set("01.005.000")
        assertEquals("256", row<JsonTextRow>("attribute").text)
        assertNull(row<JsonTextRow>("attribute").error)
        assertEquals(JsonSaveCheck.Ready, form.checkBeforeSaving())
        row<JsonTextRow>("attribute").set("5000000000")
        assertEquals("Use a number from 0 to 4294967295.", row<JsonTextRow>("attribute").error)
        assertFalse(row<JsonTextRow>("attribute").isInvalid)
        val question = form.checkBeforeSaving() as JsonSaveCheck.Question
        assertEquals(listOf("Attribute 1: Use a number from 0 to 4294967295."), question.details)
    }

    @Test
    fun `accepts firmware as people write it`() {
        open("{}")
        row<JsonTextRow>("requiredSystemSoftwareVersion").add()
        assertEquals("Firmware 01.00", row<JsonTextRow>("requiredSystemSoftwareVersion").meaning)
        row<JsonTextRow>("requiredSystemSoftwareVersion").set("4.51")
        val row = row<JsonTextRow>("requiredSystemSoftwareVersion")
        assertEquals(listOf("4.51", "Firmware 04.51", null), listOf(row.text, row.meaning, row.error))
        assertEquals("{\n  \"requiredSystemSoftwareVersion\": \"0x0451000000000000\"\n}", form.state.value.text)
        row.set("4.5")
        assertEquals("Use 0x and 16 digits, for example 0x0451000000000000.", row<JsonTextRow>("requiredSystemSoftwareVersion").error)
        assertTrue("\"4.5\"" in form.state.value.text)
    }

    @Test
    fun `keeps the length of values that are filled with blanks`() {
        open("{\"deeplinkUri\":\"abc       \",\"titleId\":\"PPSA00001\"}")
        assertEquals("abc", row<JsonTextRow>("deeplinkUri").text)
        for (text in listOf("abcdefghij", "abcdefghi", "ab ")) row<JsonTextRow>("deeplinkUri").set(text)
        assertEquals("ab ", row<JsonTextRow>("deeplinkUri").text)
        assertEquals("{\"deeplinkUri\":\"ab        \",\"titleId\":\"PPSA00001\"}", form.state.value.text)
    }

    @Test
    fun `offers known values and keeps an unknown one`() {
        open("""{"applicationCategoryType":7,"applicationDrmType":"free","pubtools":{"submission":true}}""")
        val type = row<JsonChoiceRow>("applicationCategoryType")
        assertEquals(listOf("7", "Unknown"), listOf(type.selected?.text, type.selected?.label))
        assertEquals(9, type.choices.size)
        assertEquals("Known values: 0, 65536, 65792, 131328, 131584, 16777216, 33554432, 67108864.", type.error)
        type.choose(type.choices[1])
        row<JsonChoiceRow>("applicationDrmType").let { row -> row.choose(row.choices.first { it.label == "Demo" }) }
        row<JsonSwitchRow>("pubtools.submission").set(false)
        assertEquals("""{"applicationCategoryType":65536,"applicationDrmType":"demo","pubtools":{"submission":false}}""", form.state.value.text)
        assertEquals(8, row<JsonChoiceRow>("applicationCategoryType").choices.size)
        assertFalse(row<JsonSwitchRow>("pubtools.submission").isOn)
    }

    @Test
    fun `edits lists`() {
        open(real)
        fun ids() = row<JsonListRow>("addcont.serviceIdForSharing")
        ids().set(ids().entries[1], "EP1")
        assertEquals("Use 19 characters in the form UP9000-PPSA12345_00.", ids().entries[1].error)
        assertNull(ids().error)
        ids().set(ids().entries[1], "EP9000-PPSA01234_00")
        ids().addEntry()
        // The places of this list stay, only their texts are removed.
        ids().removeEntry(ids().entries[0])
        assertEquals(listOf("", "EP9000-PPSA01234_00", ""), ids().entries.map { it.text })
        assertTrue("[\"                   \", \"EP9000-PPSA01234_00\", \"                   \"]" in form.state.value.text)
        row<JsonListRow>("savedata.titleIdForTransferringPs4").add()
        val games = { row<JsonListRow>("savedata.titleIdForTransferringPs4") }
        games().addEntry()
        games().addEntry()
        games().set(games().entries[1], " CUSA00001 ")
        assertEquals(" CUSA00001 ", games().entries[1].text)
        games().removeEntry(games().entries[0])
        assertEquals(listOf("CUSA00001"), games().entries.map { it.text })
        // A button that was pressed twice.
        games().removeEntry(JsonListEntry(5, "", null))
        assertEquals(1, games().entries.size)
    }

    @Test
    fun `edits activities`() {
        open("""{"gameIntent":{"permittedIntents":[{"intentType":"launchActivity","x":1},{"intentType":"new"},5]}}""")
        fun kinds() = row<JsonIntentsRow>("gameIntent.permittedIntents")
        assertEquals(listOf("Start an activity", "new", ""), kinds().entries.map { it.selected.label })
        assertEquals(listOf(4, 5, 5), kinds().entries.map { it.choices.size })
        kinds().choose(kinds().entries[0], kinds().entries[0].choices[1])
        kinds().choose(kinds().entries[2], kinds().entries[2].choices[3])
        kinds().addEntry()
        kinds().removeEntry(kinds().entries[1])
        assertEquals("""{"gameIntent":{"permittedIntents":[{"intentType":"joinSession","x":1},{"intentType":"launchTournamentMatch"},{"intentType":"launchActivity"}]}}""", form.state.value.text)
    }

    @Test
    fun `edits titles`() {
        open(real)
        fun titles() = row<JsonLanguagesRow>("localizedParameters")
        assertEquals("Game ü\uD83D\uDE00", titles().mainTitle)
        assertEquals(28, titles().free.size)
        assertEquals("Arabic", titles().free[0].name)
        assertEquals("The title will be set for all 2 languages of the file.", titles().setAllText)
        titles().addLanguage(titles().free.first { it.code == "fr-FR" })
        assertEquals(listOf("de-DE" to "Spiel ü\uD83D\uDE00", "en-US" to "Game ü\uD83D\uDE00", "fr-FR" to "Game ü\uD83D\uDE00"), titles().entries.map { it.language.code to it.text })
        titles().set(titles().entries[2], "Jeu ")
        assertEquals("Jeu ", titles().entries[2].text)
        titles().setDefault(titles().languages.first { it.code == "de-DE" })
        assertEquals("Spiel ü\uD83D\uDE00  PPSA01234", form.state.value.title)
        titles().removeLanguage(titles().entries[0])
        assertEquals("de-DE", titles().default?.code)
        assertEquals(listOf("Titles: The default language German has no title."), form.state.value.issues.map { it.text })
        titles().setAll("One")
        titles().addAll()
        assertEquals(30, titles().count)
        assertTrue(titles().entries.all { it.text == "One" })
        assertTrue(titles().free.isEmpty())
        // The keys were sorted before, so they still are.
        val names = (JsonFile.parse(form.state.value.text).root.find("localizedParameters") as JsonGroup).names
        assertEquals(names.sorted(), names)
    }

    @Test
    fun `edits ages`() {
        open(real)
        fun ages() = row<JsonAgesRow>("ageLevel")
        assertEquals(69, ages().free.size)
        ages().set(ages().entries[0], "x")
        ages().set(ages().entries[1], "18")
        assertTrue(ages().isInvalid)
        assertEquals(listOf("Use an age from 0 to 99.", null), ages().entries.map { it.error })
        assertTrue("\"US\": 18" in form.state.value.text)
        ages().set(ages().entries[0], "3")
        assertFalse(ages().isInvalid)
        ages().addCountry(ages().free.first { it.code == "DE" })
        assertEquals(listOf("default" to "3", "DE" to "3", "US" to "18"), ages().entries.map { it.country.code to it.text })
        assertEquals("Use an age from 0 to 99.", ages().setAll("100"))
        assertNull(ages().setAll("12"))
        assertEquals("The age will be set for all 3 entries.", ages().setAllText)
        ages().addAll()
        assertEquals(71, ages().count)
        ages().removeCountry(ages().entries.first { it.country.code == "US" })
        ages().remove()
        assertFalse(ages().isSet)
        ages().add()
        assertEquals(listOf("All other countries" to "0"), ages().entries.map { it.country.name to it.text })
    }

    @Test
    fun `edits values without an own field`() {
        open(real)
        row<JsonRawRow>("newKey").set("[1,")
        val wrong = row<JsonRawRow>("newKey")
        assertEquals(listOf("[1,", "Enter a JSON value: \"text\", 12, true, [ ... ] or { ... }."), listOf(wrong.text, wrong.error))
        row<JsonRawRow>("newKey").set("[1,{\"a\":2}]")
        assertTrue("\"newKey\": [\r\n    1,\r\n    {\r\n      \"a\": 2\r\n    }\r\n  ],\r\n" in form.state.value.text)
        assertEquals("Enter a name such as newKey or group.newKey.", form.addValue("a..b", "1"))
        assertNull(form.addValue("pubtools.x", "abc"))
        assertNull(form.addValue("y", "true"))
        assertEquals(listOf("newKey", "pubtools.x", "y"), form.state.value.groups.last().rows.map { it.keyName })
        assertEquals("\"abc\"", row<JsonRawRow>("pubtools.x").text)
        row<JsonRawRow>("pubtools.x").remove()
        assertFalse("pubtools" in form.state.value.text)
        form.addValue("titleId.x", "1")
        assertEquals(listOf("\"titleId\" holds a single value in this file. Remove it first."), errors)
        assertEquals("PPSA01234", row<JsonTextRow>("titleId").text)
    }

    @Test
    fun `finds the row of a value`() {
        open(real)
        val groups = form.state.value.groups
        fun placeOf(name: String) = form.placeOf(name)?.let { (index, row) -> groups[index].name to row.keyName }
        assertEquals("General" to "contentId", placeOf("contentId"))
        assertEquals("Sharing" to "savedata.titleIdForTransferringPs4", placeOf("savedata.titleIdForTransferringPs4"))
        assertNull(placeOf("missing"))
        // A new value in a group without a row of its own is a part of the row for the whole group.
        assertNull(form.addValue("own.group.value", "1"))
        assertEquals(form.state.value.groups.lastIndex to "own", form.placeOf("own.group.value")?.let { (index, row) -> index to row.keyName })
        assertNull(form.placeOf("owner"))
    }

    @Test
    fun `keeps names with dots apart from groups`() {
        open("""{"a.b":1,"a":{"b":2}}""")
        val (first, second) = form.state.value.groups.last().rows.map { it as JsonRawRow }
        first.set("5")
        assertEquals(listOf("5", "{\n  \"b\": 2\n}"), form.state.value.groups.last().rows.map { (it as JsonRawRow).text })
        second.set("6")
        assertEquals("""{"a.b":5,"a":6}""", form.state.value.text)
    }

    @Test
    fun `shows the plain text and its first error`() {
        open(real)
        val broken = real.replace("\"applicationCategoryType\": 0,", "\"applicationCategoryType\": 0")
        form.typeText(broken)
        assertNull(form.state.value.problem)
        assertTrue(form.state.value.isChanged)
        form.read()
        val state = form.state.value
        assertEquals(JsonProblem(JsonReader.NO_COMMA, 7, 3), state.problem)
        assertFalse(state.canEditRows)
        // The last readable values stay on the page, but nothing can change them.
        row<JsonTextRow>("titleId").set("PPSA99999")
        row<JsonAgesRow>("ageLevel").setAll("5")
        assertEquals(broken, form.state.value.text)
        assertEquals("PPSA01234", row<JsonTextRow>("titleId").text)
        val check = form.checkBeforeSaving() as JsonSaveCheck.Refused
        assertEquals("Line 7, column 3: Unexpected character. A comma may be missing before it. The console would not be able to read the file.", check.message)
        assertNull(check.path)
        form.undo()
        assertEquals(real, form.state.value.text)
        assertTrue(form.state.value.canEditRows)
    }

    @Test
    fun `does not lose text that was typed a moment ago`() {
        open("{\"titleId\":\"PPSA00001\"}")
        form.typeText("{\"titleId\":\"PPSA00002\"}")
        row<JsonTextRow>("contentVersion").add()
        // The keys of the file are in alphabetical order, so a new one gets its place there.
        assertEquals("{\"contentVersion\":\"01.000.000\", \"titleId\":\"PPSA00002\"}", form.state.value.text)
    }

    @Test
    fun `opens a damaged file as text`() {
        open("{\"titleId\":")
        val state = form.state.value
        assertEquals("{\"titleId\":", state.text)
        assertEquals(1, state.problem?.line)
        assertTrue(state.groups.flatMap { it.rows }.none { it.isSet })
        assertTrue(state.issues.isEmpty())
        assertThrows(UserException::class.java) { form.open(byteArrayOf(0x7B, 0xFC.toByte()), "param.json") }
        assertEquals("{\"titleId\":", form.state.value.text)
    }

    @Test
    fun `removes comments when it is saved`() {
        open("{\n  // id\n  \"titleId\": \"PPSA00001\",\n}")
        assertTrue(form.state.value.hasExtras)
        val data = form.toBytes()
        assertEquals("{\n  \"titleId\": \"PPSA00001\"\n}", String(data))
        assertFalse(form.state.value.hasExtras)
        assertTrue(form.state.value.isChanged)
        form.markSaved(data)
        assertFalse(form.state.value.isChanged)
        assertTrue(form.isUntouched(data))
        assertFalse(form.isUntouched("{}".toByteArray()))
        form.undo()
        assertTrue(form.state.value.hasExtras && form.state.value.isChanged)
    }

    @Test
    fun `starts new files`() {
        form.create()
        assertEquals("Homebrew  PPSA99999", form.state.value.title)
        assertFalse(form.state.value.isChanged)
        assertEquals("New param.json, not saved yet", form.placeText(null))
        // Another program was faster and has written a file at the place of the new one.
        assertFalse(form.isUntouched("{}".toByteArray()))
        row<JsonTextRow>("titleId").set("PPSA00001")
        assertEquals("/a/param.json (read-only) (changed)", form.placeText("/a/param.json", isReadOnly = true))
        for (type in listOf(JsonFileType.param, JsonFileType.manifest)) for (template in type.templates) {
            val fresh = JsonForm(type).also { it.create(template) }
            assertNull(template.name, fresh.state.value.problem)
            assertTrue(template.name, fresh.state.value.issues.isEmpty())
            assertEquals(template.name, 0, fresh.state.value.groups.last().rows.size)
        }
        val manifest = JsonForm(JsonFileType.manifest).also { it.create() }
        assertEquals("NPXS00000", manifest.state.value.title)
    }

    @Test
    fun `finds the file of a backup folder`() {
        val backup = DiskFolder(folder.root)
        assertNull(JsonFileType.param.findIn(backup))
        backup.folder("SCE_SYS").write("Param.json", "{}".toByteArray())
        assertEquals("{}", String(JsonFile.bytesOf(JsonFileType.param.findIn(backup)!!)))
        backup.write("manifest.json", "{}".toByteArray())
        assertEquals("manifest.json", JsonFileType.manifest.findIn(backup)?.name)
    }

    @Test
    fun `keeps the objects of rows that look the same`() {
        open(real)
        val before = form.state.value.groups.flatMap { it.rows }
        row<JsonTextRow>("contentVersion").set("01.005.000")
        val after = form.state.value.groups.flatMap { it.rows }
        for ((old, new) in before.zip(after)) if (old.keyName == "contentVersion") assertNotSame(old, new) else assertSame(old.keyName, old, new)
    }

    @Test
    fun `joins typed letters to steps`() {
        val history = TextHistory()
        var text = ""
        for (letter in "ab\ncd") {
            history.add(text, text + letter, TextHistory.TYPING)
            text += letter
        }
        for (i in 0..1) {
            history.add(text, text.dropLast(1), TextHistory.TYPING)
            text = text.dropLast(1)
        }
        assertEquals("ab\n", text)
        text = history.undo(text)!!
        assertEquals("ab\ncd", text)
        text = history.undo(text)!!
        assertEquals("ab\n", text)
        text = history.undo(text)!!
        assertEquals("ab", text)
        text = history.redo(text)!!
        history.add(text, "x$text", TextHistory.TYPING)
        assertNull(history.redo("x$text"))
        assertEquals(text, history.undo("x$text"))
    }
}
