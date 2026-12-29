package com.psmultitools.app.tools.editors

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.psmultitools.app.AppHost
import com.psmultitools.app.shell.DialogChoice
import com.psmultitools.app.theme.*
import com.psmultitools.app.ui.*
import com.psmultitools.core.json.JsonAgeEntry
import com.psmultitools.core.json.JsonAgesRow
import com.psmultitools.core.json.JsonChoiceRow
import com.psmultitools.core.json.JsonIntentsRow
import com.psmultitools.core.json.JsonLanguagesRow
import com.psmultitools.core.json.JsonListRow
import com.psmultitools.core.json.JsonRawRow
import com.psmultitools.core.json.JsonRegion
import com.psmultitools.core.json.JsonRow
import com.psmultitools.core.json.JsonRowGroup
import com.psmultitools.core.json.JsonRules
import com.psmultitools.core.json.JsonSwitchRow
import com.psmultitools.core.json.JsonTextRow
import com.psmultitools.core.text.t
import kotlinx.coroutines.launch

/** A piece of the list of values. Long lists of languages and countries have one piece per entry, so only the visible ones are built. */
internal class JsonRowPart(val key: String, val kind: String, val content: @Composable () -> Unit)

/** Draws the values of a JSON file. While its text has an error, [canEdit] is false and the values are locked. */
internal class JsonRowViews(private val canEdit: () -> Boolean, private val edit: (() -> Unit) -> Unit) {
    /** The value that was just added. Its field gets the keyboard once. */
    private var newest: String? = null

    fun partsOf(group: JsonRowGroup, addValue: () -> Unit): List<JsonRowPart> {
        val parts = group.rows.flatMap { partsOf(it) }
        if (!group.isOthers) return parts
        return parts + JsonRowPart("", "others") {
            Hint(t("Values without a field of their own. They are kept unchanged."))
            LinkButton(t("Add value"), AppIcons.Plus, Modifier.flush(), canEdit(), addValue)
        }
    }

    private fun partsOf(row: JsonRow): List<JsonRowPart> {
        val key = row.keyName
        if (!row.isSet) return listOf(JsonRowPart(key, "missing") { MissingRow(row.label, t("Not set"), enabled = canEdit()) { add(row) } })
        return when (row) {
            is JsonTextRow -> listOf(JsonRowPart(key, "text") { TextValue(row) })
            is JsonRawRow -> listOf(JsonRowPart(key, "raw") { Field(row, row.text, row::set, "", codeKeyboard, isCode = true, lines = 8) })
            is JsonChoiceRow -> listOf(JsonRowPart(key, "choice") { ChoiceValue(row) })
            is JsonSwitchRow -> listOf(JsonRowPart(key, "switch") { SwitchValue(row) })
            is JsonListRow -> listOf(JsonRowPart(key, "list") { ListValue(row) })
            is JsonIntentsRow -> listOf(JsonRowPart(key, "intents") { IntentsValue(row) })
            is JsonLanguagesRow -> listOf(JsonRowPart(key, "languages") { LanguagesTop(row) }) +
                row.entries.map { entry -> JsonRowPart("$key.${entry.language.code}", "language") { TitleField(row, entry.language, entry.text) { row.set(entry, it) } } } +
                JsonRowPart("$key ", "languageActions") { LanguagesBottom(row) }
            is JsonAgesRow -> listOf(JsonRowPart(key, "ages") { ValueHead(row) }) +
                row.entries.map { entry -> JsonRowPart("$key.${entry.country.code}", "age") { AgeField(row, entry) } } +
                JsonRowPart("$key ", "ageActions") { AgesBottom(row) }
        }
    }

    private fun add(row: JsonRow) {
        newest = row.keyName
        edit(row::add)
    }

