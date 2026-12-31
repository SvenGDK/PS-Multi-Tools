package com.psmultitools.app.tools.connection

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.unit.dp
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.JobKind
import com.psmultitools.app.jobs.JobState
import com.psmultitools.app.jobs.ResultAction
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.net.LocalNetworkPermissionException
import com.psmultitools.app.shell.DialogChoice
import com.psmultitools.app.storage.FileActions
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.ConsoleField
import com.psmultitools.app.ui.ConsolePort
import com.psmultitools.app.ui.ConsoleState
import com.psmultitools.app.ui.CopyAction
import com.psmultitools.app.ui.DetailList
import com.psmultitools.app.ui.GroupTitle
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.IconPlate
import com.psmultitools.app.ui.JobPanel
import com.psmultitools.app.ui.LinkButton
import com.psmultitools.app.ui.LocalPageWidth
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.SecondaryButton
import com.psmultitools.app.ui.Section
import com.psmultitools.app.ui.Text
import com.psmultitools.app.ui.ToolPage
import com.psmultitools.app.ui.WidePage
import com.psmultitools.app.ui.hasPanel
import com.psmultitools.app.ui.scrolledTo
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.DetailRow
import com.psmultitools.core.formats.FileInspector
import com.psmultitools.core.formats.FileKind
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.ps5.BundledPayload
import com.psmultitools.core.ps5.ErrorHistory
import com.psmultitools.core.ps5.PayloadFiles
import com.psmultitools.core.ps5.QuickAction
import com.psmultitools.core.ps5.StatusReader
import com.psmultitools.core.ps5.WebSrv
import com.psmultitools.core.text.t
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Reads data of a PS5 and its disc, and runs small actions: kstuff, firmware spoofer, error history, pages of websrv. */
class StatusTool(info: ToolInfo) : Tool(info) {
    private val address = ConsoleState(ConsoleId.PS5, ConsolePort.Payload)
    private var console by mutableStateOf(emptyList<DetailRow>())
    private var disc by mutableStateOf(emptyList<DetailRow>())

    private val files = KeptFiles("actions")

    /** Name of the file or address of the project that each payload comes from. The user decides before the first use. */
    private val sources = mutableStateMapOf<BundledPayload, String>()

    /** The card that has started the last job. Its progress and result stand directly below it. */
    private var place by mutableStateOf<Any>(ConsoleId.PS5)

    init {
        launch { QuickAction.entries.forEach { action -> action.payload?.let { own(it) } } }
    }

    // Data of the console and its disc.

    private fun readConsole() = launch {
        val host = start(ConsoleId.PS5)?.host ?: return@launch
        console = read(t("Connecting to the PS5"), console) { StatusReader.readConsole(host, it) }
        offerPayloads()
    }

    private fun readDisc() = launch {
        val ftp = start(DISC)?.ftp ?: return@launch
        disc = read(t("Reading the disc"), disc) { StatusReader.readDisc(ftp, it) }
    }

    /** Reads new values. When that fails, the old ones are out of date, for example because the disc is gone. */
    private suspend fun read(title: String, old: List<DetailRow>, work: (Operation) -> List<DetailRow>): List<DetailRow> {
        val before = job
        val rows = loadQuietly(title, JobKind.Console, work)
        return rows ?: if (job !== before && job?.state == JobState.Cancelled) old else emptyList()
    }

    /** After "Cancel" there is nothing to tell, because the job has only read something. */
    private suspend fun <T : Any> loadQuietly(title: String, kind: JobKind, work: (Operation) -> T): T? {
        val before = job
        val value = load(title, kind, work)
        // Without the permission for the network there is no new job, but a message.
        if (job !== before && job?.state == JobState.Cancelled) {
            log.clear()
            result = null
        }
        return value
    }

    /** The address for a new job, null when it is missing or a job is running. */
    private fun start(place: Any) = if (isBusy) null else {
        this.place = place
        result = null
        address.require()
    }

    /** The errors of shsrv and websrv ask for their payload. */
    private fun offerPayloads() {
        val failure = result ?: return
        if (job?.state != JobState.Failed || failure !== job?.result || AppHost.tools.find(SENDER) == null) return
        result = ToolResult(failure.message, failure.state, actions = listOf(ResultAction(t("Payload sender"), { AppIcons.Send }) { AppHost.openTool(SENDER) }))
    }

