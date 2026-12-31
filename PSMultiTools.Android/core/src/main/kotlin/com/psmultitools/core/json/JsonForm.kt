package com.psmultitools.core.json

import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.UserException
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/**
 * Everything that a page of the editor shows.
 *
 * [text] is the plain text of the file. [problem] tells why it cannot be read. The rows show the last readable text then, and they cannot be changed.
 * [hasExtras] is true when the text has comments or a comma behind the last value, which are lost when it is saved. [title] has the name of the application and its id.
 * [isChanged] compares with the saved file. [hasUnsavedChanges] is also true for values that are typed only in part.
 */
class JsonFormState internal constructor(
    val hasFile: Boolean = false,
    val text: String = "",
    val groups: List<JsonRowGroup> = emptyList(),
    val issues: List<JsonIssue> = emptyList(),
    val problem: JsonProblem? = null,
    val hasExtras: Boolean = false,
    val title: String = "",
    val isChanged: Boolean = false,
    val canUndo: Boolean = false,
    val canRedo: Boolean = false,
) {
    val canEditRows: Boolean get() = hasFile && problem == null

    val hasUnsavedChanges: Boolean = isChanged || groups.any { group -> group.rows.any { it.isInvalid } }
}

/** What has to be told before a file is saved. */
sealed class JsonSaveCheck {
    /** Nothing is wrong. */
    data object Ready : JsonSaveCheck()

    /** The file cannot be saved now. [path] is the key of the row with the error, null when the error is in the text. */
    class Refused internal constructor(val title: String, val message: String, val path: String?) : JsonSaveCheck()

    /** The user has to agree first. [details] has one line for each value that looks wrong. */
    class Question internal constructor(val title: String, val message: String, val details: List<String>) : JsonSaveCheck()
}

/**
 * The editor for param.json and manifest.json: one row per value, or the plain text. The text is what gets saved.
 * A changed row replaces only its own part of the text, so everything the app does not know stays.
 *
 * Collect [state] and draw it. The rows have functions to change them. All functions belong on one thread and return at once.
 * [onError] gets the message when a change is not possible.
 */
class JsonForm(val type: JsonFileType, private val onError: (String) -> Unit = {}) {
    /** What the user has typed into one row. The file can have it in another form, for example 256 instead of 0x100. */
    private class Draft(val row: String, val length: Int) {
        val texts = HashMap<String, String>()
        var error: String? = null
    }

    private val history = TextHistory()
    private val current = MutableStateFlow(JsonFormState())
    private var file: JsonFile? = null
    private var hasFile = false
    private var text = ""
    private var problem: JsonProblem? = null
    private var savedText = ""
    private var savedData = ByteArray(0)
    private var isUnread = false
    private var draft: Draft? = null

    val state: StateFlow<JsonFormState> = current.asStateFlow()

    // Opening

    /** Shows the content of a file. Fails with a message when it is no text. A text with errors is shown, too, then the state has a problem and no rows with values. */
    fun open(data: ByteArray, name: String) = show(data, JsonFile.decode(data, name))

    /** Starts a new file. It counts as changed only after the user edited it. */
    fun create(template: JsonTemplate = type.templates[0]) = show(ByteArray(0), template.createText())

    /** Shows changes from an earlier run of the app again. [saved] is the content that the file had then, null for a new file. A [changed] text with an error has no rows with values. */
    fun restore(changed: String, saved: ByteArray?, name: String) {
        text = changed
        savedText = saved?.let { JsonFile.decode(it, name) }.orEmpty()
        savedData = saved ?: ByteArray(0)
        file = null
        draft = null
        hasFile = true
        history.clear()
        if (saved != null) history.add(savedText, changed, null)
        read()
    }

    /** Forgets the file. */
    fun close() {
        show(ByteArray(0), "")
        hasFile = false
        current.value = JsonFormState()
    }

    private fun show(data: ByteArray, content: String) {
        text = content
        savedText = content
        savedData = data
        file = null
        draft = null
        hasFile = true
        history.clear()
        read()
    }

    // Editing the text

    /** Takes over the text while the user types in it. Call [read] when the user stops, about 300 ms after the last letter. */
    fun typeText(newText: String) {
        if (!hasFile || newText == text) return
        history.add(text, newText, TextHistory.TYPING)
        text = newText
        isUnread = true
        val last = current.value
        current.value = JsonFormState(true, text, last.groups, last.issues, last.problem, last.hasExtras, last.title, text != savedText, history.canUndo, history.canRedo)
    }

