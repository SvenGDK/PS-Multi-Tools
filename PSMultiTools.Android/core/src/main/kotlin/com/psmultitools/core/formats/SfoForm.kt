package com.psmultitools.core.formats

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.parseHex
import com.psmultitools.core.io.toHex
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/**
 * Everything that a page of the editor shows.
 *
 * [groups] are the cards of the form for [console]. [languages] are the titles in other languages, [missingLanguages] those that can be added.
 * [table] has all parameters of the file, [editor] is open for one of them or for a new one.
 */
class SfoFormState internal constructor(
    val hasFile: Boolean = false,
    val console: ConsoleId = ConsoleId.PS4,
    val groups: List<SfoRowGroup> = emptyList(),
    val languages: List<SfoTextRow> = emptyList(),
    val missingLanguages: List<SfoLanguage> = emptyList(),
    val table: List<SfoTableRow> = emptyList(),
    val editor: SfoEntryEditor? = null,
    val isChanged: Boolean = false,
    val canUndo: Boolean = false,
    val canRedo: Boolean = false,
)

/** Why a file is not saved. [key] is the first parameter with an error. [isInEditor] is true when the open editor of the table shows the reason. */
class SfoSaveProblem internal constructor(val title: String, val message: String, val key: String?, val isInEditor: Boolean)

/**
 * Creates and edits PARAM.SFO files of PS3, PS4, PSP and PS Vita: a form with the known values and a table with everything.
 *
 * Collect [state] and draw it. The rows have functions to change them. All functions belong on one thread and return at once.
 */
class SfoForm {
    /** What the user has typed. The file can have it in another form, for example 256 instead of 0x100, or not at all when it is wrong. */
    private class Draft(val text: String, val error: String?)

    private class Step(val file: SfoFile, val owner: String?)

    private val current = MutableStateFlow(SfoFormState())
    private val drafts = HashMap<String, Draft>()
    private val done = ArrayDeque<Step>()
    private val undone = ArrayDeque<Step>()
    private var hasFile = false
    private var console = ConsoleId.PS4
    private var editor: SfoEntryEditor? = null

    /** The content that was opened or saved. A new file was never saved. */
    private var savedData: ByteArray? = null

    /** The file with all changes. Use the functions of this class to change it. */
    var file = SfoFile()
        private set

    val state: StateFlow<SfoFormState> = current.asStateFlow()

    /** Name for a new file. The consoles write it in different ways. */
    val fileName: String get() = if (console == ConsoleId.PS4 || console == ConsoleId.Vita) "param.sfo" else "PARAM.SFO"

    // Opening

    /** Shows a file. */
    fun open(sfo: SfoFile) = show(sfo, sfo.toBytes())

    /** Starts a new file with the values of a preset, or with a copy of the ones in a package. It counts as changed until it is saved. */
    fun create(sfo: SfoFile) = show(sfo.copy(), null)

    /** Shows a file with changes that were not saved. [saved] is its content without them, null for a new file. */
    fun restore(sfo: SfoFile, saved: ByteArray?) = show(sfo, saved)

    /** Forgets the file. */
    fun close() {
        show(SfoFile(), null)
        hasFile = false
        current.value = SfoFormState(console = console)
    }

    private fun show(sfo: SfoFile, data: ByteArray?) {
        file = sfo
        savedData = data
        hasFile = true
        console = sfo.console ?: console
        editor = null
        drafts.clear()
        done.clear()
        undone.clear()
        current.value = SfoFormState()
        refresh()
    }

    /** Chooses whose parameters the form shows. It is found out from the file, but unusual files need help. */
    fun showConsole(console: ConsoleId) {
        this.console = console
        if (hasFile) refresh() else current.value = SfoFormState(console = console)
    }

    // Editing the form

    internal fun setText(info: SfoKeyInfo, text: String) {
        if (isNothing(info, text)) return
        val isNew = file.find(info.key) == null
        // New parameters get the size and type that the consoles expect.
        change(info.key, text) { it.set(info.key, withLineFeeds(text), if (isNew) info.maxLength else null, if (isNew) info.type else null) }
    }

    internal fun setNumber(info: SfoKeyInfo, text: String) {
        if (isNothing(info, text)) return
        val number = parseNumber(text) ?: return refuse(info.key, text, t("Enter a number, for example 256 or 0x100."))
        change(info.key, text) { it.set(info.key, number) }
    }

