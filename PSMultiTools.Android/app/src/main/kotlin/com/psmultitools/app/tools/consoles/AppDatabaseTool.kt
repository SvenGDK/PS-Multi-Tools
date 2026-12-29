package com.psmultitools.app.tools.consoles

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.KeyboardCapitalization
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.JobKind
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.storage.TemporaryFiles
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.ChipChoice
import com.psmultitools.app.ui.ConsoleField
import com.psmultitools.app.ui.ConsolePort
import com.psmultitools.app.ui.ConsoleState
import com.psmultitools.app.ui.ErrorText
import com.psmultitools.app.ui.ExpandCard
import com.psmultitools.app.ui.FolderInput
import com.psmultitools.app.ui.FolderState
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.JobPanel
import com.psmultitools.app.ui.LocalPageWidth
import com.psmultitools.app.ui.Notice
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.SwitchRow
import com.psmultitools.app.ui.TextInput
import com.psmultitools.app.ui.ToolPage
import com.psmultitools.app.ui.WidePage
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.ps5.BlockedFile
import com.psmultitools.core.ps5.UpdateBlocker
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import java.util.Locale

/** Blocks the updates of an app in the databases of a PS5, on the console or in copies of the files. */
class AppDatabaseTool(info: ToolInfo) : Tool(info) {
    private enum class Place { Console, Folder }

    private val console = ConsoleState(ConsoleId.PS5, ConsolePort.Ftp)
    private val folder = FolderState("ps5.databases")
    private val backups = BackupList(UpdateBlocker.TOOL_ID)
    private var place by mutableStateOf(Place.Console)
    private var titleId by mutableStateOf(UpdateBlocker.YOUTUBE_ID)
    private var titleError by mutableStateOf<String?>(null)
    private var chosen by mutableStateOf(BlockedFile.entries.toSet())

    override fun onShown() = launch { backups.refresh() }

    /** Prepares the page for one title. */
    fun use(id: String) {
        if (!isFree()) return
        titleId = id
        titleError = null
        place = Place.Console
    }

    private fun block() = launch {
        titleError = UpdateBlocker.checkTitleId(titleId)
        val id = titleId.trim().uppercase(Locale.ROOT)
        val address = if (place == Place.Console) console.require() ?: return@launch else null
        val target = if (place == Place.Folder) folder.require() ?: return@launch else null
        if (titleError != null) return@launch
        if (chosen.isEmpty()) {
            refuse(t("Choose at least one file to change."))
            return@launch
        }
        val files = chosen
        val title = t(mark("name of a running job", "Block updates"))
        if (address != null) {
            if (!AppHost.dialogs.confirm(t("Change the files of the console"), UpdateBlocker.blockQuestion(id, address.host), t("Block updates"))) return@launch
            perform(title, JobKind.Console) {
                val change = UpdateBlocker.block(address.ftp, id, files, AppHost.backups, it)
                ToolResult(change.message, files = listOf(change.backup.folder))
            }
            backups.refresh()
        } else if (target != null) {
            perform(title) { ToolResult(UpdateBlocker.blockInFolder(target, id, files, TemporaryFiles.folder(AppHost.context), it), files = listOf(target)) }
        }
    }

    private fun restore() = launch {
        val address = console.require() ?: return@launch
        val backup = backups.choose() ?: return@launch
        if (!AppHost.dialogs.confirm(t("Restore the backup"), UpdateBlocker.restoreQuestion(backup, address.host), t("Restore"), isDangerous = true)) return@launch
        perform(t(mark("name of a running job", "Restore a backup")), JobKind.Console) { ToolResult(UpdateBlocker.restore(address.ftp, backup, it)) }
    }

    @Composable
    override fun Page() {
        val isWide = LocalPageWidth.current >= WidePage
        ToolPage(this, hasPanel = isWide) {
            if (place == Place.Console) Notice(UpdateBlocker.warning, AppIcons.TriangleExclamationPoint, palette.warn, palette.warnSoft)
            AppCard {
                ChipChoice(place, Place.entries, { place = it }, enabled = !isBusy) { if (it == Place.Console) t("Block on the console") else t("Block in a folder") }
                Hint(
                    if (place == Place.Console) t("Changes the files over FTP. The app saves the originals on this device first.")
                    else t("Changes copies of appinfo.db, app.db and param.json on this device. The app skips missing files."),
                )
                if (place == Place.Console) ConsoleField(console, !isBusy) else FolderInput(folder, t("Folder with the files"), enabled = !isBusy)
                TextInput(
                    titleId,
                    { titleId = it.take(9); titleError = null },
                    t("Title ID"),
                    help = t("PPSA01650 is YouTube."),
                    error = titleError,
                    enabled = !isBusy,
                    isCode = true,
                    keyboard = KeyboardOptions(KeyboardCapitalization.Characters, autoCorrectEnabled = false),
                )
                PrimaryButton(t("Block updates"), AppIcons.Shield, Modifier.fillMaxWidth(), !isBusy) { block() }
            }
            if (!isWide) JobPanel(this@AppDatabaseTool)
            ExpandCard(t("Files to change"), summary = if (chosen.isEmpty()) t("Choose at least one file to change.") else Texts.listOf(BlockedFile.entries.filter { it in chosen }.map { it.fileName })) {
                Column {
                    BlockedFile.entries.forEach { file -> SwitchRow(file in chosen, { chosen = if (it) chosen + file else chosen - file }, file.fileName, enabled = !isBusy) }
                }
                if (chosen.isEmpty()) ErrorText(t("Choose at least one file to change."))
            }
            if (place == Place.Console) BackupCard(backups, !isBusy) { restore() }
        }
    }
}
