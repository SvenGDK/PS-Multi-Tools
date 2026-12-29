package com.psmultitools.app.tools.editors

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.mutableStateSetOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.core.net.toUri
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.ResultAction
import com.psmultitools.app.shell.DialogChoice
import com.psmultitools.app.storage.Documents
import com.psmultitools.app.storage.FileActions
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ConsoleInfo
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.*
import com.psmultitools.app.ui.MenuChoice
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.formats.SfoChoiceRow
import com.psmultitools.core.formats.SfoEntryEditor
import com.psmultitools.core.formats.SfoFile
import com.psmultitools.core.formats.SfoFlagsRow
import com.psmultitools.core.formats.SfoForm
import com.psmultitools.core.formats.SfoKind
import com.psmultitools.core.formats.SfoNumberRow
import com.psmultitools.core.formats.SfoPreset
import com.psmultitools.core.formats.SfoPresets
import com.psmultitools.core.formats.SfoRow
import com.psmultitools.core.formats.SfoRowGroup
import com.psmultitools.core.formats.SfoTableRow
import com.psmultitools.core.formats.SfoTextRow
import com.psmultitools.core.formats.SfoVersionRow
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import kotlinx.coroutines.delay

/** Creates and edits PARAM.SFO files of PS3, PS4, PSP and PS Vita: a form with the known values and a list with everything. */
class SfoEditorTool(info: ToolInfo) : Tool(info) {
    private val form = SfoForm()
    private val drafts = DraftStore(info.id)

    /** The state of the form. It is copied at once after every change, so the input fields never show an older text. */
    private var state by mutableStateOf(form.state.value)

    /** The opened file, null for a new one. */
    private var file by mutableStateOf<StorageFile?>(null)

    /** The file as it was opened or saved, null for a new one. */
    private var original: ByteArray? = null
    private var isListShown by mutableStateOf(false)

    /** Parameters that the file does not have, but whose fields are open. */
    private val opened = mutableStateSetOf<String>()

    /** The parameter whose field was just opened. It gets the keyboard once. */
    private var newest: String? = null
    private var list = LazyListState()

    /** The parameter with a wrong value that the page scrolls to. */
    private var wrong by mutableStateOf<String?>(null)

    init {
        restore()
    }

    override fun open(files: List<StorageEntry>) {
        files.firstOrNull()?.let { launch { open(it) } }
    }

    override fun onHidden() = keepDraft()

    private fun keepDraft() {
        val address = file?.let { Documents.addressOf(it) }?.toString()
        drafts.write(if (state.isChanged) Draft(Draft.encode(form.toBytes()), original?.let(Draft::encode), file?.name.orEmpty(), address) else null)
    }

    /** Shows the changes that were not saved when Android ended the app. */
    private fun restore() {
        val draft = drafts.read() ?: return
        val sfo = Draft.decode(draft.content)?.let { SfoFile.tryParse(it) } ?: return
        original = draft.original?.let(Draft::decode)
        file = draft.address?.let { runCatching { Documents.file(AppHost.context, it.toUri()) }.getOrNull() }
        edit { form.restore(sfo, original) }
    }

    private fun edit(change: () -> Unit) {
        change()
        state = form.state.value
    }

    private fun show(sfo: SfoFile, source: StorageFile?) {
        file = source
        original = if (source == null) null else sfo.toBytes()
        opened.clear()
        isListShown = false
        list = LazyListState()
        result = null
        edit { if (source == null) form.create(sfo) else form.open(sfo) }
    }

    /** Opens a PARAM.SFO, or the one of a folder with a game. */
    private suspend fun open(entry: StorageEntry) {
        if (!mayLeave()) return
        val (source, sfo) = load(t("Reading the file")) {
            val found = if (entry is StorageFolder) SfoForm.findIn(entry) else entry as StorageFile
            found to SfoFile.load(found)
        } ?: return
        show(sfo, source)
    }

    private fun chooseFile() = launch { AppHost.pickers.file()?.let { open(it) } }

    private fun chooseFolder() = launch { AppHost.pickers.folder()?.let { open(it) } }

    private fun create(preset: SfoPreset) = show(preset.create(), null)

    private fun leave() = launch {
        if (!mayLeave()) return@launch
        file = null
        result = null
        edit { form.close() }
    }

    /** Asks before changes are lost. */
    private suspend fun mayLeave(): Boolean = !state.hasFile || !state.isChanged ||
        AppHost.dialogs.confirm(t("Unsaved changes"), file?.let { t("The changes to {0} are not saved.", it.name) } ?: t("The changes to the new file are not saved."), t("Discard changes"), isDangerous = true)

