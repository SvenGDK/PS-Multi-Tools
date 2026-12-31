package com.psmultitools.app.tools.editors

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CheckboxDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.core.net.toUri
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.JobKind
import com.psmultitools.app.jobs.ResultState
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.storage.DataFile
import com.psmultitools.app.storage.Documents
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.*
import com.psmultitools.core.files.BackupFinder
import com.psmultitools.core.files.FindOptions
import com.psmultitools.core.files.NamePattern
import com.psmultitools.core.files.PatternField
import com.psmultitools.core.files.RedumpTitles
import com.psmultitools.core.files.RenameFilter
import com.psmultitools.core.files.RenameHistory
import com.psmultitools.core.files.RenameList
import com.psmultitools.core.files.RenameRow
import com.psmultitools.core.files.RenameRun
import com.psmultitools.core.files.RenameState
import com.psmultitools.core.formats.FileKind
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import java.io.File

/** Renames backups and packages of all consoles by a pattern, with preview and undo. */
class RenameTool(info: ToolInfo) : Tool(info) {
    private val folder = FolderState("files.rename")
    private var options by mutableStateOf(FindOptions())
    private var run: RenameRun? = null

    /** Null until a folder is read. */
    private var list by mutableStateOf<RenameList?>(null)
    private var filter by mutableStateOf(RenameFilter.All)
    private var withCompanions by mutableStateOf(true)
    private var pattern by mutableStateOf((AppHost.settings.value(PATTERN) ?: NamePattern.default.pattern).let { TextFieldValue(it, TextRange(it.length)) })
    private val history = RenameHistory(DiskFolder(File(AppHost.context.filesDir, "rename").apply { mkdirs() }))
    private var undoCount by mutableIntStateOf(0)

    /** Counts the calculations. Only the newest one is shown. */
    private var calculation = 0

    init {
        launch { undoCount = withContext(Dispatchers.IO) { history.count } }
    }

    override fun open(files: List<StorageEntry>) {
        val chosen = files.firstOrNull() as? StorageFolder ?: return
        folder.set(chosen)
        read()
    }

    private fun read() {
        launch { readFolder() }
    }

    private suspend fun readFolder(keepsResult: Boolean = false) {
        val chosen = folder.require() ?: return
        if (!options.isAnyChosen) {
            result = ToolResult(t("Choose at least one kind: folders, packages or disc images."), ResultState.Bad)
            return
        }
        AppHost.dataFiles.awaitLoaded()
        if (isBusy) return
        val before = result
        val wanted = options
        val found = load(t("Reading the backups"), JobKind.Work) { BackupFinder().find(chosen, wanted, it) } ?: return
        // Reading the folder again must not hide what the undo has said.
        if (keepsResult) result = before
        filter = RenameFilter.All
        if (found.isEmpty()) {
            run = null
            list = null
            result = ToolResult(t("No backups or packages were found in this folder."), ResultState.Warning)
            return
        }
        run = RenameRun(found)
        calculate()
    }

    /** Calculates the new names in the background. */
    private fun calculate(waits: Boolean = false) {
        val current = run ?: return
        val number = ++calculation
        launch {
            // Not every letter starts a calculation.
            if (waits) delay(150)
            if (number != calculation) return@launch
            val text = pattern.text
            val companions = withCompanions
            withContext(Dispatchers.Default) { current.prepare(text, companions) }
            if (number == calculation && current === run) list = current.state.value
        }
    }

    private fun changePattern(value: TextFieldValue) {
        val isChanged = value.text != pattern.text
        pattern = value
        if (isChanged) calculate(waits = true)
    }

    private fun toggle(field: PatternField) {
        val at = pattern.selection
        val (text, end) = if (field.token in pattern.text) NamePattern.remove(pattern.text, field).let { it to it.length } else NamePattern.add(pattern.text, field, at.min, at.max)
        changePattern(TextFieldValue(text, TextRange(end)))
    }

    private fun change(action: RenameRun.() -> Unit) {
        val current = run ?: return
        launch {
            withContext(Dispatchers.Default) { current.action() }
            if (current === run) list = current.state.value
        }
    }

    private fun rename() = launch {
        val current = run ?: return@launch
        val address = folder.address
        AppHost.settings.setValue(PATTERN, pattern.text)
        perform(t("Renaming")) { operation -> current.run(history, address, operation).let { ToolResult(it.text, if (it.isWarning) ResultState.Warning else ResultState.Good) } }
        list = current.state.value
        undoCount = withContext(Dispatchers.IO) { history.count }
    }

