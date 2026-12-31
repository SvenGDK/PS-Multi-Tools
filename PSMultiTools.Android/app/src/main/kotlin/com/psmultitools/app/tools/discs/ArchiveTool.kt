package com.psmultitools.app.tools.discs

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.isImeVisible
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CheckboxDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.mutableStateSetOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.psmultitools.app.AppHost
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.ActionBar
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.BottomSpace
import com.psmultitools.app.ui.ChipChoice
import com.psmultitools.app.ui.Edge
import com.psmultitools.app.ui.FileInput
import com.psmultitools.app.ui.FileState
import com.psmultitools.app.ui.Gap
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.IconAction
import com.psmultitools.app.ui.JobPanel
import com.psmultitools.app.ui.LocalPageWidth
import com.psmultitools.app.ui.OutputRow
import com.psmultitools.app.ui.PageFrame
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.SearchInput
import com.psmultitools.app.ui.Text
import com.psmultitools.app.ui.ToolPage
import com.psmultitools.app.ui.WidePage
import com.psmultitools.app.ui.cardPart
import com.psmultitools.app.ui.hasPanel
import com.psmultitools.app.ui.isLowWindow
import com.psmultitools.app.ui.onlyFiles
import com.psmultitools.core.discs.ExistingFiles
import com.psmultitools.core.discs.JobOutcome
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.Counts
import com.psmultitools.core.io.JobFolder
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.describe
import com.psmultitools.core.ps2.ArchiveRow
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Base of the pages that list, extract and create archives. An archive can have 100,000 files, so its list creates rows only when they come into view. */
internal abstract class ArchiveTool(info: ToolInfo) : DiscTool(info) {
    override val folderName = "Archives"

    private val archive = FileState()
    private var isCreating by mutableStateOf(false)
    private var rows by mutableStateOf<List<ArchiveRow>?>(null)
    private var query by mutableStateOf("")

    /** Positions of the rows that fit the search. */
    private var shown by mutableStateOf(emptyList<Int>())

    /** Not 0 when a search has new results. The list then starts at the first one. */
    private var searches by mutableIntStateOf(0)

    /** Positions of the ticked rows. Without a tick, the app extracts everything that the list shows. */
    private val selection = mutableStateSetOf<Int>()

    /** Name of the archive to create. */
    protected val name = NameState()

    /** Not 0 when the page has to scroll to the fields for creating. */
    protected var calls by mutableIntStateOf(0)

    protected val archiveFile: StorageFile? get() = archive.file

    protected abstract fun readRows(file: StorageFile): List<ArchiveRow>

    /** Name of the folder for the files of an archive. */
    protected abstract fun folderNameOf(archive: String): String

    protected abstract fun existing(file: StorageFile, folder: StorageFolder, selection: Set<Int>?, operation: Operation): ExistingFiles?

    protected abstract fun extract(file: StorageFile, folder: JobFolder, selection: Set<Int>?, operation: Operation): JobOutcome

    /** Checks the fields for creating and starts the job. */
    protected abstract fun create()

    /** The fields for creating an archive. */
    @Composable
    protected abstract fun ColumnScope.CreateFields()

    /** More actions for an opened archive. */
    @Composable
    protected open fun ColumnScope.ArchiveActions() {}

    override fun open(files: List<StorageEntry>) {
        if (!isFree()) return
        val file = files.onlyFiles().firstOrNull() ?: return
        show(isCreating = false)
        archive.set(file)
        readArchive()
    }

    protected fun show(isCreating: Boolean) {
        if (this.isCreating == isCreating) return
        this.isCreating = isCreating
        clearJob()
    }

    private fun readArchive() {
        clearJob()
        showRows(null)
        val file = archive.file ?: return stopReading()
        read({ readRows(file) }) { result -> result.onSuccess(::showRows).onFailure { archive.error = describe(it) } }
    }

    private fun showRows(found: List<ArchiveRow>?) {
        rows = found
        query = ""
        shown = found?.indices?.toList().orEmpty()
        selection.clear()
    }

    private fun search(text: String) {
        query = text
        val all = rows ?: return
        val words = text.trim()
        if (words.isEmpty()) return showFound(all.indices.toList())
        launch {
            val found = withContext(Dispatchers.Default) { all.indices.filter { all[it].path.contains(words, ignoreCase = true) } }
            // The user may have typed another letter in the meantime.
            if (query == text && rows === all) showFound(found)
        }
    }

    private fun showFound(positions: List<Int>) {
        shown = positions
        searches++
    }

