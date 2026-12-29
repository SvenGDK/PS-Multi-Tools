package com.psmultitools.app.tools.consoles

import android.content.Intent
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.movableContentOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.core.net.toUri
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.JobKind
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.storage.DocumentPlace
import com.psmultitools.app.storage.Documents
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.ChoiceInput
import com.psmultitools.app.ui.ConsoleField
import com.psmultitools.app.ui.ConsolePort
import com.psmultitools.app.ui.ConsoleState
import com.psmultitools.app.ui.FileInput
import com.psmultitools.app.ui.FileState
import com.psmultitools.app.ui.FolderInput
import com.psmultitools.app.ui.FolderState
import com.psmultitools.app.ui.Heading
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.IconPlate
import com.psmultitools.app.ui.JobPanel
import com.psmultitools.app.ui.LocalPageWidth
import com.psmultitools.app.ui.PortInput
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.SecondaryButton
import com.psmultitools.app.ui.Section
import com.psmultitools.app.ui.TextInput
import com.psmultitools.app.ui.ToolPage
import com.psmultitools.app.ui.WidePage
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.describe
import com.psmultitools.core.io.quietly
import com.psmultitools.core.ps5.BundledPayload
import com.psmultitools.core.ps5.GitHubReleases
import com.psmultitools.core.ps5.PayloadFiles
import com.psmultitools.core.ps5.UpdateBlocker
import com.psmultitools.core.ps5.YouTubeData
import com.psmultitools.core.ps5.YouTubeTask
import com.psmultitools.core.ps5.YouTubeToolbox
import com.psmultitools.core.text.t
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.util.Locale

/** Everything around the YouTube app with Y2JB: its data file, the update for USB, installing the app again and sending payloads. */
class YouTubeTool(info: ToolInfo) : Tool(info) {
    private val toolbox by lazy { YouTubeToolbox(AppHost.payloads, GitHubReleases(AppHost.resolver)) }
    private val ftp = ConsoleState(ConsoleId.PS5, ConsolePort.Ftp)
    private val loader = ConsoleState(ConsoleId.PS5, ConsolePort.Payload)
    private val host = ConsoleState(ConsoleId.PS5)

    /** The open card. */
    private var task by mutableStateOf<YouTubeTask?>(null)

    /** The task of the last job. Its progress and result stand below its card. */
    private var started by mutableStateOf(YouTubeTask.entries.first())
    private var source by mutableStateOf(YouTubeData.Autoloader)
    private val dataFile = FileState()
    private var titleId by mutableStateOf(UpdateBlocker.YOUTUBE_ID)
    private var titleError by mutableStateOf<String?>(null)
    private val drive = FolderState("ps5.usb")
    private var packageAddress by mutableStateOf("")
    private var packageError by mutableStateOf<String?>(null)
    private val payload = FileState()
    private val lapse = FileState()
    private var lapsePort by mutableStateOf<Int?>(AppHost.settings.value(LAPSE_PORT)?.toIntOrNull() ?: PayloadFiles.Y2JB_PORT)
    private var portError by mutableStateOf<String?>(null)

    override fun onShown() {
        val saved = AppHost.settings.value(BundledPayload.Lapse.settingsKey)
        if (saved == null || lapse.file != null) return
        launch {
            // The file can be gone. Then the user chooses it again.
            val file = withContext(Dispatchers.IO) { runCatching { Documents.file(AppHost.context, saved.toUri()) }.getOrNull()?.takeIf { it.size > 0 } }
            if (file != null && lapse.file == null) lapse.set(file)
        }
    }