    // Quick actions.

    private fun run(action: QuickAction) = launch {
        val target = start(action) ?: return@launch
        val payload = action.payload
        val page = action.page
        when {
            payload != null -> {
                val own = own(payload)
                if (own != null || payload in sources) send(action, payload, own) else choose(action, payload, payload.missingTitle, sendsNext = true)
            }
            page != null -> {
                if (!AppHost.permissions.localNetwork()) {
                    showError(LocalNetworkPermissionException())
                    return@launch
                }
                val address = loadQuietly(t("Connecting"), JobKind.Short) { WebSrv.pageAddress(target.host, page) }
                if (address != null) FileActions.browse(address) else offerPayloads()
            }
            else -> clearErrors()
        }
    }

    private suspend fun clearErrors() {
        val target = address.require() ?: return
        val count = loadQuietly(t("Reading the file list"), JobKind.Console) { ErrorHistory.count(target.ftp, it) } ?: return
        val question = ErrorHistory.question(count, target.host)
        if (question == null) {
            result = ToolResult(ErrorHistory.emptyText)
        } else if (AppHost.dialogs.confirm(t("Clear the error history"), question, t("Clear"), isDangerous = true)) {
            perform(t("Deleting"), JobKind.Console) { ToolResult(ErrorHistory.clear(target.ftp, it)) }
        }
    }

    /** @param own The file that the user has chosen, null for the newest version of the project. */
    private suspend fun send(action: QuickAction, payload: BundledPayload, own: StorageFile?) {
        val target = address.require() ?: return
        if (perform(t("Sending {0}", payload.fileName), JobKind.Console) { ToolResult(action.send(own, target.host, target.payloadPort, AppHost.payloads, it)) } != null) return
        // An own file helps when the download has failed. This error names the project, a console that does not answer has another one.
        val failure = result ?: return
        if (own == null && job?.state == JobState.Failed && failure === job?.result && payload.repo.orEmpty() in failure.message) {
            result = ToolResult(failure.message, failure.state, actions = listOf(ResultAction(t("Choose file"), { AppIcons.FolderOpen }) { launch { chooseFile(action, payload, sendsNext = true) } }))
        }
    }

    // The files of the payloads.

    /** The file that the user has chosen for a payload. Null when there is none or when it is gone. */
    private suspend fun own(payload: BundledPayload): StorageFile? {
        val saved = AppHost.settings.value(payload.settingsKey)
        if (saved != null && saved.startsWith(PROJECT)) {
            sources[payload] = saved
            return null
        }
        val file = if (saved == null) null else withContext(Dispatchers.IO) { files.find(saved) }
        if (file == null) sources -= payload else sources[payload] = file.name
        return file
    }

    /** Asks where to get a payload. */
    private suspend fun choose(action: QuickAction, payload: BundledPayload, title: String, sendsNext: Boolean) {
        val repo = payload.repo
        if (repo == null) {
            if (!sendsNext || AppHost.dialogs.confirm(title, payload.missingText, t("Choose file"))) chooseFile(action, payload, sendsNext)
            return
        }
        val choices = listOf(DialogChoice(true, t("Download from GitHub"), icon = { AppIcons.CloudDownload }), DialogChoice(false, t("Choose file"), icon = { AppIcons.FolderOpen }))
        val isDownload = AppHost.dialogs.choose(title, choices, payload.missingText) ?: return
        if (!isDownload) {
            chooseFile(action, payload, sendsNext)
            return
        }
        remember(payload, PROJECT + repo, PROJECT + repo)
        if (sendsNext) send(action, payload, null)
    }

    private suspend fun remember(payload: BundledPayload, address: String, name: String) {
        val earlier = AppHost.settings.value(payload.settingsKey)
        AppHost.settings.setValue(payload.settingsKey, address)
        sources[payload] = name
        if (earlier != null && earlier != address) withContext(Dispatchers.IO) { files.forget(earlier) }
    }