    /** Reads the text again after it was typed. */
    fun read() {
        isUnread = false
        if (!hasFile) return
        val result = JsonFile.tryParse(text)
        problem = result.problem
        // While the user is typing the last valid state stays. A damaged file that was just opened has none.
        if (result.file != null) {
            file = result.file
            draft = null
        }
        refresh()
    }

    fun undo() = restore(history.undo(text))

    fun redo() = restore(history.redo(text))

    private fun restore(other: String?) {
        text = other ?: return
        read()
    }

    // Editing the values

    /** Adds a value that has no own row, for example of a newer firmware. Dots in the name separate groups. Returns an error text for the name, or null. */
    fun addValue(name: String, value: String): String? {
        val path = name.trim().split('.')
        if (path.any { it.isEmpty() }) return t("Enter a name such as newKey or group.newKey.")
        val node = try {
            JsonNode.parse(value)
        } catch (_: FormatException) {
            JsonValue.of(value)
        }
        change(null) { it.put(path, node) }
        return null
    }

    /** The group that shows a key, for example of a [JsonIssue]. */
    fun groupOf(path: String): JsonRowGroup? = current.value.groups.firstOrNull { group -> group.rows.any { it.keyName == path } }

    /** The number of the group that shows a value, and its row. A value in a group that the app does not know is a part of the row for the whole group. */
    fun placeOf(keyName: String): Pair<Int, JsonRow>? {
        val groups = current.value.groups
        fun find(fits: (JsonRow) -> Boolean) = groups.withIndex().firstNotNullOfOrNull { (i, group) -> group.rows.firstOrNull(fits)?.let { i to it } }
        return find { it.keyName == keyName } ?: find { keyName.startsWith(it.keyName + ".") }
    }

    /** Changes the file for a row, whose text stays as it was typed. The other rows are read again. Without a row all of them are read again. */
    internal fun change(row: JsonRow?, edit: (JsonGroup) -> Unit) {
        if (isUnread) read()
        val file = file ?: return
        if (problem != null) return
        if (draft?.row != row?.id) draft = null
        try {
            edit(file.root)
        } catch (error: UserException) {
            onError(error.message.orEmpty())
            // The tree may be changed in parts, the text is still complete.
            read()
            return
        }
        val changed = file.toText()
        history.add(text, changed, row?.id)
        text = changed
        refresh()
    }

    internal fun startOf(row: JsonRow): JsonNode = type.key(row.keyName)?.createStart() ?: JsonValue.of("")

    internal fun setText(row: JsonTextRow, typed: String) {
        val draft = draftOf(row) ?: return
        draft.texts[""] = typed
        draft.error = null
        val value = when (row.type) {
            JsonKeyType.Number -> JsonRules.parseNumber(typed)?.let { JsonValue.of(it) } ?: return refuse(draft, t("Enter a whole number."))
            JsonKeyType.Firmware -> JsonValue.of(JsonRules.toFirmware(typed) ?: typed.trim())
            // Some values are filled with blanks up to a fixed length. A new value keeps this length.
            else -> JsonValue.of(typed.padEnd(draft.length))
        }
        change(row) { it.put(row.path, value) }
    }

    internal fun setRaw(row: JsonRawRow, typed: String) {
        val draft = draftOf(row) ?: return
        draft.texts[""] = typed
        draft.error = null
        val value = try {
            JsonNode.parse(typed)
        } catch (_: FormatException) {
            return refuse(draft, t("Enter a JSON value: \"text\", 12, true, [ ... ] or { ... }."))
        }
        change(row) { it.put(row.path, value) }
    }

    internal fun setEntry(row: JsonRow, entry: String, typed: String, edit: (JsonGroup) -> Unit) {
        val draft = draftOf(row) ?: return
        draft.texts[entry] = typed
        change(row, edit)
    }

    internal fun setAge(row: JsonAgesRow, entry: JsonAgeEntry, typed: String) {
        val draft = draftOf(row) ?: return
        draft.texts[entry.country.code] = typed
        // Other entries can still have a wrong text.
        draft.error = row.entries.firstNotNullOfOrNull { JsonRules.age(draft.texts[it.country.code] ?: it.text) }
        val age = JsonRules.parseNumber(typed)
        if (JsonRules.age(typed) != null || age == null) return refresh()
        change(row) { it.put(row.path + entry.country.code, JsonValue.of(age)) }
    }

