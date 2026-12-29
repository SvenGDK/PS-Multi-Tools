package com.psmultitools.app.tools.consoles

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.JobKind
import com.psmultitools.app.jobs.ResultLine
import com.psmultitools.app.jobs.ResultState
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.ChoiceInput
import com.psmultitools.app.ui.ConsoleField
import com.psmultitools.app.ui.ConsolePort
import com.psmultitools.app.ui.ConsoleState
import com.psmultitools.app.ui.ExpandCard
import com.psmultitools.app.ui.FolderInput
import com.psmultitools.app.ui.FolderState
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.JobPanel
import com.psmultitools.app.ui.LocalPageWidth
import com.psmultitools.app.ui.Notice
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.ReportLines
import com.psmultitools.app.ui.SecondaryButton
import com.psmultitools.app.ui.TextInput
import com.psmultitools.app.ui.ToolPage
import com.psmultitools.app.ui.WidePage
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.describe
import com.psmultitools.core.net.FtpAddress
import com.psmultitools.core.net.Web
import com.psmultitools.core.ps5.BrowserFiles
import com.psmultitools.core.ps5.BrowserInstaller
import com.psmultitools.core.ps5.BrowserMethod
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Puts the web browser on the home screen of a PS5. */
class BrowserAppTool(info: ToolInfo) : Tool(info) {
    private val console = ConsoleState(ConsoleId.PS5, ConsolePort.Ftp)
    private val backups = BackupList(BrowserInstaller.TOOL_ID)

    /** The folder Tools of version 16 has the files for both methods, so one field is enough. */
    private val folder = FolderState("ps5.browser")

    /** What the chosen folder has. Null when nothing of it is of use. */
    private var files by mutableStateOf<List<ResultLine>?>(null)
    private var method by mutableStateOf(BrowserMethod.Automatic)
    private var startPage by mutableStateOf("")
    private var pageError by mutableStateOf<String?>(null)

    override fun onShown() = launch {
        checkFolder()
        backups.refresh()
    }

    /** The folder Tools of version 16. The folder of the program around it is fine, too. */
    private fun source(): StorageFolder? = folder.folder?.let { it.find("Tools") as? StorageFolder ?: it }

    private suspend fun checkFolder() {
        if (folder.folder == null) return
        val lines = try {
            withContext(Dispatchers.IO) {
                val source = source()
                BrowserFiles.entries.map { kind ->
                    val missing = kind.missingIn(kind.locate(source))
                    if (missing == null) ResultLine(ResultState.Good, kind.label) else ResultLine(ResultState.Warning, kind.label, t("Missing: {0}", missing))
                }
            }
        } catch (error: Exception) {
            // The folder can be gone since the last visit.
            files = null
            folder.error = describe(error)
            return
        }
        files = lines.takeIf { list -> list.any { it.state == ResultState.Good } }
        if (files == null) folder.error = Texts.sentences(t("The files of the browser are not in this folder."), origin())
    }

    private fun origin(): String = t("They are part of PS Multi Tools 16: copy its folder Tools to this device and choose it here.")

    /** Belongs on a worker thread, because it looks into the folder. */
    private fun installer(address: FtpAddress) = source().let { BrowserInstaller(address, AppHost.backups, it, it) }

    private fun install() = launch {
        val address = console.require()?.ftp
        val chosen = folder.require()
        pageError = if (startPage.isBlank() || Web.isAddress(startPage)) null else t("Enter an address that starts with http:// or https://.")
        if (address == null || chosen == null) return@launch
        pageError?.let {
            // The field can stand in a closed card.
            refuse(Texts.titled(t("Start page"), it))
            return@launch
        }
        val (installer, problem) = try {
            withContext(Dispatchers.IO) { installer(address).let { it to it.problem(method) } }
        } catch (error: Exception) {
            folder.error = describe(error)
            return@launch
        }
        folder.error = problem
        if (problem != null || !AppHost.dialogs.confirm(t("Install the web browser"), installer.question, t("Install"))) return@launch
        perform(info.name, JobKind.Console) {
            val (message, backup) = installer.install(method, startPage, it)
            ToolResult(message, files = listOfNotNull(backup?.folder))
        }
        backups.refresh()
    }

    private fun check() = launch {
        val address = console.require()?.ftp ?: return@launch
        perform(t(mark("name of a running job", "Check")), JobKind.Console) {
            val found = installer(address).check(it)
            ToolResult(found.message, if (found.isReady) ResultState.Good else ResultState.Warning)
        }
    }

    private fun restore() = launch {
        val address = console.require()?.ftp ?: return@launch
        val backup = backups.choose() ?: return@launch
        if (!AppHost.dialogs.confirm(t("Restore app.db"), BrowserInstaller.restoreQuestion(backup, address.host), t("Restore"), isDangerous = true)) return@launch
        perform(t(mark("name of a running job", "Restore a backup")), JobKind.Console) { ToolResult(BrowserInstaller.restore(address, backup, it)) }
    }

    @Composable
    override fun Page() {
        val isWide = LocalPageWidth.current >= WidePage
        ToolPage(this, hasPanel = isWide) {
            // Only the entry in app.db needs the care. The system app does not touch a database.
            if (method != BrowserMethod.System) Notice(BrowserInstaller.warning, AppIcons.TriangleExclamationPoint, palette.warn, palette.warnSoft)
            AppCard {
                ConsoleField(console, !isBusy)
                FolderInput(folder, t("Files of the browser"), origin(), !isBusy) { launch { checkFolder() } }
                files?.let { ReportLines(it) }
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    PrimaryButton(t("Install"), AppIcons.Globe, enabled = !isBusy) { install() }
                    SecondaryButton(t("Check the connection and the files"), AppIcons.ListChecks, enabled = !isBusy) { check() }
                }
                Hint(t("The check changes nothing on the console."))
            }
            if (!isWide) JobPanel(this@BrowserAppTool)
            ExpandCard(t("Options"), summary = Texts.titled(t("Method"), method.label)) {
                ChoiceInput(method, BrowserMethod.entries, { method = it; folder.error = null }, t("Method"), Modifier.fillMaxWidth(), method.help, !isBusy) { it.label }
                TextInput(
                    startPage,
                    { startPage = it; pageError = null },
                    t("Start page"),
                    placeholder = BrowserInstaller.START_PAGE,
                    help = t("Empty: the usual start page."),
                    error = pageError,
                    enabled = !isBusy,
                    keyboard = KeyboardOptions(autoCorrectEnabled = false, keyboardType = KeyboardType.Uri),
                )
            }
            BackupCard(backups, !isBusy) { restore() }
        }
    }
}