    internal fun setVersion(info: SfoKeyInfo, text: String) {
        if (isNothing(info, text)) return
        val number = SfoKeys.parseVersion(text) ?: return refuse(info.key, text, t("Enter a version such as 5.05 or its hexadecimal form 05050000."))
        change(info.key, text) { it.set(info.key, number) }
    }

    internal fun setFlags(info: SfoKeyInfo, text: String) {
        if (isNothing(info, text)) return
        val number = parseNumber(text) ?: return refuse(info.key, text, t("Enter a number such as 0x20."))
        change(info.key, text) { it.set(info.key, number) }
    }

    internal fun setFlag(info: SfoKeyInfo, flag: SfoFlag, isOn: Boolean) {
        val value = file.number(info.key) ?: 0
        change(info.key, null, isTyping = false) { it.set(info.key, if (isOn) value or flag.mask or flag.needs else value and flag.mask.inv()) }
    }

    internal fun choose(info: SfoKeyInfo, value: String) {
        val isNew = file.find(info.key) == null
        change(info.key, null, isTyping = false) { if (info.type == SfoType.Number) it.set(info.key, value.toLong()) else it.set(info.key, value, if (isNew) info.maxLength else null) }
    }

    internal fun remove(key: String) {
        if (file.find(key) == null) return
        note(null)
        if (editor?.oldKey == key) editor = null
        drafts.remove(key)
        val wasRemoved = file.remove(key)
        check(wasRemoved)
        refresh()
    }

    /** Adds a title with the text of the main one. */
    fun addLanguage(language: SfoLanguage) {
        if (!hasFile || file.find(language.key) != null) return
        val info = SfoKeys.find(language.key, console) ?: return
        note(null)
        file.set(language.key, file.text(if (language.key.startsWith("STITLE")) "STITLE" else "TITLE"), info.maxLength)
        refresh()
    }

    /** True for an empty text of a parameter that the file does not have. It adds nothing. */
    private fun isNothing(info: SfoKeyInfo, text: String): Boolean {
        if (text.isNotEmpty() || file.find(info.key) != null) return false
        drafts.remove(info.key)
        refresh()
        return true
    }

    /** Changes one parameter. A value that does not fit stays in the row with an error, the file keeps the old one. */
    private fun change(key: String, typed: String?, isTyping: Boolean = true, edit: (SfoFile) -> Unit) {
        if (!hasFile) return
        val next = file.copy()
        try {
            edit(next)
        } catch (error: UserException) {
            return refuse(key, typed ?: file.text(key), error.message.orEmpty())
        }
        note(if (isTyping) key else null)
        file = next
        if (typed == null) drafts.remove(key) else drafts[key] = Draft(typed, null)
        if (editor?.oldKey == key) editor = editorFor(key)
        refresh()
    }

    private fun refuse(key: String, typed: String, message: String) {
        drafts[key] = Draft(typed, message)
        refresh()
    }

    // Undo

    /** Keeps the file as it is now. Changes of the same [owner] that follow each other are one step. */
    private fun note(owner: String?) {
        if (owner == null || undone.isNotEmpty() || done.lastOrNull()?.owner != owner) done.addLast(Step(file.copy(), owner))
        undone.clear()
        if (done.size > MOST_STEPS) done.removeFirst()
    }

    fun undo() = restore(done, undone)

    fun redo() = restore(undone, done)

    private fun restore(from: ArrayDeque<Step>, to: ArrayDeque<Step>) {
        val step = from.removeLastOrNull() ?: return
        to.addLast(Step(file, null))
        file = step.file
        drafts.clear()
        editor = editor?.oldKey?.let { editorFor(it) }
        refresh()
    }

    // Editing the table

    /** Opens the editor for a parameter of the table. */
    fun select(key: String) {
        editor = editorFor(key)
        refresh()
    }

    /** Opens the editor for a new parameter. */
    fun startNew() {
        if (!hasFile) return
        editor = SfoEntryEditor.of(this, null)
        refresh()
    }

    fun closeEditor() {
        editor = null
        refresh()
    }

    private fun editorFor(key: String): SfoEntryEditor? = file.find(key)?.let { SfoEntryEditor.of(this, it) }

    internal fun show(editor: SfoEntryEditor) {
        this.editor = editor
        refresh()
    }

    /** Takes over a change from the editor of the table, all of it or nothing. */
    internal fun apply(oldKey: String?, key: String, edit: (SfoFile) -> Unit) {
        val next = file.copy()
        edit(next)
        note(null)
        file = next
        drafts.remove(key)
        if (oldKey != null) drafts.remove(oldKey)
        editor = editorFor(key)
        refresh()
    }

    // Saving