    /** The entries of a list, or a clear message when the file has something else in this place. */
    internal fun listAt(root: JsonGroup, path: List<String>): MutableList<JsonNode> = (root.find(path) as? JsonList ?: throw JsonGroup.holdsSingleValue(path)).items

    /** The typed texts of a row, null while the rows cannot be changed. */
    private fun draftOf(row: JsonRow): Draft? {
        if (isUnread) read()
        val file = file
        if (file == null || problem != null) return null
        return draft?.takeIf { it.row == row.id } ?: Draft(row.id, file.root.text(row.path).let { if (it.endsWith(' ')) it.length else 0 }).also { draft = it }
    }

    private fun refuse(draft: Draft, message: String) {
        draft.error = message
        refresh()
    }

    // Saving

    /** Tells what speaks against saving. Texts with errors are not saved, values that look wrong need a confirmation. */
    fun checkBeforeSaving(): JsonSaveCheck {
        if (isUnread) read()
        val state = current.value
        state.problem?.let { return JsonSaveCheck.Refused(t("The text has an error"), t("{0} The console would not be able to read the file.", it), null) }
        state.groups.firstNotNullOfOrNull { group -> group.rows.firstOrNull { it.isInvalid } }
            ?.let { return JsonSaveCheck.Refused(t("A value is not complete"), t("Correct \"{0}\" first.", it.label), it.keyName) }
        return if (state.issues.isEmpty()) JsonSaveCheck.Ready
        else JsonSaveCheck.Question(t("Save with warnings"), t("These values look wrong. The console may ignore the file."), state.issues.map { it.text })
    }

    /** The bytes to save. Comments are no valid JSON, so they are left out and also disappear from the page. */
    fun toBytes(): ByteArray {
        if (isUnread) read()
        val file = file
        if (file != null && file.hasExtras && problem == null) {
            val clean = file.toText()
            history.add(text, clean, null)
            text = clean
            read()
        }
        return text.toByteArray()
    }

    /** Call it with the result of [toBytes] after the file was written. */
    fun markSaved(data: ByteArray) {
        savedData = data
        savedText = String(data, Charsets.UTF_8)
        refresh()
    }

    /** False when another program changed the file since it was opened or saved here, or created it where a new one belongs. [present] is its content now. */
    fun isUntouched(present: ByteArray): Boolean = present.contentEquals(savedData)

    /** The line below the title. [place] is where the file is stored, null for a new one. */
    fun placeText(place: String?, isReadOnly: Boolean = false): String = (place ?: t("New {0}, not saved yet", type.fileName)) +
        (if (isReadOnly) " (${t("read-only")})" else "") + (if (place != null && current.value.isChanged) " (${t("changed")})" else "")

    // Showing

    private fun refresh() {
        val file = file
        // Nothing was readable yet, so all rows are empty.
        val root = file?.root ?: JsonGroup()
        val known = current.value.groups.flatMap { it.rows }.associateBy { it.id }
        fun reuse(row: JsonRow): JsonRow = known[row.id].takeIf { it == row } ?: row
        val groups = type.groups.map { group -> JsonRowGroup(group.name, group.keys.map { reuse(rowOf(it, root)) }, isOthers = false) } +
            JsonRowGroup(t("Other values"), type.findUnknown(root).map { reuse(rawRowOf(it, root)) }, isOthers = true)
        val issues = if (file == null || problem != null) emptyList() else type.check(root)
        current.value = JsonFormState(true, text, groups, issues, problem, file?.hasExtras == true, titleOf(root), text != savedText, history.canUndo, history.canRedo)
    }

    private fun titleOf(root: JsonGroup): String {
        val title = if (type === JsonFileType.param) root.text("localizedParameters", root.text("localizedParameters", JsonRegions.DEFAULT_LANGUAGE), JsonRegions.TITLE_NAME)
        else root.text("applicationName")
        return listOf(title.trim(), root.text("titleId").trim()).filter { it.isNotEmpty() }.joinToString("  ")
    }

    private fun typedIn(path: List<String>): Draft? = draft?.takeIf { it.row == JsonRow.idOf(path) }

    private fun rawRowOf(path: List<String>, root: JsonGroup): JsonRow {
        val typed = typedIn(path)
        val info = JsonRowInfo(path, path.joinToString("."), null, true, typed?.error, typed?.error != null)
        return JsonRawRow(this, info, typed?.texts?.get("") ?: root.find(path)?.toReadableText().orEmpty())
    }

