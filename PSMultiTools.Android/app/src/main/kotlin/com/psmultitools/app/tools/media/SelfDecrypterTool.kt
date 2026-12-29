package com.psmultitools.app.tools.media

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.unit.dp
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.JobKind
import com.psmultitools.app.jobs.ResultState
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.tools.packages.WarningNotice
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.ChoiceInput
import com.psmultitools.app.ui.ConsoleField
import com.psmultitools.app.ui.ConsolePort
import com.psmultitools.app.ui.ConsoleState
import com.psmultitools.app.ui.CopyAction
import com.psmultitools.app.ui.FileInput
import com.psmultitools.app.ui.FileState
import com.psmultitools.app.ui.Gap
import com.psmultitools.app.ui.Heading
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.LogLines
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.ProgressCard
import com.psmultitools.app.ui.ResultCard
import com.psmultitools.app.ui.ToolPage
import com.psmultitools.app.ui.onlyFiles
import com.psmultitools.app.ui.windowHeight
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.downloads.DownloadEntry
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.describe
import com.psmultitools.core.net.PayloadSession
import com.psmultitools.core.ps5.GitHubReleases
import com.psmultitools.core.ps5.PayloadFiles
import com.psmultitools.core.ps5.PayloadStore
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import java.io.IOException

/** Sends a decrypter or dumper payload to the PS5 and shows what it prints. */
internal class SelfDecrypterTool(info: ToolInfo) : Tool(info) {
    private val console = ConsoleState(ConsoleId.PS5, ConsolePort.Payload)
    private val file = FileState()

    /** Title of a payload in the download list, or [OWN_FILE]. */
    private var choice by mutableStateOf(AppHost.settings.value(CHOICE).orEmpty())

    /** Why the file of the user may not work, null when nothing is wrong. */
    private var warning by mutableStateOf<String?>(null)

    /** The decrypters and dumpers of the download list. */
    private val known: List<DownloadEntry> get() = AppHost.catalog.of(ConsoleId.PS5).filter { it.repo in PROJECTS && it.asset != null }

    /** Null for a file of the user. */
    private val chosen: DownloadEntry? get() = if (choice == OWN_FILE) null else known.let { list -> list.firstOrNull { it.title == choice } ?: list.firstOrNull { it.repo == PROJECTS[0] } }

    override fun open(files: List<StorageEntry>) {
        val payload = files.onlyFiles().firstOrNull() ?: return
        if (!isFree()) return
        choice = OWN_FILE
        file.set(payload)
        inspect(payload)
    }

    private fun choose(entry: DownloadEntry?) {
        choice = entry?.title ?: OWN_FILE
        AppHost.settings.setValue(CHOICE, choice)
    }

    private fun inspect(payload: StorageFile) = launch {
        warning = null
        val found = withContext(Dispatchers.IO) {
            try {
                PayloadFiles.warning(payload, ConsoleId.PS5)
            } catch (error: IOException) {
                describe(error)
            }
        }
        if (file.file === payload) warning = found
    }

    private fun start() = launch {
        val address = console.require()
        val entry = chosen
        val own = if (entry == null) file.require() else null
        if (address == null || entry == null && own == null) return@launch
        perform(t("Running the payload"), JobKind.Console) { operation ->
            val payload = own ?: download(entry!!, operation)
            var isSent = false
            val output = try {
                payload.open().use { source ->
                    PayloadSession.run(address.host, address.payloadPort, payload.name, SentSource(source) { isSent = true }, operation, operation::log)
                }
            } catch (error: CancellationException) {
                // The payload does not notice when the user has stopped to listen.
                if (isSent) return@perform ToolResult(Texts.sentences(t("Canceled."), t("The payload may still run on the console.")), ResultState.Warning)
                throw error
            }
            when {
                output.contains(FINISHED, ignoreCase = true) -> ToolResult(t("The dump is complete. The files are on the console or on its USB drive."))
                output.isBlank() -> ToolResult(t("The payload was sent and ended without output."), ResultState.Warning)
                else -> ToolResult(t("The payload ended without reporting a complete dump. See the log."), ResultState.Warning)
            }
        }
    }