    private fun rememberLapse(file: StorageFile?) {
        val uri = (file as? DocumentPlace)?.fileUri
        if (uri != null) quietly { AppHost.context.contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION) }
        AppHost.settings.setValue(BundledPayload.Lapse.settingsKey, uri?.toString())
    }

    private fun start(chosen: YouTubeTask) = launch {
        if (isBusy) return@launch
        // The result of the job before it would stand below the wrong card.
        result = null
        log.clear()
        started = chosen
        when (chosen) {
            YouTubeTask.ReplaceData -> replaceData()
            YouTubeTask.SaveUpdate -> saveUpdate()
            YouTubeTask.Reinstall -> reinstall()
            YouTubeTask.SendLapse -> sendLapse()
            YouTubeTask.SendEtaHen -> {
                val address = loader.require() ?: return@launch
                perform(chosen.jobName, JobKind.Console) { ToolResult(toolbox.sendEtaHen(address.host, address.payloadPort, it)) }
            }
            YouTubeTask.SendOwn -> {
                val address = loader.require()
                val file = payload.require()
                if (address != null && file != null) perform(chosen.jobName, JobKind.Console) { ToolResult(toolbox.send(file, address.host, address.payloadPort, it)) }
            }
        }
    }

    private suspend fun replaceData() {
        val address = ftp.require()
        titleError = UpdateBlocker.checkTitleId(titleId)
        val own = if (source == YouTubeData.OwnFile) dataFile.require() else null
        if (address == null || titleError != null || source == YouTubeData.OwnFile && own == null) return
        val id = titleId.trim().uppercase(Locale.ROOT)
        if (!AppHost.dialogs.confirm(YouTubeTask.ReplaceData.label, toolbox.replaceQuestion(id, address.host), t("Replace"))) return
        val from = source
        perform(YouTubeTask.ReplaceData.jobName, JobKind.Console) { ToolResult(toolbox.replaceData(from, own, id, address.ftp, it)) }
    }

    private suspend fun saveUpdate() {
        val folder = drive.require() ?: return
        val question = try {
            withContext(Dispatchers.IO) { toolbox.saveQuestion(folder) }
        } catch (error: Exception) {
            refuse(describe(error))
            return
        }
        if (question != null && !AppHost.dialogs.confirm(t("Replace the update"), question, t("Replace"))) return
        perform(YouTubeTask.SaveUpdate.jobName) {
            val (message, file) = toolbox.saveUpdate(folder, it)
            ToolResult(message, files = listOf(file))
        }
    }

    private suspend fun reinstall() {
        val address = host.require()
        val link = try {
            YouTubeToolbox.packageAddress(packageAddress, AppHost.downloadServer)
        } catch (error: UserException) {
            packageError = error.message
            return
        }
        if (address == null || !AppHost.dialogs.confirm(YouTubeTask.Reinstall.label, toolbox.reinstallQuestion(address.host), t("Install"))) return
        perform(YouTubeTask.Reinstall.jobName, JobKind.Console) { ToolResult(toolbox.reinstall(link, address.host, it)) }
    }

    private suspend fun sendLapse() {
        val address = host.require()
        val file = lapse.require()
        val port = lapsePort ?: 0
        portError = if (port in 1..65535) null else t("Enter a port from 1 to 65535.")
        if (address != null && file != null && portError == null) perform(YouTubeTask.SendLapse.jobName, JobKind.Console) { ToolResult(toolbox.send(file, address.host, port, it)) }
    }

    private fun openBlocker() {
        val id = titleId.trim().uppercase(Locale.ROOT)
        AppHost.openTool(UpdateBlocker.TOOL_ID)
        val page = AppHost.tools.find(UpdateBlocker.TOOL_ID)?.let(AppHost.tools::page) as? AppDatabaseTool
        page?.use(if (UpdateBlocker.isTitleId(id)) id else UpdateBlocker.YOUTUBE_ID)
    }

    @Composable
    override fun Page() {
        val isWide = LocalPageWidth.current >= WidePage
        // The same panel goes from card to card. A new one would not know that the job is new, and would not move into view.
        val panel = remember { movableContentOf { JobPanel(this) } }
        ToolPage(this, hasPanel = isWide) {
            YouTubeTask.entries.forEach { entry ->
                TaskCard(entry)
                if (!isWide && entry == started) panel()
            }
            Section(t("Block updates"), help = YouTubeToolbox.updateNote) { SecondaryButton(t("Block YouTube updates"), AppIcons.Shield) { openBlocker() } }
        }
    }

    /** One of the tasks. A tap on its title opens the steps and the fields. */
    @Composable
    private fun TaskCard(entry: YouTubeTask) {
        val isOpen = entry == task
        val scope = rememberCoroutineScope()
        val card = remember { BringIntoViewRequester() }
        val title = remember { BringIntoViewRequester() }
        fun toggle() {
            task = if (isOpen) null else entry
            if (isOpen) return
            scope.launch {
                // The open card closes at the same time. The next two frames show where this one stands then.
                repeat(2) { withFrameNanos {} }
                card.bringIntoView()
                title.bringIntoView()
            }
        }
        AppCard(Modifier.bringIntoViewRequester(card), padding = PaddingValues(0.dp), spacing = 0.dp) {
            Row(
                Modifier
                    .bringIntoViewRequester(title)
                    .fillMaxWidth()
                    .clickable(onClickLabel = if (isOpen) t("Close") else t("Open"), role = Role.Button, onClick = ::toggle)
                    .heightIn(min = 64.dp)
                    .padding(horizontal = 16.dp, vertical = 12.dp),
                Arrangement.spacedBy(14.dp),
                Alignment.CenterVertically,
            ) {
                IconPlate(iconOf(entry), palette.accentText, palette.accentSoft, 38.dp)
                Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                    Heading(entry.label)
                    if (!isOpen) Hint(entry.help, maxLines = 3)
                }
                Icon(if (isOpen) AppIcons.ChevronUp else AppIcons.ChevronDown, null, Modifier.size(20.dp), palette.fgDim)
            }
            if (isOpen) {
                Column(Modifier.padding(start = 16.dp, end = 16.dp, top = 2.dp, bottom = 16.dp), Arrangement.spacedBy(14.dp)) {
                    Steps(stepsOf(entry))
                    Fields(entry)
                    PrimaryButton(entry.button, if (entry == YouTubeTask.SaveUpdate) AppIcons.Download else iconOf(entry), Modifier.fillMaxWidth(), !isBusy) { start(entry) }
                }
            }
        }
    }

    @Composable
    private fun Fields(entry: YouTubeTask) {
        when (entry) {
            YouTubeTask.ReplaceData -> {
                ConsoleField(ftp, !isBusy)
                ChoiceInput(source, YouTubeData.entries, { source = it }, t("Data file"), Modifier.fillMaxWidth(), source.help, !isBusy, { it.help }) { it.label }
                if (source == YouTubeData.OwnFile) FileInput(dataFile, "download0.dat", enabled = !isBusy)
                TextInput(
                    titleId,
                    { titleId = it.take(9); titleError = null },
                    t("Title ID of YouTube"),
                    help = t("PPSA01650, PPSA01651 or PPSA01652, depending on the region of the app."),
                    error = titleError,
                    enabled = !isBusy,
                    isCode = true,
                    keyboard = KeyboardOptions(KeyboardCapitalization.Characters, autoCorrectEnabled = false),
                )
            }
            YouTubeTask.SaveUpdate -> FolderInput(drive, t("USB drive"), t("Choose the drive itself, not a folder on it."), !isBusy)
            YouTubeTask.Reinstall -> {
                ConsoleField(host, !isBusy)
                TextInput(
                    packageAddress,
                    { packageAddress = it; packageError = null },
                    t("Address of the YouTube package"),
                    placeholder = "https://",
                    help = YouTubeToolbox.packageHelp(AppHost.downloadServer),
                    error = packageError,
                    enabled = !isBusy,
                    keyboard = KeyboardOptions(autoCorrectEnabled = false, keyboardType = KeyboardType.Uri),
                )
            }
            YouTubeTask.SendLapse -> {
                ConsoleField(host, !isBusy)
                PortInput(
                    lapsePort ?: 0,
                    {
                        lapsePort = it
                        portError = null
                        AppHost.settings.setValue(LAPSE_PORT, it?.toString())
                    },
                    t("Lapse port"),
                    portError,
                    enabled = !isBusy,
                )
                FileInput(lapse, BundledPayload.Lapse.fileName, t("This file was part of PS Multi Tools 16. Choose your copy once. The app remembers it."), !isBusy, onChange = ::rememberLapse)
            }
            YouTubeTask.SendEtaHen -> {
                ConsoleField(loader, !isBusy)
                Hint(YouTubeToolbox.loaderNote)
            }
            YouTubeTask.SendOwn -> {
                FileInput(payload, t("Payload"), enabled = !isBusy)
                ConsoleField(loader, !isBusy)
                Hint(YouTubeToolbox.loaderNote)
            }
        }
    }

    private fun iconOf(entry: YouTubeTask): ImageVector = when (entry) {
        YouTubeTask.ReplaceData -> AppIcons.Replace
        YouTubeTask.SaveUpdate -> AppIcons.Usb
        YouTubeTask.Reinstall -> AppIcons.PackagePlus
        YouTubeTask.SendLapse, YouTubeTask.SendEtaHen, YouTubeTask.SendOwn -> AppIcons.Send
    }

    private fun stepsOf(entry: YouTubeTask): List<String> = when (entry) {
        YouTubeTask.ReplaceData -> listOf(
            t("Close YouTube on the PS5 and start an FTP server, for example etaHEN or the ftpsrv payload."),
            t("Choose the new data file and replace the old one."),
            t("Start YouTube on the PS5."),
        )
        YouTubeTask.SaveUpdate -> listOf(
            t("Connect a USB drive to this device and choose it."),
            t("Save the newest update of the Y2JB autoloader to the drive."),
            t("Put the drive into the PS5 and start YouTube, which installs the update."),
        )
        YouTubeTask.Reinstall -> listOf(
            t("Turn on the Direct Package Installer V2 in the toolbox of etaHEN (Services)."),
            t("Install the package. The PS5 downloads it by itself."),
        )
        YouTubeTask.SendLapse -> listOf(
            t("Start YouTube with Y2JB on the PS5."),
            t("Wait until YouTube shows that it is waiting for a payload, and on which port."),
            t("Enter this port and send Lapse."),
        )
        YouTubeTask.SendEtaHen -> listOf(
            t("Start the ELF loader on the PS5."),
            t("Send etaHEN. The newest version comes from GitHub, and the app keeps it for the next time."),
        )
        YouTubeTask.SendOwn -> listOf(
            t("Start the ELF loader on the PS5."),
            t("Choose the payload and send it."),
        )
    }

    private companion object {
        const val LAPSE_PORT = "ps5.youtube.lapse"
    }
}