    /**
     * Tells why the file cannot be saved now, null when it can. A value in the open editor counts as well when the user sees it, also when the button to apply it was not pressed.
     */
    fun checkBeforeSaving(isTableShown: Boolean = false): SfoSaveProblem? {
        val open = editor
        if (isTableShown && open != null && open.isDirty && !open.apply()) return SfoSaveProblem(open.heading, editor?.error.orEmpty(), open.oldKey, isInEditor = true)
        val state = current.value
        val wrong = (state.groups.flatMap { it.rows } + state.languages).filter { it.error != null }
        if (wrong.isEmpty()) return null
        return SfoSaveProblem(t("Check the marked fields"), t("These values were not applied: {0}. Correct them, then save again.", Texts.listOf(wrong.map { it.label })), wrong[0].key, isInEditor = false)
    }

    fun toBytes(): ByteArray = file.toBytes()

    /** Call it with the result of [toBytes] after the file was written. */
    fun markSaved(data: ByteArray) {
        savedData = data
        refresh()
    }

    // Showing

    private fun refresh() {
        val before = current.value
        val known = (before.groups.flatMap { it.rows } + before.languages).associateBy { it.key }
        fun reuse(row: SfoRow): SfoRow = known[row.key].takeIf { it == row } ?: row
        fun rowOf(info: SfoKeyInfo) = reuse(rowOf(info, known[info.key]))

        val keys = SfoKeys.of(console).filter { it.display != SfoDisplay.Data && (!it.isRare || file.find(it.key) != null) }
        val groups = ArrayList<SfoRowGroup>()
        groups += SfoRowGroup(t("General"), keys.filter { it.display != SfoDisplay.Flags && it.display != SfoDisplay.LongText }.map { rowOf(it) })
        keys.filter { it.display == SfoDisplay.LongText }.takeIf { it.isNotEmpty() }?.let { texts -> groups += SfoRowGroup(t("Texts"), texts.map { rowOf(it) }) }
        keys.filter { it.display == SfoDisplay.Flags }.forEach { groups += SfoRowGroup(it.label, listOf(rowOf(it))) }

        val titles = file.entries.filter { !it.isNumber && SfoKeys.languageOf(it.key) != null }.mapNotNull { SfoKeys.find(it.key, console) }.map { reuse(textRowOf(it, known[it.key])) as SfoTextRow }
        // A value with an error blocks saving, so it must not belong to a row that is gone.
        drafts.keys.retainAll((groups.flatMap { it.rows } + titles).mapTo(HashSet()) { it.key })
        val isChanged = hasFile && savedData?.contentEquals(file.toBytes()) != true
        current.value = SfoFormState(hasFile, console, groups, titles, missingLanguages(), file.entries.map { tableRowOf(it) }, editor, isChanged, done.isNotEmpty(), undone.isNotEmpty())
    }

    private fun missingLanguages(): List<SfoLanguage> {
        val titles = SfoKeys.titleLanguages(console).map { SfoLanguage(it.value, it, isShort = false) }
        val shortTitles = if (console == ConsoleId.Vita) SfoKeys.titleLanguages(console, "STITLE").map { SfoLanguage(it.value, it, isShort = true) } else emptyList()
        return (titles + shortTitles).filter { file.find(it.key) == null }
    }

    private fun rowOf(info: SfoKeyInfo, before: SfoRow?): SfoRow {
        val entry = file.find(info.key)
        // A file can store a known key in another form. Then it is edited as text.
        if (entry != null && entry.isNumber != (info.type == SfoType.Number)) return textRowOf(info, before, isOtherForm = true)
        val draft = drafts[info.key]
        val isSet = entry != null
        val error = draft?.error
        val hint = if (error == null) SfoChecks.check(file, info.key) else null
        return when (info.display) {
            SfoDisplay.Number -> SfoNumberRow(this, info, isSet, error, hint, draft?.text ?: entry?.text.orEmpty())
            SfoDisplay.Version -> SfoVersionRow(this, info, isSet, error, hint, draft?.text ?: entry?.number?.let { hex(it) }.orEmpty())
            SfoDisplay.Choice -> {
                val known = info.choices.map { SfoOption(it.value, it, hasCode = info.type == SfoType.Text) }
                val selected = entry?.let { present -> known.firstOrNull { it.value == present.text } ?: SfoOption(present.text, null, hasCode = false) }
                SfoChoiceRow(this, info, isSet, error, hint, if (selected == null || !selected.isUnknown) known else listOf(selected) + known, selected)
            }
            SfoDisplay.Flags -> {
                val value = entry?.number ?: 0
                val switches = SfoKeys.flagsOf(info.key, console, file.text("CATEGORY")).map { SfoSwitch(it, value and it.mask != 0L) }
                SfoFlagsRow(this, info, isSet, error, hint, switches, draft?.text ?: "0x${hex(value)}")
            }
            else -> textRowOf(info, before)
        }
    }