    private fun rowOf(key: JsonKey, root: JsonGroup): JsonRow {
        val value = root.find(key.parts)
        val typed = typedIn(key.parts)
        // These rows show the problems next to their entries.
        val hasOwnErrors = key.type == JsonKeyType.List && value is JsonList || key.type == JsonKeyType.Ages && value is JsonGroup
        val error = if (value == null || hasOwnErrors) null else typed?.error ?: key.problemOf(value)
        val info = JsonRowInfo(key.parts, key.label, key.help, value != null, error, value != null && typed?.error != null)
        val texts = typed?.texts.orEmpty()
        return when (key.type) {
            JsonKeyType.Text, JsonKeyType.Number, JsonKeyType.Firmware -> JsonTextRow(this, info, key.type, texts[""] ?: value?.asText.orEmpty().trimEnd(), meaningOf(key, value))
            JsonKeyType.Choice -> {
                val selected = value?.let { key.choiceOf(it) ?: JsonChoice((it as? JsonValue)?.json.orEmpty(), UNKNOWN) }
                JsonChoiceRow(this, info, if (selected == null || selected in key.choices) key.choices else key.choices + selected, selected)
            }
            JsonKeyType.Switch -> JsonSwitchRow(this, info, (value as? JsonValue)?.isOn == true)
            JsonKeyType.List -> JsonListRow(this, info, key, (value as? JsonList)?.items.orEmpty().mapIndexed { i, item ->
                val text = texts[i.toString()] ?: item.asText.trim()
                JsonListEntry(i, text, if (text.isBlank()) null else key.problemOf(text.trim()))
            })
            JsonKeyType.Intents -> JsonIntentsRow(this, info, key, (value as? JsonList)?.items.orEmpty().mapIndexed { i, item ->
                val kind = (item as? JsonGroup)?.get(JsonIntentsRow.NAME) as? JsonValue
                val selected = key.choiceOf(kind) ?: JsonChoice(kind?.json ?: "\"\"", kind?.asText.orEmpty())
                JsonIntentEntry(i, if (selected in key.choices) key.choices else key.choices + selected, selected)
            })
            JsonKeyType.Languages -> languagesRowOf(info, value as? JsonGroup ?: JsonGroup(), texts)
            JsonKeyType.Ages -> agesRowOf(info, value as? JsonGroup ?: JsonGroup(), texts)
        }
    }

    private fun languagesRowOf(info: JsonRowInfo, titles: JsonGroup, texts: Map<String, String>): JsonRow {
        val entries = titles.entries.mapNotNull { (code, entry) -> (entry as? JsonGroup)?.let { JsonTitleEntry(JsonRegions.language(code), texts[code] ?: it.text(JsonRegions.TITLE_NAME)) } }
        val used = entries.map { it.language }
        val wanted = titles.text(JsonRegions.DEFAULT_LANGUAGE)
        val languages = if (wanted.isEmpty() || used.any { it.code == wanted }) used else used + JsonRegions.language(wanted)
        return JsonLanguagesRow(this, info, entries, languages, languages.firstOrNull { it.code == wanted }, sorted(JsonRegions.languages.filter { it !in used }))
    }

    private fun agesRowOf(info: JsonRowInfo, ages: JsonGroup, texts: Map<String, String>): JsonRow {
        val used = ages.names.map { JsonRegions.country(it) }
        // The value for all other countries comes first, because most files have only this one.
        val entries = (used.filter { it == JsonRegions.otherCountries } + sorted(used.filter { it != JsonRegions.otherCountries })).map { country ->
            val text = texts[country.code] ?: ages.text(country.code)
            JsonAgeEntry(country, text, JsonRules.age(text))
        }
        return JsonAgesRow(this, info, entries, sorted((listOf(JsonRegions.otherCountries) + JsonRegions.countries).filter { it !in used }))
    }

    private fun sorted(regions: List<JsonRegion>): List<JsonRegion> = regions.sortedWith(compareBy(Texts.collator()) { it.name })

    private fun meaningOf(key: JsonKey, value: JsonNode?): String {
        val number = (value as? JsonValue)?.asNumber ?: 0
        return when {
            key.type == JsonKeyType.Firmware -> JsonRules.firmwareText(value?.asText.orEmpty()).let { if (it.isEmpty()) "" else t("Firmware {0}", it) }
            key.path.startsWith("attribute") && number > 9 -> "0x" + number.toString(16).uppercase()
            key.path.startsWith("kernel.") && number > 1023 -> ByteSize.format(number)
            else -> ""
        }
    }

    private companion object {
        val UNKNOWN = mark("Unknown")
    }
}
