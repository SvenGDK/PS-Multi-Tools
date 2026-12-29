package com.psmultitools.app.tools.consoles

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.wrapContentWidth
import androidx.compose.foundation.lazy.staggeredgrid.LazyStaggeredGridScope
import androidx.compose.foundation.lazy.staggeredgrid.LazyVerticalStaggeredGrid
import androidx.compose.foundation.lazy.staggeredgrid.StaggeredGridCells
import androidx.compose.foundation.lazy.staggeredgrid.StaggeredGridItemSpan
import androidx.compose.foundation.lazy.staggeredgrid.items
import androidx.compose.foundation.lazy.staggeredgrid.rememberLazyStaggeredGridState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.JobKind
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ConsoleInfo
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.BottomSpace
import com.psmultitools.app.ui.ChoiceInput
import com.psmultitools.app.ui.ConsoleField
import com.psmultitools.app.ui.ConsolePort
import com.psmultitools.app.ui.ConsoleState
import com.psmultitools.app.ui.Edge
import com.psmultitools.app.ui.ExpandCard
import com.psmultitools.app.ui.Gap
import com.psmultitools.app.ui.Heading
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.IconAction
import com.psmultitools.app.ui.JobPanel
import com.psmultitools.app.ui.JobPanelEffect
import com.psmultitools.app.ui.PageFrame
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.SecondaryButton
import com.psmultitools.app.ui.Text
import com.psmultitools.app.ui.TextInput
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.ps5.EtaHenEditor
import com.psmultitools.core.ps5.EtaHenItem
import com.psmultitools.core.ps5.EtaHenOptionKind
import com.psmultitools.core.ps5.EtaHenState
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.sentence
import com.psmultitools.core.text.t
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File

/** Edits the settings of etaHEN on a PS5. */
class EtaHenTool(info: ToolInfo) : Tool(info) {
    private val console = ConsoleState(ConsoleId.PS5, ConsolePort.Ftp)
    private val editor = EtaHenEditor(AppHost.backups, DiskFolder(File(AppHost.context.cacheDir, "etaHEN").apply { mkdirs() }))
    private val backups = BackupList(EtaHenEditor.TOOL_ID)

    /** The state of the editor. The page takes it over at once, so the number fields never lag behind the keyboard. */
    private var state by mutableStateOf(EtaHenState())

    /** The group with a wrong value. The page scrolls to it. */
    private var wrongGroup by mutableStateOf<String?>(null)

    override fun onShown() = launch {
        // The copy of the last visit shows the settings while the console is off.
        if (!state.isLoaded && !isBusy) {
            withContext(Dispatchers.IO) { editor.loadCopy(console.host) }
            state = editor.state.value
        }
        backups.refresh()
    }

    private fun edit(change: EtaHenEditor.() -> Unit) {
        editor.change()
        state = editor.state.value
    }

    private fun read() = launch {
        val address = addressOf(console, isHidden = state.isLoaded)?.ftp ?: return@launch
        editor.loadQuestion()?.let { if (!AppHost.dialogs.confirm(t("Load the settings again"), it, t("Load"))) return@launch }
        perform(t("Load the etaHEN settings"), JobKind.Console) {
            editor.load(address, it)
            null
        }
        state = editor.state.value
    }

    private fun save() = launch {
        val address = addressOf(console, isHidden = true)?.ftp ?: return@launch
        val changed = state.items.filter { it.isChanged }
        changed.firstOrNull { it.problem != null }?.let { item ->
            // The field itself says what is wrong, it only has to be on the screen.
            wrongGroup = state.groups.first { item in it.second }.first
            return@launch
        }
        val names = Texts.sentence(Texts.firstOf(changed.map { it.option.label }, 8))
        val question = t(changed.size, "This changes {0} setting on the PS5 at {1}:", "This changes {0} settings on the PS5 at {1}:", changed.size, address.host)
        if (!AppHost.dialogs.confirm(t("Save to console"), "$question\n\n$names", t("Save"))) return@launch
        perform(t("Save the etaHEN settings"), JobKind.Console) {
            val (message, backup) = editor.save(address, it)
            ToolResult(message, files = listOfNotNull(backup?.folder))
        }
        state = editor.state.value
        backups.refresh()
    }

    private fun restore() = launch {
        val address = addressOf(console, isHidden = true)?.ftp ?: return@launch
        val backup = backups.choose() ?: return@launch
        if (!AppHost.dialogs.confirm(t("Restore the settings"), Texts.sentences(editor.restoreQuestion(backup, address.host), editor.loadQuestion()), t("Restore"))) return@launch
        perform(t("Restore the etaHEN settings"), JobKind.Console) { ToolResult(editor.restore(backup, address, it)) }
        state = editor.state.value
        backups.refresh()
    }