    private fun save(asksForPlace: Boolean = false): Unit = launch {
        form.checkBeforeSaving()?.let { problem ->
            isListShown = false
            wrong = null
            AppHost.dialogs.message(problem.title, problem.message)
            // The languages stand below the groups.
            val group = state.groups.indexOfFirst { group -> group.rows.any { it.key == problem.key } }.takeIf { it >= 0 } ?: state.groups.size
            list.scrollToItem(if (list.layoutInfo.totalItemsCount > group + 2) group + 1 else 0)
            wrong = problem.key
            return@launch
        }
        val present = file.takeUnless { asksForPlace }
        val target = present ?: AppHost.pickers.newFile(file?.name ?: form.fileName) ?: return@launch
        val data = form.toBytes()
        if (load(t("Saving {0}", target.name)) { target.replace(data) } == null) {
            // Files that other apps hand over are often read-only.
            if (present != null) result = result?.withAction(ResultAction(t("Save as"), { AppIcons.FileOutput }) { save(asksForPlace = true) })
            list.scrollToItem(0)
            return@launch
        }
        file = target
        original = data
        edit { form.markSaved(data) }
        drafts.write(null)
        AppHost.toast(t("{0} was saved.", target.name), t(mark("button", "Share"))) { FileActions.share(listOf(target)) }
    }

    private fun addLanguage() = launch {
        val languages = state.missingLanguages.map { DialogChoice(it, it.label) }
        AppHost.dialogs.choose(t("Add language"), languages)?.let { edit { form.addLanguage(it) } }
    }

    private fun isOpen(row: SfoRow): Boolean = row.isSet || row.error != null || row.key in opened

    /** Opens the field of a parameter that the file does not have. The file gets it with the first letter. */
    private fun add(row: SfoRow) {
        newest = row.key
        opened += row.key
    }

    private fun remove(row: SfoRow) {
        opened -= row.key
        edit(row::remove)
    }

    @Composable
    override fun Page() {
        val columns = when {
            LocalPageWidth.current >= 1000.dp -> 3
            LocalPageWidth.current >= WidePage -> 2
            else -> 1
        }
        EditorPage(
            this,
            state.hasFile,
            state.canUndo,
            state.canRedo,
            state.isChanged,
            { edit(form::undo) },
            { edit(form::redo) },
            { save() },
            menu = { close ->
                MenuItem(t("Save as"), AppIcons.FileOutput) { close(); save(asksForPlace = true) }
                MenuItem(t("Open file"), AppIcons.FolderOpen) { close(); chooseFile() }
                MenuItem(t("New file"), AppIcons.FilePlus) { close(); leave() }
                MenuItem(t("Descriptions of all parameters on psdevwiki.com"), AppIcons.Globe) { close(); FileActions.browse(descriptions.getValue(state.console)) }
            },
            extra = { if (isListShown) IconAction(AppIcons.Plus, t("Add parameter")) { edit(form::startNew) } },
        ) {
            LazyColumn(Modifier.fillMaxWidth(), list, PaddingValues(start = Edge, end = Edge, top = 4.dp), verticalArrangement = Arrangement.spacedBy(Gap)) {
                if (state.hasFile) editor(columns) else start(columns)
                item { BottomSpace() }
            }
        }
        state.editor?.let { EntrySheet(it) }
        LaunchedEffect(state) {
            delay(DraftStore.WAIT)
            keepDraft()
        }
    }

    // Without a file