    /** Name, explanation and the button to remove a value that has more than one field. */
    @Composable
    private fun ValueHead(row: JsonRow) = Row(verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
            Text(row.label, style = MaterialTheme.typography.titleMedium, color = palette.fg)
            row.help?.let { Hint(it) }
            row.error?.let { ErrorText(it) }
        }
        IconAction(AppIcons.Trash, t("Remove value"), enabled = canEdit()) { edit(row::remove) }
    }

    @Composable
    private fun TextValue(row: JsonTextRow) = Field(row, row.text, row::set, row.meaning, codeKeyboard)

    /** A field with the name of the key while the user is in it. The button to remove the value is there then, too. */
    @Composable
    private fun Field(row: JsonRow, text: String, set: (String) -> Unit, meaning: String, keyboard: KeyboardOptions, isCode: Boolean = false, lines: Int = 1) {
        var hasFocus by remember { mutableStateOf(false) }
        val focus = remember { FocusRequester() }
        LaunchedEffect(Unit) {
            if (newest != row.keyName) return@LaunchedEffect
            newest = null
            focus.requestFocus()
        }
        TextInput(
            text,
            { edit { set(it) } },
            row.label,
            Modifier.focusRequester(focus).onFocusChanged { hasFocus = it.isFocused },
            help = listOf(if (hasFocus && row.hasOwnLabel) row.keyName else "", meaning, row.help.orEmpty()).filter { it.isNotEmpty() }.joinToString("\n"),
            error = row.error.takeIf { row.isInvalid },
            warning = row.error,
            enabled = canEdit(),
            isCode = isCode,
            lines = lines,
            keyboard = keyboard,
            trailing = if (hasFocus) ({ IconAction(AppIcons.Trash, t("Remove value")) { edit(row::remove) } }) else null,
        )
    }

    @Composable
    private fun Problem(row: JsonRow) = row.error?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = palette.warn) }

    @Composable
    private fun ChoiceValue(row: JsonChoiceRow) = Column {
        ChoiceInput(
            row.selected,
            listOf(null) + row.choices,
            { choice -> edit { if (choice == null) row.remove() else row.choose(choice) } },
            row.label,
            Modifier.fillMaxWidth(),
            row.help.orEmpty(),
            canEdit(),
            detail = { it?.text?.takeIf { text -> text != it.label }.orEmpty() },
        ) { it?.label ?: t("Not set") }
        Problem(row)
    }

    @Composable
    private fun SwitchValue(row: JsonSwitchRow) = Column {
        Row(verticalAlignment = Alignment.CenterVertically) {
            SwitchRow(row.isOn, { edit { row.set(it) } }, row.label, Modifier.weight(1f), row.help.orEmpty(), canEdit())
            IconAction(AppIcons.Trash, t("Remove value"), enabled = canEdit()) { edit(row::remove) }
        }
        Problem(row)
    }

    @Composable
    private fun ListValue(row: JsonListRow) = Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        ValueHead(row)
        row.entries.forEach { entry ->
            TextInput(
                entry.text,
                { edit { row.set(entry, it) } },
                "${row.label} ${entry.index + 1}",
                warning = entry.error,
                enabled = canEdit(),
                keyboard = idKeyboard,
                trailing = { IconAction(AppIcons.X, t("Remove entry"), enabled = canEdit()) { edit { row.removeEntry(entry) } } },
            )
        }
        LinkButton(t("Add entry"), AppIcons.Plus, Modifier.flush(), canEdit()) { edit(row::addEntry) }
    }

    @Composable
    private fun IntentsValue(row: JsonIntentsRow) = Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        ValueHead(row)
        row.entries.forEach { entry ->
            Row(verticalAlignment = Alignment.CenterVertically) {
                ChoiceInput(entry.selected, entry.choices, { edit { row.choose(entry, it) } }, "${row.label} ${entry.index + 1}", Modifier.weight(1f), enabled = canEdit()) { it.label }
                IconAction(AppIcons.X, t("Remove entry"), enabled = canEdit()) { edit { row.removeEntry(entry) } }
            }
        }
        LinkButton(t("Add entry"), AppIcons.Plus, Modifier.flush(), canEdit()) { edit(row::addEntry) }
    }

    // Titles

    @Composable
    private fun LanguagesTop(row: JsonLanguagesRow) = Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        ValueHead(row)
        ChoiceInput(row.default, row.languages, { edit { it?.let(row::setDefault) } }, t("Default language"), Modifier.fillMaxWidth(), enabled = canEdit()) { it?.toString().orEmpty() }
    }

    @Composable
    private fun TitleField(row: JsonLanguagesRow, language: JsonRegion, text: String, set: (String) -> Unit) {
        var hasFocus by remember { mutableStateOf(false) }
        TextInput(
            text,
            { edit { set(it) } },
            language.toString(),
            Modifier.onFocusChanged { hasFocus = it.isFocused },
            enabled = canEdit(),
            keyboard = KeyboardOptions(KeyboardCapitalization.Sentences),
            trailing = if (hasFocus) ({ IconAction(AppIcons.Trash, t("Remove language")) { row.entries.firstOrNull { it.language == language }?.let { entry -> edit { row.removeLanguage(entry) } } } }) else null,
        )
    }

    @Composable
    private fun LanguagesBottom(row: JsonLanguagesRow) {
        if (row.free.isNotEmpty()) {
            Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                LinkButton(t("Add language"), AppIcons.Plus, Modifier.flush(), canEdit()) { choose(t("Add language"), row.free) { row.addLanguage(it) } }
                LinkButton(t("Add all"), enabled = canEdit()) { edit(row::addAll) }
            }
        }
        if (row.entries.size > 1) {
            LinkButton(t("One title for all"), AppIcons.Languages, Modifier.flush(), canEdit()) {
                AppHost.scope.launch { AppHost.dialogs.prompt(t("One title for all"), t("Title"), row.mainTitle, t("Apply"), row.setAllText)?.let { edit { row.setAll(it) } } }
            }
        }
    }

    // Ages

    @Composable
    private fun AgeField(row: JsonAgesRow, entry: JsonAgeEntry) = Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(entry.country.name, style = MaterialTheme.typography.bodyLarge, color = palette.fg)
            if (entry.error == null) Text(entry.country.code, style = MaterialTheme.typography.bodySmall, fontFamily = FontFamily.Monospace, color = palette.fgMuted) else ErrorText(entry.error.orEmpty())
        }
        TextInput(entry.text, { edit { row.set(entry, it) } }, t("Age"), Modifier.width(92.dp), error = if (entry.error == null) null else " ", enabled = canEdit(), keyboard = KeyboardOptions(keyboardType = KeyboardType.Number))
        IconAction(AppIcons.X, t("Remove country"), enabled = canEdit()) { edit { row.removeCountry(entry) } }
    }

    @Composable
    private fun AgesBottom(row: JsonAgesRow) {
        if (row.free.isNotEmpty()) {
            Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                LinkButton(t("Add country"), AppIcons.Plus, Modifier.flush(), canEdit()) { choose(t("Add country"), row.free) { row.addCountry(it) } }
                LinkButton(t("Add all"), enabled = canEdit()) { edit(row::addAll) }
            }
        }
        if (row.entries.size > 1) {
            LinkButton(t("One age for all"), AppIcons.ListChecks, Modifier.flush(), canEdit()) {
                AppHost.scope.launch {
                    val age = AppHost.dialogs.prompt(t("One age for all"), t("Age"), row.defaultAge.toString(), t("Apply"), row.setAllText, JsonRules::age) ?: return@launch
                    edit { row.setAll(age) }
                }
            }
        }
    }

    private fun choose(title: String, regions: List<JsonRegion>, add: (JsonRegion) -> Unit) {
        AppHost.scope.launch { AppHost.dialogs.choose(title, regions.map { DialogChoice(it, it.toString()) })?.let { edit { add(it) } } }
    }
}
