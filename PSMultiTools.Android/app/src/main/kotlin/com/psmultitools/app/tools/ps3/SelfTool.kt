package com.psmultitools.app.tools.ps3

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.staggeredgrid.LazyStaggeredGridState
import androidx.compose.foundation.lazy.staggeredgrid.LazyVerticalStaggeredGrid
import androidx.compose.foundation.lazy.staggeredgrid.StaggeredGridCells
import androidx.compose.foundation.lazy.staggeredgrid.StaggeredGridItemSpan
import androidx.compose.foundation.lazy.staggeredgrid.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.JobKind
import com.psmultitools.app.jobs.ResultState
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.shell.nameFor
import com.psmultitools.app.storage.FileActions
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.BottomSpace
import com.psmultitools.app.ui.ChooseFiles
import com.psmultitools.app.ui.CodeText
import com.psmultitools.app.ui.CopyAction
import com.psmultitools.app.ui.Edge
import com.psmultitools.app.ui.EmptyState
import com.psmultitools.app.ui.Gap
import com.psmultitools.app.ui.Heading
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.IconAction
import com.psmultitools.app.ui.IconMenu
import com.psmultitools.app.ui.JobPanel
import com.psmultitools.app.ui.MenuItem
import com.psmultitools.app.ui.PageFrame
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.ScrollContent
import com.psmultitools.app.ui.onlyFiles
import com.psmultitools.app.ui.open
import com.psmultitools.app.ui.readFiles
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.write
import com.psmultitools.core.ps3.SelfReport
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import kotlinx.coroutines.launch

/** Shows the header of signed programs of the PS3. */
internal class SelfTool(info: ToolInfo) : Tool(info) {
    /** The report of one file. Its blocks have a title in the first line. */
    private class Report(val file: String, val text: String) {
        val place: String = text.substringBefore('\n')
        val blocks: List<Block> = text.substringAfter('\n').trim('\n').split("\n\n").map { Block(it.substringBefore('\n'), it.substringAfter('\n', "").trimEnd()) }
    }

    private class Block(val title: String, val text: String)

    /** Everything that was read, the newest file at the end. */
    private var reports by mutableStateOf(emptyList<Report>())
    private val grid = LazyStaggeredGridState()
    private val text get() = reports.joinToString(SelfReport.SEPARATOR) { it.text }

    override fun open(files: List<StorageEntry>) {
        if (isFree()) read(files.onlyFiles())
    }

    private fun read(files: List<StorageFile>) = launch {
        if (files.isEmpty()) return@launch
        val errors = ArrayList<String>()
        val new = load(t("Reading the files")) { operation ->
            files.mapNotNull { file ->
                val report = SelfReport.of(listOf(file), operation)
                errors += report.errors
                if (report.text.isEmpty()) null else Report(file.name, report.text)
            }
        } ?: return@launch
        if (errors.isNotEmpty()) result = ToolResult(errors.joinToString("\n"), ResultState.Bad)
        if (new.isEmpty()) return@launch
        // The new report comes into view, and the errors above it when there are some.
        val first = if (errors.isEmpty() && reports.isNotEmpty()) reports.sumOf { it.blocks.size + 1 } + 1 else 0
        reports += new
        grid.requestScrollToItem(first)
    }

    /** The end of a job clears the result, so while other files are being read the reason goes into a short message. */
    private fun showProblem(reason: String) {
        if (isBusy) AppHost.toast(reason) else result = ToolResult(reason, ResultState.Bad)
    }

    private fun save() = launch {
        val name = FileNames.clean(reports.last().file + ".txt")
        val content = text
        perform(t("Saving {0}", name), JobKind.Short) { operation ->
            val folder = AppHost.output.open()
            val free = AppHost.dialogs.ask(operation) { nameFor(folder, name) }
            if (free == null) null else ToolResult(t("The report was saved."), files = listOf(folder.write(free, content.toByteArray())))
        }
        if (result != null) grid.requestScrollToItem(0)
    }

    private fun clear() {
        reports = emptyList()
        clearResult()
    }

    @Composable
    override fun Page() {
        val picker = rememberLauncherForActivityResult(ChooseFiles) { uris -> readFiles(uris, ::showProblem, ::open) }
        val choose: () -> Unit = { picker.open(arrayOf("*/*")) }
        PageFrame(info.name, actions = { if (reports.isNotEmpty()) Actions(choose) }) {
            if (reports.isEmpty()) {
                ScrollContent {
                    Hint(info.summary)
                    AppCard {
                        EmptyState(AppIcons.FileSearch, t("Choose a signed program"), t("EBOOT.BIN, SELF, SPRX and EDAT files. The page lists header, control information, segments and sections.")) {
                            PrimaryButton(t("Choose files"), AppIcons.FolderOpen, enabled = !isBusy, onClick = choose)
                        }
                    }
                    JobPanel(this@SelfTool)
                }
            } else {
                Reports()
            }
        }
    }

    @Composable
    private fun Actions(choose: () -> Unit) {
        IconAction(AppIcons.Plus, t("Add files"), enabled = !isBusy, onClick = choose)
        CopyAction { text }
        IconMenu { close ->
            MenuItem(t("Save as text"), AppIcons.Save, !isBusy) {
                close()
                save()
            }
            MenuItem(t(mark("button", "Share")), AppIcons.Share2) {
                close()
                FileActions.shareText(text)
            }
            MenuItem(t("Clear"), AppIcons.Trash, !isBusy) {
                close()
                clear()
            }
        }
    }

    @Composable
    private fun ColumnScope.Reports() = LazyVerticalStaggeredGrid(
        StaggeredGridCells.Adaptive(340.dp),
        Modifier.weight(1f).fillMaxWidth(),
        grid,
        PaddingValues(horizontal = Edge, vertical = 4.dp),
        verticalItemSpacing = Gap,
        horizontalArrangement = Arrangement.spacedBy(Gap),
    ) {
        item(span = StaggeredGridItemSpan.FullLine) { Column { JobPanel(this@SelfTool) } }
        reports.forEach { report ->
            item(span = StaggeredGridItemSpan.FullLine) {
                Column(Modifier.padding(top = 4.dp), Arrangement.spacedBy(2.dp)) {
                    Heading(report.file)
                    if (report.place != report.file) Hint(report.place)
                }
            }
            items(report.blocks) { BlockCard(it) }
        }
        item(span = StaggeredGridItemSpan.FullLine) { BottomSpace() }
    }

    @Composable
    private fun BlockCard(block: Block) = AppCard(spacing = 8.dp) {
        Heading(block.title)
        // The lines start on the left in every language. The columns only stand below each other when the lines do not wrap.
        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
            SelectionContainer(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState())) { CodeText(block.text) }
        }
    }
}