    private fun textRowOf(info: SfoKeyInfo, before: SfoRow?, isOtherForm: Boolean = false): SfoRow {
        val entry = file.find(info.key)
        val draft = drafts[info.key]
        val text = draft?.text ?: entry?.text.orEmpty()
        val zero = if (isOtherForm || info.type == SfoType.Text) 1 else 0
        val size = "${text.toByteArray().size} / ${(entry?.maxLength ?: info.maxLength) - zero}"
        // A field that had several lines keeps its height while the user types.
        val isMultiline = !isOtherForm && info.display == SfoDisplay.LongText || info.key.startsWith("STITLE") || '\n' in text || (before as? SfoTextRow)?.isMultiline == true
        return SfoTextRow(this, info, entry != null, draft?.error, if (draft?.error == null) SfoChecks.check(file, info.key) else null, text, size, isMultiline)
    }

    private fun tableRowOf(entry: SfoEntry): SfoTableRow {
        val value = when {
            entry.isNumber -> "${entry.number} (0x${entry.number.toString(16).uppercase()})"
            entry.isData -> entry.data.let { it.copyOf(minOf(it.size, 40)) }.toHex()
            else -> withLineFeeds(entry.text).replace('\n', ' ')
        }
        val kind = if (entry.isNumber) SfoKind.Number else if (entry.isData) SfoKind.Data else SfoKind.Text
        return SfoTableRow(entry.key, value, SfoKeys.find(entry.key, console)?.label.orEmpty(), kind.label, "${entry.length} / ${entry.maxLength}")
    }

    private fun hex(value: Long): String = value.toString(16).uppercase().padStart(8, '0')

    companion object {
        private const val MOST_STEPS = 300
        private val places = listOf("PS3_GAME", "PSP_GAME", "sce_sys")

        /** The PARAM.SFO of a folder with a game. */
        fun findIn(folder: StorageFolder): StorageFile =
            places.firstNotNullOfOrNull { (folder.find(it) as? StorageFolder)?.find("PARAM.SFO") as? StorageFile } ?: folder.find("PARAM.SFO") as? StorageFile
                ?: throw UserException(t("{0} contains no PARAM.SFO.", folder.name))

        /** A whole number, decimal or hexadecimal with 0x in front. */
        internal fun parseNumber(text: String): Long? {
            val digits = text.trim()
            if (!digits.startsWith("0x", ignoreCase = true)) return if (digits.all { it in "+-" || it in '0'..'9' }) digits.toLongOrNull() else null
            val hex = digits.substring(2)
            return if (hex.all { it in '0'..'9' || it in 'a'..'f' || it in 'A'..'F' }) hex.toULongOrNull(16)?.toLong() else null
        }

        /** The consoles know only one kind of line end. */
        internal fun withLineFeeds(text: String): String = text.replace("\r\n", "\n").replace('\r', '\n').replace('\u000C', '\n').replace('\u0085', '\n').replace('\u2028', '\n').replace('\u2029', '\n')
    }
}

/**
 * Edits name, type, value and field size of one parameter of the table, or adds a new one. Every change of the input gives a new object in the state of the form.
 *
 * [size] is the field size in bytes, null for the usual one. Numbers have none. [error] tells why the input was not applied.
 */