    /** Lets the user choose the file for a payload and remembers it. */
    private suspend fun chooseFile(action: QuickAction, payload: BundledPayload, sendsNext: Boolean) {
        val chosen = AppHost.pickers.file() ?: return
        if (isBusy) return
        place = action
        log.clear()
        val (key, file) = try {
            withContext(Dispatchers.IO) {
                // The loader does not report a wrong file, so it would look like a success.
                val problem = PayloadFiles.warning(chosen, ConsoleId.PS5) ?: if (FileInspector.identify(chosen) == FileKind.Elf) null else t("{0} is not an ELF program.", chosen.name)
                if (problem != null) throw UserException(problem)
                files.keep(chosen)
            }
        } catch (error: Exception) {
            showError(error)
            return
        }
        result = null
        remember(payload, key, file.name)
        if (sendsNext) send(action, payload, file)
    }

    // The page.

    @Composable
    override fun Page() {
        val isWide = LocalPageWidth.current >= WidePage
        ToolPage(this, hasPanel = false, side = if (isWide) ({ Actions() }) else null) {
            AppCard {
                ConsoleField(address, !isBusy) {
                    console = emptyList()
                    disc = emptyList()
                }
            }
            DataCard(ConsoleId.PS5, t("Console"), t("Model, serial number, system software, temperatures and AuthID. Needs the shsrv payload."), console) {
                if (console.isEmpty()) {
                    PrimaryButton(t("Read"), AppIcons.Gauge, Modifier.fillMaxWidth(), !isBusy, ::readConsole)
                } else {
                    SecondaryButton(t("Read again"), AppIcons.RefreshCw, enabled = !isBusy, onClick = ::readConsole)
                }
            }
            DataCard(DISC, t("Disc in the drive"), t("Version and required system software of the inserted PS5 disc. Needs an FTP server on the console."), disc) {
                SecondaryButton(if (disc.isEmpty()) t("Read") else t("Read again"), if (disc.isEmpty()) AppIcons.Disc3 else AppIcons.RefreshCw, enabled = !isBusy, onClick = ::readDisc)
            }
            if (!isWide) Actions()
        }
    }

    /** Progress and result of a job below the card that has started it. */
    @Composable
    private fun Panel(owner: Any) {
        if (place == owner && hasPanel) Box(Modifier.scrolledTo(isBusy && job?.kind != JobKind.Short)) { JobPanel(this@StatusTool) }
    }

    @Composable
    private fun DataCard(owner: Any, title: String, help: String, rows: List<DetailRow>, button: @Composable () -> Unit) {
        Section(title, help = if (rows.isEmpty()) help else "", actions = { if (rows.isNotEmpty()) CopyAction { rows.joinToString("\n") { "${it.label}: ${it.value}" } } }) {
            if (rows.isNotEmpty()) DetailList(rows)
            button()
        }
        Panel(owner)
    }

    @Composable
    private fun Actions() {
        GroupTitle(t("Quick actions"))
        QuickAction.entries.forEach { action ->
            ActionCard(action)
            Panel(action)
        }
    }

    @Composable
    private fun ActionCard(action: QuickAction) = AppCard {
        val payload = action.payload
        val source = sources[payload]
        Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            IconPlate(iconOf(action), palette.accentText, palette.accentSoft)
            Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                Text(action.title, style = MaterialTheme.typography.titleMedium, color = palette.fg)
                Hint(action.help)
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            SecondaryButton(action.button, enabled = !isBusy, isDangerous = action == QuickAction.ClearErrors) { run(action) }
            if (payload != null && source != null) {
                Hint(source, Modifier.weight(1f), maxLines = 2)
                LinkButton(t("Change"), enabled = !isBusy) { launch { choose(action, payload, t("Choose {0}", payload.fileName), sendsNext = false) } }
            }
        }
    }

    private fun iconOf(action: QuickAction): ImageVector = when (action) {
        QuickAction.ToggleKstuff -> AppIcons.Zap
        QuickAction.SpoofFirmware -> AppIcons.CircleArrowUp
        QuickAction.ClearErrors -> AppIcons.Trash
        QuickAction.OpenStartPage -> AppIcons.ExternalLink
        QuickAction.OpenFileBrowser -> AppIcons.FolderTree
    }

    private companion object {
        const val DISC = "disc"
        const val SENDER = "payload.sender"

        /** Start of the address of a project. The app sends its newest version. */
        const val PROJECT = "github.com/"
    }
}