    @Composable
    override fun Page() = PageFrame(info.name) {
        val grid = rememberLazyStaggeredGridState()
        JobPanelEffect(this@EtaHenTool) { if (grid.firstVisibleItemIndex > 0) grid.animateScrollToItem(0) }
        val wrong = wrongGroup
        LaunchedEffect(wrong) {
            if (wrong == null) return@LaunchedEffect
            grid.animateScrollToItem(2 + state.groups.indexOfFirst { it.first == wrong })
            wrongGroup = null
        }
        LazyVerticalStaggeredGrid(
            StaggeredGridCells.Adaptive(320.dp),
            Modifier.weight(1f).fillMaxWidth(),
            grid,
            contentPadding = PaddingValues(horizontal = Edge, vertical = 4.dp),
            verticalItemSpacing = Gap,
            horizontalArrangement = Arrangement.spacedBy(Gap),
        ) {
            row("start") {
                Hint(info.summary)
                if (!state.isLoaded) AppCard { Connection() }
                JobPanel(this@EtaHenTool)
            }
            if (state.isLoaded) {
                item("console") { ExpandCard(ConsoleInfo.of(ConsoleId.PS5).name, summary = state.source) { Connection() } }
                items(state.groups, { it.first }) { (name, items) -> Group(name, items) }
            }
            if (backups.items.isNotEmpty()) {
                if (state.isLoaded) item("backups") { BackupCard(backups, !isBusy) { restore() } } else row("backups") { BackupCard(backups, !isBusy) { restore() } }
            }
            row("end") { BottomSpace() }
        }
        if (state.changes > 0) {
            BottomBar(state.changeText) {
                IconAction(AppIcons.Undo2, t("Undo all"), enabled = !isBusy) { edit { undoAll() } }
                PrimaryButton(t("Save to console"), AppIcons.Save, enabled = !isBusy) { save() }
            }
        }
    }

    /** A line of its own. Its content stays narrow enough to read, in the middle of the page or above the first cards. */
    private fun LazyStaggeredGridScope.row(key: String, content: @Composable ColumnScope.() -> Unit) = item(key, span = StaggeredGridItemSpan.FullLine) {
        val side = if (state.isLoaded) Alignment.Start else Alignment.CenterHorizontally
        Column(Modifier.wrapContentWidth(side).widthIn(max = ONE_COLUMN - Edge * 2).fillMaxWidth(), Arrangement.spacedBy(Gap), content = content)
    }

    @Composable
    private fun ColumnScope.Connection() {
        ConsoleField(console, !isBusy)
        Hint(t("Start the FTP server of etaHEN (port 1337), or send the ftpsrv payload (port 2121)."))
        if (state.isLoaded) SecondaryButton(t("Load the settings again"), AppIcons.RefreshCw, enabled = !isBusy) { read() } else PrimaryButton(t("Load from console"), AppIcons.Download, Modifier.fillMaxWidth(), !isBusy) { read() }
    }

    @Composable
    private fun Group(name: String, items: List<EtaHenItem>) = AppCard(padding = PaddingValues(vertical = 12.dp), spacing = 0.dp) {
        Heading(name, Modifier.padding(start = 16.dp, end = 16.dp, top = 2.dp, bottom = 6.dp))
        items.forEach { item ->
            // Changed settings have another background over the whole width of the card.
            val row = Modifier.fillMaxWidth().then(if (item.isChanged) Modifier.background(palette.accentSoft) else Modifier)
            if (item.option.kind == EtaHenOptionKind.Switch) SwitchSetting(item, row) else FieldSetting(item, row.padding(horizontal = 16.dp, vertical = 5.dp))
        }
    }

    @Composable
    private fun SwitchSetting(item: EtaHenItem, modifier: Modifier) = Row(
        modifier.toggleable(item.isOn, !isBusy, Role.Switch) { edit { setSwitch(item.option, it) } }.heightIn(min = 52.dp).padding(horizontal = 16.dp, vertical = 2.dp),
        Arrangement.spacedBy(8.dp),
        Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f).padding(vertical = 3.dp), Arrangement.spacedBy(2.dp)) {
            Text(item.option.label, style = MaterialTheme.typography.bodyLarge, color = if (isBusy) palette.fgDisabled else palette.fg)
            if (item.option.help.isNotEmpty()) Hint(item.option.help)
        }
        if (item.isChanged) UndoAction(item)
        Switch(
            item.isOn,
            null,
            enabled = !isBusy,
            colors = SwitchDefaults.colors(checkedTrackColor = palette.accent, checkedThumbColor = palette.fgOnAccent, uncheckedTrackColor = palette.bgControl, uncheckedThumbColor = palette.fgMuted, uncheckedBorderColor = palette.lineStrong),
        )
    }

    @Composable
    private fun FieldSetting(item: EtaHenItem, modifier: Modifier) = Row(modifier) {
        val option = item.option
        if (option.kind == EtaHenOptionKind.Number) {
            TextInput(
                item.text,
                { edit { setNumber(option, it) } },
                option.label,
                Modifier.weight(1f),
                help = option.help,
                error = item.problem,
                enabled = !isBusy,
                keyboard = KeyboardOptions(keyboardType = KeyboardType.Number),
                trailing = if (item.isChanged) ({ UndoAction(item) }) else null,
            )
        } else {
            ChoiceInput(item.index, item.choices.indices.toList(), { edit { choose(option, it) } }, option.label, Modifier.weight(1f), option.help, !isBusy) { item.choices[it] }
            if (item.isChanged) UndoAction(item, Modifier.padding(top = 12.dp))
        }
    }

    @Composable
    private fun UndoAction(item: EtaHenItem, modifier: Modifier = Modifier) =
        IconAction(AppIcons.Undo2, t("Undo this change"), modifier, !isBusy, palette.accentText) { edit { undo(item.option) } }
}