class SfoEntryEditor private constructor(
    private val form: SfoForm,
    internal val oldKey: String?,
    private val original: Input,
    private val input: Input,
    val error: String?,
) {
    private data class Input(val key: String, val kind: SfoKind, val value: String, val size: Int?)

    val key: String get() = input.key

    val kind: SfoKind get() = input.kind

    val value: String get() = input.value

    val size: Int? get() = input.size

    val isNew: Boolean get() = oldKey == null

    /** True when something was entered that is not in the file yet. */
    val isDirty: Boolean get() = input != original

    val hasSize: Boolean get() = kind != SfoKind.Number

    val heading: String get() = if (isNew) t("New parameter") else t("Parameter")

    val applyLabel: String get() = if (isNew) t("Add") else t("Apply")

    val valueLabel: String get() = if (kind == SfoKind.Number) t("Value (decimal or 0x...)") else if (kind == SfoKind.Data) t("Bytes (hexadecimal)") else t("Value")

    /** Known parameters of the console that the file does not have, in alphabetical order. */
    val knownKeys: List<String> get() = SfoKeys.of(form.state.value.console).map { it.key }.filter { form.file.find(it) == null }.sorted()

    /** What the parameter is for, "" when it is not known. */
    val description: String get() = known(key)?.label.orEmpty()

    /** A number in words, "" for other values. */
    val meaning: String
        get() {
            val number = SfoForm.parseNumber(value).takeIf { kind == SfoKind.Number } ?: return ""
            if (number !in 0..0xFFFFFFFFL) return ""
            val sample = form.file.copy()
            try {
                sample.set(key.trim(), number)
            } catch (_: UserException) {
                return ""
            }
            val text = sample.find(key.trim())?.let { SfoKeys.describe(it, sample) }.orEmpty()
            val other = if (value.trim().startsWith("0x", ignoreCase = true)) number.toString() else "0x" + number.toString(16).uppercase()
            return if (text == number.toString()) other else Texts.titled(other, text)
        }

    /** A known name of a new parameter brings its type and size with it. */
    fun setKey(key: String) {
        val known = known(key)
        if (!isNew || known == null) return show(input.copy(key = key))
        val kind = if (known.type == SfoType.Number) SfoKind.Number else if (known.display == SfoDisplay.Data) SfoKind.Data else if (known.type == SfoType.Text) SfoKind.Text else SfoKind.TextUnterminated
        show(Input(key, kind, if (kind == SfoKind.Number) value.ifEmpty { "0" } else value, known.maxLength))
    }

    /** A number has a field of 4 bytes, which is too small for a text. So a text starts with the usual size. */
    fun setKind(kind: SfoKind) = show(input.copy(kind = kind, size = if (this.kind == SfoKind.Number && kind != SfoKind.Number) SfoKeys.usualLength(key.trim(), form.state.value.console) else size))

    fun setValue(value: String) = show(input.copy(value = value))

    fun setSize(size: Int?) = show(input.copy(size = size))

    /** Changes the file. Returns false and shows the reason when the input is wrong. */
    fun apply(): Boolean {
        val name = key.trim()
        try {
            if (name.isEmpty()) throw UserException(t("Enter the name of the parameter."))
            if (isNew && form.file.find(name) != null) throw UserException(t("{0} already exists.", name))
            form.apply(oldKey, name) { file ->
                if (oldKey != null && name != oldKey) file.rename(oldKey, name)
                val bytes = size?.coerceIn(1, MOST_BYTES)
                when (kind) {
                    SfoKind.Number -> file.set(name, SfoForm.parseNumber(value) ?: throw UserException(t("Enter a number, for example 256 or 0x100.")))
                    SfoKind.Data -> file.setData(name, bytesOf(value), bytes)
                    SfoKind.Text -> file.set(name, SfoForm.withLineFeeds(value), bytes, SfoType.Text)
                    SfoKind.TextUnterminated -> file.set(name, SfoForm.withLineFeeds(value), bytes, SfoType.TextUnterminated)
                }
            }
        } catch (error: UserException) {
            form.show(SfoEntryEditor(form, oldKey, original, input, error.message))
            return false
        }
        return true
    }

    /** Removes the parameter from the file. */
    fun remove() {
        if (oldKey != null) form.remove(oldKey)
    }

    private fun known(key: String): SfoKeyInfo? = SfoKeys.find(key.trim(), form.state.value.console)

    private fun show(input: Input) = form.show(SfoEntryEditor(form, oldKey, original, input, null))

    private fun bytesOf(text: String): ByteArray = parseHex(text.filterNot { it.isWhitespace() }) ?: throw UserException(t("Enter pairs of hexadecimal digits, for example 01 A0 FF."))

    internal companion object {
        private const val MOST_BYTES = 1 shl 20

        fun of(form: SfoForm, entry: SfoEntry?): SfoEntryEditor {
            val kind = when {
                entry == null -> SfoKind.Text
                entry.isNumber -> SfoKind.Number
                entry.isData -> SfoKind.Data
                entry.type == SfoType.Text -> SfoKind.Text
                else -> SfoKind.TextUnterminated
            }
            val value = if (entry == null) "" else if (entry.isData) entry.data.joinToString(" ") { byteArrayOf(it).toHex() } else entry.text
            val input = Input(entry?.key.orEmpty(), kind, value, entry?.maxLength)
            return SfoEntryEditor(form, entry?.key, input, input, null)
        }
    }
}
