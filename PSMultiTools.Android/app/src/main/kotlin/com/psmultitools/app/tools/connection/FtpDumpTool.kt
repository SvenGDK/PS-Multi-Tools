package com.psmultitools.app.tools.connection

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.KeyboardType
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.JobKind
import com.psmultitools.app.jobs.JobState
import com.psmultitools.app.jobs.ResultAction
import com.psmultitools.app.jobs.ResultState
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.shell.DialogChoice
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
import com.psmultitools.app.ui.IconAction
import com.psmultitools.app.ui.PortInput
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.SwitchRow
import com.psmultitools.app.ui.TextInput
import com.psmultitools.app.ui.ToolPage
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.Outcome
import com.psmultitools.core.OutcomeState
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.quietly
import com.psmultitools.core.net.RemotePath
import com.psmultitools.core.packages.Ps5DiscBackup
import com.psmultitools.core.ps5.DumpJob
import com.psmultitools.core.ps5.DumpSource
import com.psmultitools.core.ps5.GameDumper
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Copies games, discs, folders, decrypted programs and system libraries from a PS5 to this device. */
class FtpDumpTool(info: ToolInfo) : Tool(info) {
    private val console = ConsoleState(ConsoleId.PS5, ConsolePort.Ftp)

    /** The payload with the decrypted programs sends them itself, so this copy needs no FTP port. */
    private val sender = ConsoleState(ConsoleId.PS5)
    private var source by mutableStateOf(DumpSource.GameAndMetadata)
    private var folder by mutableStateOf("/data")
    private var folderError by mutableStateOf<String?>(null)
    private var port by mutableIntStateOf(AppHost.settings.value(PORT)?.toIntOrNull() ?: GameDumper.PROGRAM_PORT)
    private var portError by mutableStateOf<String?>(null)
    private val target = FolderState(TARGET)
    private var skipsComplete by mutableStateOf(false)
    private var isAsking by mutableStateOf(false)

    private fun changePort(value: Int?) {
        port = value ?: 0
        portError = null
        AppHost.settings.setValue(PORT, value?.toString())
    }

    /**
     * Asks before it replaces files, then copies.
     * @param present The folder of an earlier copy that has stopped. Its complete files stay.
     */
    private fun copy(present: StorageFolder? = null) = launch {
        if (isBusy || isAsking) return@launch
        val source = source
        val address = (if (source == DumpSource.Programs) sender else console).require()
        folderError = if (source == DumpSource.Folder && !folder.trim().startsWith("/")) t("Enter a folder such as {0}.", "/data") else null
        portError = if (source == DumpSource.Programs && port !in 1..65535) t("Enter a port from 1 to 65535.") else null
        if (address == null || folderError != null || portError != null) return@launch
        isAsking = true
        val copy = try {
            withContext(Dispatchers.IO) {
                val job = DumpJob(source, address.ftp, folder.trim(), present ?: target.folder, AppHost.output.open(), skipsComplete || present != null, port)
                job to job.question()
            }
        } catch (error: Exception) {
            showError(error)
            return@launch
        } finally {
            isAsking = false
        }
        val (job, question) = copy
        if (question != null && !AppHost.dialogs.confirm(t("Folder is not empty"), question, t("Replace files"), isDangerous = true)) return@launch
        val known = withContext(Dispatchers.IO) { folders(job.output).map { it.name } }
        perform(Texts.titled(info.name, source.label), JobKind.Console) { resultOf(job, job.run(it), it) }
        // "Continue" would leave out the files that the user wants to replace.
        if (question == null) offerToContinue(job, known)
    }

    private fun resultOf(job: DumpJob, outcome: Outcome, operation: Operation): ToolResult {
        val state = when (outcome.state) {
            OutcomeState.Good -> ResultState.Good
            OutcomeState.Warning -> ResultState.Warning
            OutcomeState.Bad -> ResultState.Bad
        }
        // The game on a disc is a package in several parts.
        val folder = outcome.files.firstOrNull() as? StorageFolder
        val hasParts = job.source == DumpSource.Disc && folder != null && AppHost.tools.find(DISC_TOOL) != null && Ps5DiscBackup.find(folder, operation).isNotEmpty()
        val actions = if (hasParts) listOf(ResultAction(t("Join the parts"), { AppIcons.Merge }) { AppHost.openTool(DISC_TOOL, listOf(folder)) }) else emptyList()
        return ToolResult(outcome.message, state, outcome.files, actions = actions)
    }