    private fun LazyListScope.start(columns: Int) {
        item { Hint(info.summary) }
        item {
            Section(t("Open a PARAM.SFO"), help = t("Choose the file or the folder of a game.")) {
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    PrimaryButton(t("Open file"), AppIcons.File) { chooseFile() }
                    SecondaryButton(t("Open folder"), AppIcons.FolderOpen) { chooseFolder() }
                }
            }
        }
        if (result != null) item { ResultPanel() }
        item { GroupTitle(t("Create a new file")) }
        tileRows(SfoPresets.all, columns) { preset, modifier -> PresetTile(preset, modifier) }
    }

    @Composable
    private fun PresetTile(preset: SfoPreset, modifier: Modifier) = AppCard(modifier, PaddingValues(horizontal = 14.dp, vertical = 10.dp), onClick = { create(preset) }) {
        Row(Modifier.heightIn(min = 44.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
            ConsolePlate(ConsoleInfo.of(preset.console), 40.dp)
            Text(preset.name, Modifier.weight(1f), style = MaterialTheme.typography.bodyLarge, color = palette.fg)
        }
    }

    @Composable
    private fun ResultPanel() = Column(verticalArrangement = Arrangement.spacedBy(Gap)) { JobPanel(this@SfoEditorTool) }

    // With a file

    private fun LazyListScope.editor(columns: Int) {
        item { Header() }
        if (result != null) item { ResultPanel() }
        when {
            isListShown -> item { ParameterList(state.table) }
            columns > 1 -> item { FormColumns(columns) }
            else -> {
                items(state.groups, { it.name }) { GroupCard(it) }
                item { Languages() }
            }
        }
    }

    @Composable
    private fun Header() = AppCard {
        FileHeader(file?.name ?: form.fileName, file?.location ?: t("New file"), state.isChanged)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            ChipChoice(isListShown, listOf(false, true), { isListShown = it }, Modifier.weight(1f)) { if (it) t("All parameters") else t("Form") }
            IconMenu(AppIcons.Settings2, t("Console whose parameters the form shows")) { close ->
                consoles.forEach { console -> MenuChoice(parametersOf(console), console == state.console) { close(); edit { form.showConsole(console) } } }
            }
        }
    }

    /** The cards side by side. The first one is the longest, so it gets a column of its own. */
    @Composable
    private fun FormColumns(columns: Int) = Row(horizontalArrangement = Arrangement.spacedBy(Gap)) {
        val others = state.groups.drop(1)
        Column(Modifier.weight(1f)) { state.groups.firstOrNull()?.let { GroupCard(it) } }
        repeat(columns - 1) { column ->
            Column(Modifier.weight(1f), Arrangement.spacedBy(Gap)) {
                if (column == 0) Languages()
                others.filterIndexed { i, _ -> i % (columns - 1) == column }.forEach { key(it.name) { GroupCard(it) } }
            }
        }
    }

    @Composable
    private fun GroupCard(group: SfoRowGroup) {
        val flags = group.rows.singleOrNull() as? SfoFlagsRow
        when {
            flags == null -> Section(group.name) { group.rows.forEach { RowField(it) } }
            isOpen(flags) -> ExpandCard(group.name, summary = summaryOf(flags), isOpenAtFirst = flags.key == newest) { Flags(flags) }
            else -> AppCard(padding = PaddingValues(horizontal = 16.dp, vertical = 4.dp)) { MissingRow(group.name, t("Not in the file")) { add(flags) } }
        }
    }

    private fun summaryOf(row: SfoFlagsRow): String {
        val names = Texts.listOf(row.switches.filter { it.isOn }.map { it.label })
        return if (names.isEmpty()) row.text else Texts.titled(row.text, names)
    }

    @Composable
    private fun RowField(row: SfoRow) {
        // A choice says itself that the file does not have it.
        if (row !is SfoChoiceRow && !isOpen(row)) return MissingRow(row.label, t("Not in the file")) { add(row) }
        when (row) {
            is SfoTextRow -> {
                val isText = row.isMultiline || row.key.startsWith("TITLE") && row.key != "TITLE_ID" || row.key.startsWith("SUB_TITLE")
                Field(row, row.text, row::set, row.example, row.size, if (row.isMultiline) 5 else 1, if (isText) sentences else idKeyboard.takeIf { row.key.endsWith("ID") } ?: codeKeyboard)
            }
            is SfoNumberRow -> Field(row, row.text, row::set, "", "", 1, codeKeyboard)
            is SfoVersionRow -> Field(row, row.text, row::set, row.example, row.meaning, 1, codeKeyboard, showsHelp = true)
            is SfoChoiceRow -> Choice(row)
            is SfoFlagsRow -> Column { Flags(row) }
        }
    }

    /** @param help Shown while the user is in the field, or always with [showsHelp]. */
    @Composable
    private fun Field(row: SfoRow, text: String, set: (String) -> Unit, example: String, help: String, lines: Int, keyboard: KeyboardOptions, showsHelp: Boolean = false) {
        var hasFocus by remember { mutableStateOf(false) }
        val focus = remember { FocusRequester() }
        LaunchedEffect(Unit) {
            if (row.key != newest) return@LaunchedEffect
            newest = null
            focus.requestFocus()
        }
        TextInput(
            text,
            { edit { set(it) } },
            row.label,
            Modifier.focusRequester(focus).onFocusChanged { hasFocus = it.isFocused }.scrolledTo(row.key == wrong),
            placeholder = example,
            help = if (hasFocus || showsHelp) help else "",
            error = row.error,
            lines = lines,
            keyboard = keyboard,
            warning = row.hint,
            trailing = if (hasFocus) ({ IconAction(AppIcons.Trash, t("Remove from the file")) { remove(row) } }) else null,
        )
    }

    @Composable
    private fun Choice(row: SfoChoiceRow) {
        ChoiceInput(row.selected, listOf(null) + row.choices, { if (it == null) remove(row) else edit { row.choose(it) } }, row.label, Modifier.fillMaxWidth()) { it?.label ?: t("Not in the file") }
        val problem = row.error ?: row.hint
        if (problem != null) Text(problem, style = MaterialTheme.typography.bodySmall, color = if (row.error == null) palette.warn else palette.bad)
    }

    @Composable
    private fun ColumnScope.Flags(row: SfoFlagsRow) {
        Column { row.switches.forEach { switch -> SwitchRow(switch.isOn, { edit { row.set(switch, it) } }, switch.label) } }
        TextInput(row.text, { edit { row.set(it) } }, t("Whole value"), error = row.error, warning = row.hint, keyboard = codeKeyboard)
        LinkButton(t("Remove from the file"), AppIcons.Trash, Modifier.flush()) { remove(row) }
    }

    @Composable
    private fun Languages() = Section(t("Titles in other languages"), help = if (state.languages.isEmpty()) t("The file has only one title.") else "") {
        state.languages.forEach { RowField(it) }
        if (state.missingLanguages.isNotEmpty()) LinkButton(t("Add language"), AppIcons.Plus, Modifier.flush()) { addLanguage() }
    }

    // All parameters

    @Composable
    private fun ParameterList(rows: List<SfoTableRow>) = Column(verticalArrangement = Arrangement.spacedBy(Gap)) {
        if (rows.isNotEmpty()) {
            ListCard {
                rows.forEachIndexed { i, row ->
                    if (i > 0) RowDivider()
                    ParameterRow(row)
                }
            }
        }
        SecondaryButton(t("Add parameter"), AppIcons.Plus) { edit(form::startNew) }
    }

    @Composable
    private fun ParameterRow(row: SfoTableRow) = Column(Modifier.fillMaxWidth().clickable { edit { form.select(row.key) } }.padding(horizontal = 16.dp, vertical = 10.dp), Arrangement.spacedBy(3.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(row.key, Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium, fontFamily = FontFamily.Monospace, color = palette.accentText)
            Hint("${row.kind}  ${row.size}")
        }
        Text(row.value.ifEmpty { t("Empty") }, style = MaterialTheme.typography.bodyLarge, color = if (row.value.isEmpty()) palette.fgMuted else palette.fg, maxLines = 3, overflow = TextOverflow.Ellipsis)
        if (row.label.isNotEmpty()) Hint(row.label)
    }

    @Composable
    private fun EntrySheet(editor: SfoEntryEditor) = BottomSheet({ edit(form::closeEditor) }, editor.heading) {
        TextInput(editor.key, { edit { editor.setKey(it) } }, t("Name"), placeholder = "ATTRIBUTE", help = editor.description, isCode = true, keyboard = idKeyboard)
        if (editor.isNew) {
            val names = editor.knownKeys.filter { it.contains(editor.key.trim(), ignoreCase = true) && it != editor.key }
            if (names.isNotEmpty()) LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) { items(names, { it }) { name -> Chip(name, false) { edit { editor.setKey(name) } } } }
        }
        ChoiceInput(editor.kind, SfoKind.entries, { edit { editor.setKind(it) } }, t("Type"), Modifier.fillMaxWidth()) { it.label }
        TextInput(
            editor.value,
            { edit { editor.setValue(it) } },
            editor.valueLabel,
            help = editor.meaning,
            error = editor.error,
            isCode = editor.kind == SfoKind.Data,
            lines = if (editor.kind == SfoKind.Number) 1 else 6,
            keyboard = if (editor.kind == SfoKind.Text) sentences else codeKeyboard,
        )
        if (editor.hasSize) NumberInput(editor.size, { edit { editor.setSize(it) } }, t("Field size in bytes"), help = if (editor.size == null) t("Automatic") else "")
        Row(Modifier.padding(top = 4.dp), Arrangement.spacedBy(10.dp)) {
            if (!editor.isNew) SecondaryButton(t("Remove"), AppIcons.Trash, isDangerous = true) { edit(editor::remove) }
            PrimaryButton(editor.applyLabel, AppIcons.Check, Modifier.weight(1f)) { edit { if (editor.apply()) form.closeEditor() } }
        }
    }

    private companion object {
        val sentences = KeyboardOptions(KeyboardCapitalization.Sentences)
        val consoles = listOf(ConsoleId.PS3, ConsoleId.PS4, ConsoleId.PSP, ConsoleId.Vita)
        val descriptions = mapOf(
            ConsoleId.PS3 to "https://www.psdevwiki.com/ps3/PARAM.SFO",
            ConsoleId.PS4 to "https://www.psdevwiki.com/ps4/Param.sfo",
            ConsoleId.PSP to "https://www.psdevwiki.com/psp/Param.sfo",
            ConsoleId.Vita to "https://www.psdevwiki.com/vita/System_File_Object_(SFO)_(PSF)",
        )

        fun parametersOf(console: ConsoleId): String = when (console) {
            ConsoleId.PS3 -> t("PS3 parameters")
            ConsoleId.PSP -> t("PSP parameters")
            ConsoleId.Vita -> t("PS Vita parameters")
            else -> t("PS4 parameters")
        }
    }
}
