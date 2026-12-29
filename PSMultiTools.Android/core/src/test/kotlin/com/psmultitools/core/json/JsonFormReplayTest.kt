package com.psmultitools.core.json

import com.psmultitools.core.Expected
import com.psmultitools.core.at
import com.psmultitools.core.int
import com.psmultitools.core.items
import com.psmultitools.core.strings
import com.psmultitools.core.textAt
import org.junit.Assert.assertEquals
import org.junit.Test

/** Does the same steps as in the desktop program and compares everything that the page shows. */
class JsonFormReplayTest {
    private val messages = ArrayList<String>()

    @Test
    fun `shows and changes the same rows as the desktop program`() {
        val differences = ArrayList<String>()
        for (case in Expected.read("json/form.json").items) {
            val form = JsonForm(if (case.textAt("type") == "param.json") JsonFileType.param else JsonFileType.manifest) { messages += it }
            val name = case.textAt("name")!!
            form.open(case.textAt("text")!!.toByteArray(), "file.json")
            var before = linesOf(form)
            assertEquals(name, case.at("steps").items[0].at("lines").strings.joinToString("\n"), before.joinToString("\n"))
            for (step in case.at("steps").items.drop(1)) {
                val action = step.textAt("action")!!
                messages.clear()
                play(form, action)
                val now = linesOf(form)
                val expected = step.at("lines").strings
                val fresh = now.filter { it !in before }.distinct()
                if (expected != fresh) differences += "$name, $action:\n  expected ${(expected - fresh.toSet()).joinToString("\n           ")}\n  but was  ${(fresh - expected.toSet()).joinToString("\n           ")}"
                val gone = before.filter { it !in now }.distinct().size
                if (step.at("gone").int != gone) differences += "$name, $action: ${step.at("gone").int} lines gone expected, but was $gone"
                if (step.at("messages").strings != messages) differences += "$name, $action: ${step.at("messages").strings} expected, but was $messages"
                before = now
            }
        }
        assertEquals("", differences.joinToString("\n"))
    }

    private fun play(form: JsonForm, action: String) {
        val rest = action.substringAfter(' ', "")
        val key = rest.substringBefore(' ')
        val value = rest.substringAfter(' ', "")
        val rows = form.state.value.groups.flatMap { it.rows }
        val row = rows.firstOrNull { it.keyName == key }
        val index = value.substringBefore(' ').toIntOrNull() ?: 0
        val text = value.substringAfter(' ', "")
        val titles = rows.firstNotNullOfOrNull { it as? JsonLanguagesRow }
        val ages = rows.firstNotNullOfOrNull { it as? JsonAgesRow }
        when (action.substringBefore(' ')) {
            "text" -> (row as JsonTextRow).set(value)
            "raw" -> (row as JsonRawRow).set(value)
            "choose" -> (row as JsonChoiceRow).let { choices -> choices.choose(choices.choices.first { it.json == value }) }
            "switch" -> (row as JsonSwitchRow).set(value == "on")
            "add" -> row!!.add()
            "remove" -> row!!.remove()
            "entry" -> (row as JsonListRow).let { it.set(it.entries[index], text) }
            "addEntry" -> if (row is JsonListRow) row.addEntry() else (row as JsonIntentsRow).addEntry()
            "removeEntry" -> if (row is JsonListRow) row.removeEntry(row.entries[index]) else (row as JsonIntentsRow).removeEntry(row.entries[index])
            "intent" -> (row as JsonIntentsRow).let { intents -> intents.choose(intents.entries[index], intents.entries[index].choices.first { it.json == text }) }
            "title" -> titles!!.set(titles.entries.first { it.language.code == key }, value)
            "default" -> titles!!.setDefault(titles.languages.first { it.code == key })
            "language" -> titles!!.addLanguage(titles.free.first { it.code == key })
            "allLanguages" -> titles!!.addAll()
            "renameAll" -> {
                messages += "One title for all languages|${titles!!.setAllText}|${titles.mainTitle}"
                if (rest.isNotEmpty()) titles.setAll(rest)
            }
            "removeLanguage" -> titles!!.removeLanguage(titles.entries.first { it.language.code == key })
            "country" -> ages!!.addCountry(ages.free.first { it.code == key })
            "age" -> ages!!.set(ages.entries.first { it.country.code == key }, value)
            "ageAll" -> {
                messages += "One age for all countries|${ages!!.setAllText}|${ages.defaultAge}"
                ages.setAll(rest)?.let { messages += it }
            }
            "allCountries" -> ages!!.addAll()
            "removeCountry" -> ages!!.removeCountry(ages.entries.first { it.country.code == key })
            "value" -> form.addValue(rest.substringBefore('|'), rest.substringAfter('|'))
            "type" -> {
                form.typeText(rest)
                form.read()
            }
        }
    }

    private fun Boolean.shown() = if (this) "True" else "False"

    private fun linesOf(form: JsonForm): List<String> {
        val state = form.state.value
        val lines = arrayListOf(
            "text ${state.text}",
            "state ${state.title}|${state.isChanged.shown()}|${state.hasExtras.shown()}|${state.hasUnsavedChanges.shown()}|${state.problem?.line ?: ""}:${state.problem?.column ?: ""}",
        )
        for (group in state.groups) {
            lines += "group ${group.name} ${group.count}"
            for (row in group.rows) lines += "${group.name}: ${row.keyName}|${row.label}|" + if (row.isSet) "${valueOf(row)}|${row.error.orEmpty()}|${row.isInvalid.shown()}" else "-"
        }
        for (issue in state.issues) lines += "issue ${issue.path}|${issue.text}"
        return lines
    }

    private fun valueOf(row: JsonRow): String = when (row) {
        is JsonTextRow -> "${row.text}|${row.meaning}"
        is JsonChoiceRow -> "${row.selected?.label.orEmpty()}|${row.selected?.text.orEmpty()}"
        is JsonSwitchRow -> row.isOn.shown()
        is JsonListRow -> row.entries.joinToString(", ") { "[${it.text}] ${it.error.orEmpty()}" }
        is JsonIntentsRow -> row.entries.joinToString(", ") { "${it.selected.label} ${(it.selected in it.choices).shown()}" }
        is JsonLanguagesRow ->
            "${row.default ?: ""}|${row.entries.joinToString(", ") { "${it.language.name} [${it.text}]" }}|${row.languages.size}|${row.free.size}|${row.free.firstOrNull()?.name.orEmpty()}"
        is JsonAgesRow -> "${row.entries.joinToString(", ") { "${it.country.name} [${it.text}] ${it.error.orEmpty()}" }}|${row.free.size}|${row.free.firstOrNull()?.name.orEmpty()}"
        is JsonRawRow -> row.text
    }
}