    /** A game has many gigabytes, so a copy that has stopped goes on in the same folder. */
    private suspend fun offerToContinue(job: DumpJob, known: List<String>) {
        val ended = this.job ?: return
        val stopped = result ?: return
        if (ended.state != JobState.Failed && ended.state != JobState.Cancelled) return
        val present = withContext(Dispatchers.IO) {
            val folder = job.target ?: folders(job.output).firstOrNull { it.name !in known } ?: return@withContext null
            if (folder.list().isNotEmpty()) return@withContext folder
            // The copy had nothing to do, for example because there is no disc in the drive.
            if (job.target == null) quietly { folder.delete() }
            null
        }
        if (present == null || !job.source.canContinue) return
        val again = {
            source = job.source
            folder = job.folder
            copy(present)
        }
        result = ToolResult(stopped.message, stopped.state, actions = listOf(ResultAction(t("Continue"), { AppIcons.RotateCw }) { again() }))
    }

    private fun folders(output: StorageFolder): List<StorageFolder> = (output.find("Dumps") as? StorageFolder)?.list().orEmpty().filterIsInstance<StorageFolder>()

    /** The folders that the FTP browser offers, so nobody has to type a long path. */
    private fun chooseFolder() = launch {
        val favorites = FtpFavorites(ConsoleId.PS5).paths.map { DialogChoice(it, RemotePath.nameOf(it), it, { AppIcons.Star }) }
        val places = FtpServer.of(ConsoleId.PS5).places.map { DialogChoice(it.path, it.name, it.path, { AppIcons.Folder }) }
        folder = AppHost.dialogs.choose(t("Frequently used folders"), favorites + places) ?: return@launch
        folderError = null
    }

    @Composable
    override fun Page() = ToolPage(this) {
        val isReady = !isBusy
        AppCard {
            ChoiceInput(
                source,
                DumpSource.entries,
                {
                    source = it
                    result = null
                    log.clear()
                },
                t("What to copy"),
                help = source.help,
                enabled = isReady,
            ) { it.label }
            if (source == DumpSource.Programs) {
                ConsoleField(sender, isReady)
                PortInput(port, ::changePort, t("Dumper port"), portError, enabled = isReady)
            } else {
                ConsoleField(console, isReady)
            }
            if (source == DumpSource.Folder) {
                TextInput(
                    folder,
                    {
                        folder = it
                        folderError = null
                    },
                    t("Folder on the PS5"),
                    placeholder = "/data",
                    error = folderError,
                    enabled = isReady,
                    isCode = true,
                    keyboard = KeyboardOptions(autoCorrectEnabled = false, keyboardType = KeyboardType.Uri),
                    trailing = { if (isReady) IconAction(AppIcons.FolderTree, t("Frequently used folders"), onClick = ::chooseFolder) },
                )
            }
        }
        ExpandCard(t("Target"), summary = target.folder?.location ?: "${AppHost.output.label}/Dumps") {
            FolderInput(target, t("Save to"), t("Empty: a new folder below Dumps in the download folder."), isReady, canClear = true) { if (it == null) AppHost.settings.setValue(TARGET, null) }
            if (source.canContinue) {
                SwitchRow(
                    skipsComplete,
                    { skipsComplete = it },
                    t("Leave out files that are already complete"),
                    help = t("Continues a copy that was interrupted. Files with the same size are not copied again."),
                    enabled = isReady,
                )
            }
        }
        PrimaryButton(t("Copy"), AppIcons.HardDriveDownload, Modifier.fillMaxWidth(), isReady && !isAsking) { copy() }
    }

    private companion object {
        const val PORT = "ps5.dump.port"
        const val TARGET = "ps5.dumps"

        /** Joins the parts of a package. */
        const val DISC_TOOL = "ps5.disc"
    }
}