    /** Number of files to extract, null for all of the archive. */
    private val chosenCount: Int?
        get() = when {
            selection.isNotEmpty() -> selection.size.takeIf { it < rows.orEmpty().size }
            query.isBlank() -> null
            else -> shown.size
        }

    private fun chosenPositions(): Set<Int>? = if (chosenCount == null) null else if (selection.isNotEmpty()) selection.toSet() else shown.toSet()

    private fun extractFiles() = start {
        val file = archive.file ?: return@start
        val positions = chosenPositions()
        val folder = folderNameOf(file.name)
        val question = look { (findTarget()?.find(folder) as? StorageFolder)?.let { existing(file, it, positions, Operation()) } }.getOrElse {
            showError(it)
            return@start
        }
        if (question != null && !AppHost.dialogs.confirm(t("Replace files?"), question.question, if (question.paths.size == 1) t("Replace file") else t("Replace files"))) return@start
        write(t("Extracting {0}", file.name)) { operation, output -> extract(file, output.folder(folder), positions, operation) }
    }

    @Composable
    override fun Page() {
        val all = rows
        if (isCreating || all.isNullOrEmpty()) {
            ToolPage(this) {
                Tasks()
                if (isCreating) CreateCards() else ArchiveCard()
            }
        } else {
            PageFrame(info.name, actions = { SelectActions() }) { if (LocalPageWidth.current >= WidePage) WideList(all) else NarrowList(all) }
        }
    }

    @Composable
    private fun Tasks() =
        ChipChoice(isCreating, listOf(false, true), ::show, enabled = !isLocked, icon = { if (it) AppIcons.PackagePlus else AppIcons.FolderOpen }) { if (it) t("Create archive") else t("Open archive") }

    @Composable
    private fun CreateCards() {
        AppCard { Called(calls, { calls = 0 }) { CreateFields() } }
        SaveCard(t("Create"), AppIcons.PackagePlus, !isLocked, ::create) { NameInput(name, !isLocked) }
    }

    @Composable
    private fun ArchiveCard() = AppCard {
        FileInput(archive, t(mark("PAK or STAR file", "Archive")), enabled = !isLocked, canClear = true) { readArchive() }
        if (isReading) ReadingRow(t("Reading the file list"))
        if (rows?.isEmpty() == true) Hint(Counts.files(0))
        if (!rows.isNullOrEmpty()) ArchiveActions()
        OutputRow(!isLocked)
    }

    /** The actions in the title bar. "Select all" ticks the rows that the search shows. */
    @Composable
    private fun SelectActions() {
        if (selection.isNotEmpty()) IconAction(AppIcons.X, t("Select none"), enabled = !isLocked, onClick = selection::clear)
        IconAction(AppIcons.ListChecks, t("Select all"), enabled = !isLocked && shown.any { it !in selection }) { selection.addAll(shown) }
    }

    /** Shows the first row that a search has found. */
    @Composable
    private fun SearchFollower(list: LazyListState, start: Int) = LaunchedEffect(searches) {
        if (searches == 0) return@LaunchedEffect
        // A jump at once would measure the list in the middle of the typing. The search field in it would then open a new connection to the keyboard, and letters on the way would get lost.
        list.requestScrollToItem(start)
        searches = 0
    }

    @OptIn(ExperimentalFoundationApi::class)
    @Composable
    private fun ColumnScope.NarrowList(all: List<ArchiveRow>) {
        val list = rememberLazyListState()
        // The progress card stands near the top. It does not exist while the list is scrolled down, so it cannot come into view by itself.
        val old = remember { job to result }
        LaunchedEffect(job, result) {
            if ((job !== old.first || result !== old.second) && hasPanel) list.scrollToItem(PANEL)
        }
        SearchFollower(list, SEARCH)
        LazyColumn(Modifier.weight(1f).fillMaxWidth(), list, PaddingValues(horizontal = Edge, vertical = 4.dp)) {
            item {
                Column(Modifier.padding(bottom = Gap), Arrangement.spacedBy(Gap)) {
                    Hint(info.summary)
                    Tasks()
                    ArchiveCard()
                }
            }
            item { Column(if (hasPanel) Modifier.padding(bottom = Gap) else Modifier) { JobPanel(this@ArchiveTool) } }
            item { Column(Modifier.padding(bottom = 6.dp)) { ListTitle(all) } }
            stickyHeader { Column(Modifier.background(palette.bgApp).padding(bottom = 6.dp)) { Search() } }
            fileRows(all)
            // The search field stays at the top while the user types, also with few results.
            if (query.isNotBlank() && shown.size < FULL_SCREEN) item { Spacer(Modifier.fillParentMaxHeight()) }
        }
        ActionBar { ExtractButton(Modifier.weight(1f)) }
    }