    /** A release has several decrypters, and the store looks for one payload in a release. So each of them has a folder of its own. */
    private fun download(entry: DownloadEntry, operation: Operation): StorageFile {
        val asset = entry.asset.orEmpty()
        val folder = File(AppHost.context.cacheDir, "Payloads/${FileNames.clean(FileNames.stem(asset))}").apply { mkdirs() }
        return PayloadStore(DiskFolder(folder), GitHubReleases(AppHost.resolver)).get(entry.repo.orEmpty(), asset, operation)
    }

    @Composable
    override fun Page() {
        ToolPage(this, hasPanel = false, side = if (isBusy || result?.isEmpty == false || hasLog) ({ Output() }) else null) {
            AppCard {
                ConsoleField(console, !isBusy)
                Hint(t("Start a payload loader on the console first. The page listens until the payload ends. \"Cancel\" closes the connection."))
            }
            AppCard {
                val chosen = chosen
                ChoiceInput(chosen, known + null, ::choose, t("Payload"), enabled = !isBusy) { if (it == null) t("Your own file") else t(it.title) }
                if (chosen == null) {
                    FileInput(file, t("File"), t("For example ps5-self-decrypter.elf. It saves its files on the console or on a USB drive."), !isBusy) { it?.let(::inspect) }
                    warning?.let { WarningNotice(it) }
                } else {
                    Hint(t("Downloads the newest version from GitHub and sends it to the ELF loader. It is kept for the next time."))
                }
                PrimaryButton(t("Send and show output"), AppIcons.Send, Modifier.fillMaxWidth(), !isBusy, ::start)
            }
        }
    }

    /** False when the log only repeats the result. */
    private val hasLog: Boolean
        get() {
            val line = log.lines.singleOrNull() ?: return log.lines.isNotEmpty()
            return line != t("Canceled.") && line != t("Error: {0}", result?.message.orEmpty())
        }

    /** Like the usual panel of a tool, but the log is always open and in sight, because the output is what the user waits for. */
    @OptIn(ExperimentalFoundationApi::class)
    @Composable
    private fun Output() {
        val job = job
        // A job that is over does not move a page that was just opened.
        val old = remember { job?.takeIf { !it.isActive } }
        val view = remember { BringIntoViewRequester() }
        val focus = LocalFocusManager.current
        var height by remember { mutableIntStateOf(0) }
        LaunchedEffect(job) { if (job?.isActive == true) focus.clearFocus() }
        // The log grows with its first lines.
        LaunchedEffect(job, height) { if (job != null && job !== old && (job.isActive || result != null)) view.bringIntoView() }
        Column(Modifier.bringIntoViewRequester(view).onSizeChanged { height = it.height }, Arrangement.spacedBy(Gap)) {
            if (job != null && job.isActive) ProgressCard(job, ::cancel)
            result?.takeIf { !it.isEmpty }?.let { ResultCard(it) { result = null } }
            if (hasLog) {
                AppCard(spacing = 8.dp) {
                    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                        Heading(t(mark("the messages of a tool", "Log")), Modifier.weight(1f))
                        CopyAction(log::toText)
                    }
                    // Leaves room for the title bar and the card with the progress.
                    LogLines(log, Modifier.heightIn(max = (windowHeight() - 330.dp).coerceIn(120.dp, 480.dp)))
                }
            }
        }
    }

    private companion object {
        const val CHOICE = "ps5.self.payload"
        const val OWN_FILE = "file"
        const val FINISHED = "Dump Complete!"

        /** Projects whose payloads tell what they do. The first one is the usual choice. */
        val PROJECTS = listOf("idlesauce/PS5-SELF-Decrypter", "EchoStretch/ps5-app-dumper")
    }
}

/** A payload that tells when its last byte is on the way. */
private class SentSource(private val source: RandomSource, private val onEnd: () -> Unit) : RandomSource by source {
    override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int = source.read(position, buffer, offset, count).also { if (position + it >= size) onEnd() }
}