    private fun undo() = launch {
        perform(t("Undoing the last run")) { operation ->
            val root = Documents.folder(AppHost.context, history.address.toUri())
            history.undo(root, operation).let { ToolResult(it.text, if (it.isWarning) ResultState.Warning else ResultState.Good) }
        }
        undoCount = withContext(Dispatchers.IO) { history.count }
        if (list != null) readFolder(keepsResult = true)
    }

    private fun startAgain() {
        run = null
        list = null
        result = null
        log.clear()
    }

    @Composable
    override fun Page() {
        val shown = list
        // The table can come after the pattern that needs it.
        LaunchedEffect(AppHost.dataFiles.countOf(DataFile.Redump)) { if (run != null) readTitlesAgain() }
        if (shown == null) return StartPage()
        val isWide = LocalPageWidth.current >= WidePage
        PageFrame(
            info.name,
            actions = {
                IconMenu { close ->
                    MenuItem(t("Select all or none"), AppIcons.ListChecks, !isBusy) { close(); change(RenameRun::chooseAllOrNone) }
                    MenuItem(t("Read the folder"), AppIcons.RefreshCw, !isBusy) { close(); read() }
                    MenuItem(t("Choose another folder"), AppIcons.FolderOpen, !isBusy) { close(); startAgain() }
                }
            },
        ) {
            if (isWide) {
                Row(Modifier.weight(1f)) {
                    Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = Edge, end = Gap / 2, top = 4.dp), Arrangement.spacedBy(Gap)) {
                        PatternCard()
                        JobPanel(this@RenameTool)
                        BottomSpace()
                    }
                    LazyColumn(Modifier.weight(1.1f).fillMaxSize(), contentPadding = PaddingValues(start = Gap / 2, end = Edge)) { rows(shown) }
                }
            } else {
                LazyColumn(Modifier.weight(1f).fillMaxWidth(), contentPadding = PaddingValues(start = Edge, end = Edge, top = 4.dp)) {
                    item { Column(Modifier.padding(bottom = Gap), Arrangement.spacedBy(Gap)) { PatternCard(); JobPanel(this@RenameTool) } }
                    rows(shown)
                }
            }
            ActionBar {
                PrimaryButton(shown.buttonText, AppIcons.TextCursorInput, Modifier.weight(1f), !isBusy && shown.readyCount > 0) { rename() }
                if (undoCount > 0) IconAction(AppIcons.Undo2, RenameHistory.buttonText(undoCount), enabled = !isBusy) { undo() }
            }
        }
    }

    /** A new table only counts for a new run. The folder does not have to be read again. */
    private fun readTitlesAgain() {
        if (!isBusy && list?.patternError != null && RedumpTitles.current != null) read()
    }

    // Before a folder is read

    @Composable
    private fun StartPage() = ToolPage(this) {
        AppCard {
            FolderInput(folder, t("Folder with backups"), t("You see the new names before the app renames anything."), !isBusy) { read() }
            PrimaryButton(t("Read the folder"), AppIcons.FolderSearch, Modifier.fillMaxWidth(), !isBusy, ::read)
        }
        val kinds = Texts.listOf(listOfNotNull(t("Folders").takeIf { options.folders }, t("Packages").takeIf { options.packages }, t("Disc images").takeIf { options.discImages }, t("Subfolders").takeIf { options.subFolders }))
        ExpandCard(t("What the app looks for"), summary = kinds) {
            Column {
                SwitchRow(options.folders, { options = options.copy(folders = it) }, t("Folders"), help = t("Unpacked backups, for example PS3 folders with PS3_GAME"), enabled = !isBusy)
                SwitchRow(options.packages, { options = options.copy(packages = it) }, t("Packages"), help = t("PKG files of PS3, PS4, PS5, PSP and PS Vita"), enabled = !isBusy)
                SwitchRow(options.discImages, { options = options.copy(discImages = it) }, t("Disc images"), help = t("ISO, CSO, ZSO, BIN and CUE"), enabled = !isBusy)
                SwitchRow(options.subFolders, { options = options.copy(subFolders = it) }, t("Subfolders"), enabled = !isBusy)
            }
        }
        if (undoCount > 0) SecondaryButton(RenameHistory.buttonText(undoCount), AppIcons.Undo2, Modifier.fillMaxWidth(), !isBusy) { undo() }
    }

    // The names

    @OptIn(ExperimentalLayoutApi::class)
    @Composable
    private fun PatternCard() = AppCard {
        val presets = NamePattern.presets
        val preset = presets.firstOrNull { it.pattern == pattern.text }
        ChoiceInput(preset, if (preset == null) listOf(null) + presets else presets, { it?.let { chosen -> changePattern(TextFieldValue(chosen.pattern, TextRange(chosen.pattern.length))) } }, t("New name"), Modifier.fillMaxWidth(), enabled = !isBusy) {
            it?.name ?: t("Custom pattern")
        }
        val error = list?.patternError ?: NamePattern.check(pattern.text)
        TextInput(pattern, ::changePattern, t("Pattern"), help = t("The extension is always kept."), error = error, enabled = !isBusy)
        // Without another mistake only the table is missing.
        if (error != null && NamePattern.check(pattern.text, hasTable = true) == null) DataFileRow(DataFile.Redump)
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) { NamePattern.fields.forEach { field -> Chip(field.name, field.token in pattern.text, !isBusy) { toggle(field) } } }
        SwitchRow(withCompanions, { withCompanions = it; calculate() }, t("Rename covers and keys too"), help = t("Other files with the same name get the new name, too."), enabled = !isBusy)
    }

    @OptIn(ExperimentalFoundationApi::class)
    private fun LazyListScope.rows(shown: RenameList) {
        stickyHeader {
            LazyRow(Modifier.fillMaxWidth().background(palette.background), contentPadding = PaddingValues(bottom = 6.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                items(RenameFilter.entries, { it }) { Chip("${it.label} (${shown.count(it)})", it == filter) { filter = it } }
            }
        }
        val rows = shown.rowsOf(filter)
        itemsIndexed(rows, { _, row -> row.index }) { i, row -> Column(Modifier.cardPart(i == 0, i == rows.lastIndex)) { NameRow(row) } }
        item { BottomSpace() }
    }

    @Composable
    private fun NameRow(row: RenameRow) = Row(
        Modifier.fillMaxWidth()
            .toggleable(row.isIncluded && row.canChoose, row.canChoose && !isBusy, Role.Checkbox) { isOn -> change { choose(row, isOn) } }
            .heightIn(min = 48.dp),
        Arrangement.spacedBy(12.dp),
        Alignment.CenterVertically,
    ) {
        Box(Modifier.size(24.dp), Alignment.Center) {
            if (row.canChoose) Checkbox(row.isIncluded, null, colors = CheckboxDefaults.colors(palette.accent, palette.lineStrong, palette.fgOnAccent))
            else Icon(iconOf(row), null, Modifier.size(20.dp), if (row.state == RenameState.Done) palette.ok else palette.fgMuted)
        }
        Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
            val isQuiet = row.state == RenameState.Unchanged || row.state == RenameState.Skipped || row.state == RenameState.Excluded
            Text(row.headline, style = MaterialTheme.typography.bodyLarge, color = if (isQuiet) palette.fgDim else palette.fg, maxLines = 3, overflow = TextOverflow.Ellipsis)
            if (row.oldName.isNotEmpty()) Hint(row.oldName, maxLines = 2)
            if (row.note.isNotEmpty()) {
                val color = when (row.state) {
                    RenameState.Conflict -> palette.warn
                    RenameState.Failed -> palette.bad
                    RenameState.Done -> palette.ok
                    else -> palette.fgMuted
                }
                Text(row.note, style = MaterialTheme.typography.bodySmall, color = color)
            }
        }
        if (row.console.isNotEmpty()) Text(row.console, Modifier.width(36.dp), style = MaterialTheme.typography.labelMedium, color = palette.fgMuted)
    }

    private fun iconOf(row: RenameRow) = when {
        row.state == RenameState.Done -> AppIcons.CircleCheck
        row.isFolder -> AppIcons.Folder
        row.kind in packages -> AppIcons.Package
        else -> AppIcons.Disc3
    }

    private companion object {
        const val PATTERN = "files.rename.pattern"
        val packages = setOf(FileKind.Ps3Package, FileKind.Ps4Package, FileKind.Ps5Package, FileKind.PspPackage, FileKind.VitaPackage)
    }
}