    @OptIn(ExperimentalLayoutApi::class)
    @Composable
    private fun WideList(all: List<ArchiveRow>) = Row(Modifier.fillMaxSize()) {
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = Edge, end = Gap / 2, top = 4.dp), Arrangement.spacedBy(Gap)) {
            Hint(info.summary)
            Tasks()
            ArchiveCard()
            JobPanel(this@ArchiveTool)
            BottomSpace()
        }
        // On a phone on its side, the keyboard leaves room for one field only.
        val isLow = WindowInsets.isImeVisible && isLowWindow()
        Column(Modifier.weight(1f).padding(top = 4.dp)) {
            Column(Modifier.padding(start = Gap / 2, end = Edge), Arrangement.spacedBy(6.dp)) {
                if (!isLow) ListTitle(all)
                Search()
            }
            val list = rememberLazyListState()
            SearchFollower(list, 0)
            LazyColumn(Modifier.weight(1f).fillMaxWidth(), list, PaddingValues(start = Gap / 2, end = Edge, top = 6.dp, bottom = 6.dp)) { fileRows(all) }
            if (!isLow) ExtractButton(Modifier.fillMaxWidth().navigationBarsPadding().padding(start = Gap / 2, end = Edge, top = 4.dp, bottom = 10.dp))
        }
    }

    @Composable
    private fun Search() = SearchInput(query, ::search, t("Search"))

    /** The number of files and their size, or those of the ticked ones. */
    @Composable
    private fun ListTitle(all: List<ArchiveRow>) {
        val count = selection.size
        val size = ByteSize.format(if (count == 0) all.sumOf { it.size } else selection.sumOf { all[it].size })
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(t("Content"), Modifier.weight(1f), style = MaterialTheme.typography.titleMedium, color = palette.fg)
            Hint(if (count == 0) Texts.listOf(listOf(Counts.files(all.size), size)) else t("{0} selected, {1}", Texts.number(count.toLong()), size))
        }
    }

    private fun LazyListScope.fileRows(all: List<ArchiveRow>) {
        val positions = shown
        if (positions.isEmpty()) item { Hint(t("Nothing found."), Modifier.padding(vertical = 8.dp)) }
        items(positions.size, { positions[it] }) { index ->
            val position = positions[index]
            FileRow(all[position], position in selection, index == 0, index == positions.lastIndex) { if (it) selection += position else selection -= position }
        }
    }

    /** A row of the card with all files. It reacts up to the edges of the card. */
    @Composable
    private fun FileRow(row: ArchiveRow, isSelected: Boolean, isFirst: Boolean, isLast: Boolean, onChange: (Boolean) -> Unit) = Row(
        Modifier.toggleable(isSelected, !isLocked, Role.Checkbox, onValueChange = onChange).cardPart(isFirst, isLast).heightIn(min = 40.dp),
        Arrangement.spacedBy(14.dp),
        Alignment.CenterVertically,
    ) {
        Checkbox(isSelected, null, enabled = !isLocked, colors = CheckboxDefaults.colors(palette.accent, palette.lineStrong, palette.fgOnAccent))
        Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
            val folder = row.path.substringBeforeLast('/', "").ifEmpty { null }?.plus("/")
            val kind = row.kind.ifBlank { null }
            val size = ByteSize.format(row.size)
            // The row has room for three lines, and a long checksum may need two of them.
            val lines = if (row.checksum.length > SHORT_CHECKSUM) listOf(Texts.listOf(listOf(folder, kind, size)), row.checksum) else listOfNotNull(folder, Texts.listOf(listOf(kind, size, row.checksum)))
            Text(row.path.substringAfterLast('/'), style = MaterialTheme.typography.bodyLarge, color = if (isLocked) palette.fgDisabled else palette.fg, maxLines = 2, overflow = TextOverflow.Ellipsis)
            Hint(lines.joinToString("\n"), maxLines = 3)
        }
    }

    @Composable
    private fun ExtractButton(modifier: Modifier) {
        val count = chosenCount
        val text = if (count == null) t("Extract all") else t(count, "Extract {0} file", "Extract {0} files", count)
        PrimaryButton(text, AppIcons.FolderOutput, modifier, !isLocked && count != 0, ::extractFiles)
    }

    private companion object {
        /** Position of the progress card in the narrow list. */
        const val PANEL = 1

        /** Position of the search field in the narrow list. */
        const val SEARCH = 3

        /** This many rows are higher than a phone. */
        const val FULL_SCREEN = 20

        /** Longer checksums get a line of their own. */
        const val SHORT_CHECKSUM = 8
    }
}
