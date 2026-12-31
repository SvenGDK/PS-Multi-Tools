package com.psmultitools.app.tools.connection

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.JobKind
import com.psmultitools.app.jobs.JobState
import com.psmultitools.app.jobs.ResultState
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.ChoiceInput
import com.psmultitools.app.ui.ChooseFiles
import com.psmultitools.app.ui.ConsoleField
import com.psmultitools.app.ui.ConsoleState
import com.psmultitools.app.ui.ErrorText
import com.psmultitools.app.ui.ExpandCard
import com.psmultitools.app.ui.GameIcon
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.IconAction
import com.psmultitools.app.ui.JobBar
import com.psmultitools.app.ui.LinkButton
import com.psmultitools.app.ui.LocalPageWidth
import com.psmultitools.app.ui.LogCard
import com.psmultitools.app.ui.Notice
import com.psmultitools.app.ui.NumberInput
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.ResultCard
import com.psmultitools.app.ui.SecondaryButton
import com.psmultitools.app.ui.Section
import com.psmultitools.app.ui.SwitchRow
import com.psmultitools.app.ui.Text
import com.psmultitools.app.ui.ToolPage
import com.psmultitools.app.ui.WidePage
import com.psmultitools.app.ui.flush
import com.psmultitools.app.ui.onlyFiles
import com.psmultitools.app.ui.open
import com.psmultitools.app.ui.readFiles
import com.psmultitools.app.ui.scrolledTo
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.install.FoundInstaller
import com.psmultitools.core.install.InstallerFinder
import com.psmultitools.core.install.InstallerKind
import com.psmultitools.core.install.PackageQueue
import com.psmultitools.core.install.PackageReader
import com.psmultitools.core.install.PkgServer
import com.psmultitools.core.install.ReceiverStarter
import com.psmultitools.core.install.SendItem
import com.psmultitools.core.install.SendPackage
import com.psmultitools.core.install.SendState
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.describe
import com.psmultitools.core.net.Connections
import com.psmultitools.core.net.Web
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.IOException

/** Sends packages to a PS4 or PS5. The console loads them from this device while the user does something else. */
class SenderTool(info: ToolInfo) : Tool(info) {
    private val console = ConsoleState(listOf(ConsoleId.PS5, ConsoleId.PS4))
    private val queue = PackageQueue(log::add)

    /** Null: the app finds out what the console offers. */
    private var installer by mutableStateOf<InstallerKind?>(null)
    private var port by mutableStateOf<Int?>(AppHost.settings.value(PORT)?.toIntOrNull() ?: PkgServer.DEFAULT_PORT)
    private var isRelaying by mutableStateOf(AppHost.settings.value(RELAY) == "true")

    /** Number of selections whose packages are being read. */
    private var reading by mutableIntStateOf(0)
    private val isReading get() = reading > 0

    /** The first package of the last addition. The page scrolls to it. */
    private var newest by mutableStateOf<SendItem?>(null)

    private var packagesError by mutableStateOf<String?>(null)

    /** What the last test has found. Null before the first one. */
    private var status by mutableStateOf<Status?>(null)

    private class Status(val isReady: Boolean, val text: String)

    override fun useConsole(console: ConsoleId) {
        if (!isBusy) this.console.choose(console)
    }

    override fun open(files: List<StorageEntry>) = launch {
        val found = read { PackageReader.fromFiles(files.onlyFiles(), Operation()) }
        add(found.packages, found.problems)
    }

    /** Adds a package from the internet. */
    fun openAddress(address: String) = launch {
        try {
            add(listOf(read { PackageReader.fromAddress(address, isRelaying, Operation()) }))
        } catch (error: Exception) {
            // The console can reach servers in the home network that this device does not see at the moment.
            val canTry = !isRelaying && (error is IOException || error.cause is IOException)
            if (!canTry) add(emptyList(), listOf(describe(error)))
            else if (AppHost.dialogs.confirm(t("The address does not answer"), Texts.sentences(describe(error), t("The console can still try to download the package.")), t("Send anyway"))) add(listOf(PackageReader.unknown(address)))
        }
    }

    private suspend fun <T> read(block: () -> T): T {
        reading++
        try {
            return withContext(Dispatchers.IO) { block() }
        } finally {
            reading--
        }
    }

    private fun add(packages: List<SendPackage>, problems: List<String> = emptyList()) {
        val known = queue.items.value.toSet()
        queue.add(packages)
        queue.items.value.firstOrNull { it !in known }?.let {
            newest = it
            packagesError = null
        }
        // A PS4 cannot install packages of the PS5, but the other way round works.
        if (packages.any { it.isForPs5 } && console.console == ConsoleId.PS4 && !isBusy) console.choose(ConsoleId.PS5)
        if (problems.isNotEmpty()) result = ToolResult(problems.joinToString("\n"), ResultState.Bad)
    }

    private fun askForAddress() = launch {
        val address = AppHost.dialogs.prompt(t("Add a web address"), t("Address of the package"), "https://", t("Add"), t("The console loads the package from this address.")) {
            if (Web.isAddress(it.trim())) null else t("Enter an address that starts with http:// or https://.")
        } ?: return@launch
        openAddress(address.trim())
    }

    /** Asks the console what it offers, without sending anything. */
    private fun check() = launch {
        val address = console.require() ?: return@launch
        status = null
        val kind = installer
        val found = load(t("Searching for an installer"), JobKind.Console) { find(address.host, console.console, it) } ?: return@launch
        val match = found.filter { kind == null || it.kind == kind }.ifEmpty { listOfNotNull(if (canStartReceiver(address.host)) startReceiver(address.host) else null) }
        status = when {
            match.isNotEmpty() -> Status(true, t("Ready: {0}", Texts.listOf(match.map { it.kind.label })))
            console.console == ConsoleId.PS4 && (kind == null || kind == InstallerKind.GoldHen) ->
                Status(false, Texts.sentences(if (kind == null) t("The Remote Package Installer does not answer.") else null, t("A test of GoldHEN is not possible, because it turns its BinLoader off after every connection."), InstallerKind.GoldHen.help))
            else -> Status(false, adviceFor(console.console, kind))
        }
    }

    private fun find(host: String, console: ConsoleId, operation: Operation): List<FoundInstaller> {
        operation.begin(t("Searching for an installer"))
        return InstallerFinder.find(host, console, operation)
    }

    private fun adviceFor(console: ConsoleId, kind: InstallerKind?): String = when {
        kind != null -> Texts.sentences(t("{0} does not answer.", kind.label), kind.help)
        console == ConsoleId.PS4 -> Texts.sentences(t("No installer answers on the PS4."), InstallerKind.RemoteInstaller.help)
        else -> Texts.sentences(t("No installer answers on the PS5."), InstallerKind.EtaHen2.help)
    }

    private fun send() = launch {
        val address = console.require()
        val waiting = queue.items.value.filter { it.progress.value.state == SendState.Waiting }
        packagesError = if (waiting.isEmpty()) t("Add at least one file.") else null
        if (address == null || waiting.isEmpty()) return@launch
        val ownPort = port?.takeIf { it in PORTS }
        if (ownPort == null) {
            result = ToolResult(portError, ResultState.Bad)
            return@launch
        }
        log.clear()
        val installer = choose(address.host) ?: return@launch
        status = null
        val before = job
        val title = if (waiting.size == 1) t("Sending {0}", waiting[0].content.title) else t("Sending packages")
        perform(title, JobKind.Console, keepLog = true) { operation ->
            operation.log(installer.kind.label)
            val own = Connections.addressTowards(address.host) ?: throw UserException(t("This device has no network connection. Connect it to the Wi-Fi network that the console uses."))
            summary(queue.run(address.host, installer, own, ownPort, operation))
        }
        // The list shows which packages were canceled.
        if (job !== before && job?.state == JobState.Cancelled) result = null
    }

    private fun summary(items: Set<SendItem>): ToolResult {
        val done = items.count { it.progress.value.state == SendState.Done }
        val failed = items.count { it.progress.value.state == SendState.Failed }
        val text = t(done, "The console has received {0} package. Its notifications show the end of the installation.", "The console has received {0} packages. Its notifications show the end of each installation.", done)
        return when {
            done + failed == 0 -> ToolResult(t("Canceled"), ResultState.Warning)
            failed == 0 -> ToolResult(text)
            done == 0 -> ToolResult(t(failed, "{0} package failed.", "{0} packages failed.", failed), ResultState.Bad)
            else -> ToolResult(Texts.sentences(text, t(failed, "{0} package failed.", "{0} packages failed.", failed)), ResultState.Warning)
        }
    }

    private fun retry(item: SendItem) {
        queue.retry(item)
        if (!isBusy) send()
    }

    /** The installer for this transfer. Null when there is none, then the page says what to do. */
    private suspend fun choose(host: String): FoundInstaller? {
        val kind = installer
        if (kind != null && kind != InstallerKind.RemoteInstaller && kind != InstallerKind.Receiver) return FoundInstaller(kind)
        val target = console.console
        val found = load(t("Searching for an installer"), JobKind.Console) { find(host, target, it) } ?: return null
        found.firstOrNull { kind == null || it.kind == kind }?.let { return it }
        if (target == ConsoleId.PS4 && kind == null) return FoundInstaller(InstallerKind.GoldHen)
        if (canStartReceiver(host)) return startReceiver(host)
        result = ToolResult(adviceFor(target, kind), ResultState.Bad)
        return null
    }

    /** The PS5 runs an ELF loader and the user has not chosen another installer. */
    private suspend fun canStartReceiver(host: String): Boolean =
        console.console == ConsoleId.PS5 && (installer == null || installer == InstallerKind.Receiver) && withContext(Dispatchers.IO) { ReceiverStarter.canStart(host) }

    /** The PS5 runs an ELF loader but no installer. The app brings one along. */
    private suspend fun startReceiver(host: String): FoundInstaller? {
        val isAllowed = AppHost.dialogs.confirm(
            t("Start the receiver?"),
            t("No installer answers on the PS5, but its ELF loader does. PS Multi Tools can start the receiver of the project pkg-sender there. It runs until you restart the PS5."),
            t("Start"),
        )
        return if (isAllowed) load(t("Starting the receiver on the PS5"), JobKind.Console) { ReceiverStarter.start(host, it) } else null
    }

    private fun startReceiver() = launch {
        val address = console.require() ?: return@launch
        load(t("Starting the receiver on the PS5"), JobKind.Console) { ReceiverStarter.start(address.host, it) } ?: return@launch
        status = Status(true, t("Ready: {0}", InstallerKind.Receiver.label))
    }

    private fun remove(item: SendItem) = launch { withContext(Dispatchers.IO) { queue.remove(item) } }

    private fun pause(item: SendItem) = launch {
        withContext(Dispatchers.IO) { runCatching { if (item.progress.value.state == SendState.Paused) queue.resume(item, Operation()) else queue.pause(item, Operation()) } }.onFailure(::showError)
    }

    @Composable
    override fun Page() {
        val items by queue.items.collectAsStateWithLifecycle()
        val isWide = LocalPageWidth.current >= WidePage
        ToolPage(this, hasPanel = false, side = if (isWide) ({ Packages(items) }) else null) {
            ConsoleCard()
            if (!isWide) Packages(items)
            Options()
        }
        // Another console has other installers.
        LaunchedEffect(console.console, console.host) {
            status = null
            if (installer?.console != console.console) installer = null
        }
    }

    @Composable
    private fun ConsoleCard() = Section(t("Console")) {
        ConsoleField(console, enabled = !isBusy)
        status?.let { Notice(it.text, if (it.isReady) AppIcons.CircleCheck else AppIcons.Info, if (it.isReady) palette.ok else palette.warn, if (it.isReady) palette.okSoft else palette.warnSoft) }
        LinkButton(t("Check the installer"), AppIcons.PlugZap, Modifier.flush(), !isBusy && console.host.isNotEmpty(), ::check)
    }

    @OptIn(ExperimentalLayoutApi::class)
    @Composable
    private fun Packages(items: List<SendItem>) {
        val picker = rememberLauncherForActivityResult(ChooseFiles) { uris -> readFiles(uris, { result = ToolResult(it, ResultState.Bad) }, ::open) }
        val waiting = items.filter { it.progress.collectAsStateWithLifecycle().value.state == SendState.Waiting }
        val first = remember { newest }
        Section(t("Packages"), help = if (items.isEmpty()) t("Add .pkg files from this device, a USB drive or a network folder. The app sorts the game, its update and its add-ons for you.") else "") {
            items.forEachIndexed { index, item ->
                if (index > 0) HorizontalDivider(color = palette.line)
                Item(item, waiting.firstOrNull(), Modifier.scrolledTo(item === newest && item !== first))
            }
            if (isReading) JobBar(null)
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                SecondaryButton(t("Add files"), AppIcons.FilePlus, enabled = !isReading) { picker.open(arrayOf("*/*")) }
                SecondaryButton(t("Add address"), AppIcons.Link, enabled = !isReading, onClick = ::askForAddress)
            }
            packagesError?.let { ErrorText(it) }
        }
        if (isBusy) {
            SecondaryButton(if (job?.isStopping == true) t("Stopping") else t("Stop"), AppIcons.CircleStop, Modifier.fillMaxWidth(), enabled = job?.isStopping != true, onClick = ::cancel)
            if (items.none { it.progress.collectAsStateWithLifecycle().value.state.isActive }) job?.progress?.status?.let { Hint(it) }
        } else {
            val size = waiting.sumOf { it.content.size }
            val text = if (waiting.isEmpty()) t(mark("button", "Send packages")) else t(waiting.size, "Send {0} package ({1})", "Send {0} packages ({1})", waiting.size, ByteSize.format(size))
            PrimaryButton(text, AppIcons.Send, Modifier.fillMaxWidth(), !isReading, ::send)
        }
        result?.let { if (it.message.isNotEmpty()) ResultCard(it) { result = null } }
        if (items.any { it.progress.collectAsStateWithLifecycle().value.state.let { state -> !state.isActive && state != SendState.Waiting } }) LinkButton(t("Clear finished"), AppIcons.ListChecks) { queue.clearFinished() }
        LogCard(log, isOpen = false)
    }

    @Composable
    private fun Item(item: SendItem, firstWaiting: SendItem?, modifier: Modifier) {
        val progress by item.progress.collectAsStateWithLifecycle()
        val size = if (item.content.size > 0) ByteSize.format(item.content.size) else null
        Column(modifier.fillMaxWidth().padding(vertical = 4.dp), Arrangement.spacedBy(6.dp)) {
            Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                GameIcon(item.content.icon, AppIcons.Package, 52.dp)
                Column(Modifier.weight(1f), Arrangement.spacedBy(3.dp)) {
                    Text(item.content.title, style = MaterialTheme.typography.titleSmall, color = palette.fg, maxLines = 2, overflow = TextOverflow.Ellipsis)
                    val details = when (progress.state) {
                        SendState.Done -> listOf(t("Sent"), size)
                        SendState.Failed -> listOf(t("Failed"))
                        SendState.Cancelled -> listOf(t("Canceled"))
                        else -> listOf(item.content.kindText, if (progress.state == SendState.Waiting) size else null)
                    }
                    Hint(Texts.listOf(details))
                }
                Row {
                    when {
                        progress.state == SendState.Done -> Icon(AppIcons.CircleCheck, t("Sent"), Modifier.size(22.dp), palette.ok)
                        progress.state == SendState.Failed || progress.state == SendState.Cancelled -> IconAction(AppIcons.RotateCw, t("Try again")) { retry(item) }
                        progress.state == SendState.Loading && item.canPause -> IconAction(AppIcons.Pause, t("Pause")) { pause(item) }
                        progress.state == SendState.Paused -> IconAction(AppIcons.Play, t("Continue")) { pause(item) }
                        progress.state == SendState.Waiting && item != firstWaiting -> IconAction(AppIcons.ArrowUp, t("Move up")) { queue.move(item, down = false) }
                    }
                    if (progress.state != SendState.Done) IconAction(AppIcons.X, if (progress.state.isActive) t("Cancel") else t("Remove from the list")) { remove(item) }
                }
            }
            if (progress.state.isActive) {
                JobBar(if (progress.state == SendState.Asking || progress.loaded == 0L) null else progress.fraction)
                Hint(if (progress.state == SendState.Asking) t("Asking the console to install the package") else Texts.listOf(listOf(if (progress.state == SendState.Paused) t("Paused") else null, progress.describe())))
            }
            if (progress.message.isNotEmpty()) Text(progress.message, style = MaterialTheme.typography.bodySmall, color = if (progress.state == SendState.Failed) palette.bad else palette.fgDim)
        }
    }

    @Composable
    private fun Options() = ExpandCard(t("Options"), summary = Texts.titled(t("Installer"), installer?.label ?: t("Automatic"))) {
        val automatic = if (console.console == ConsoleId.PS4) t("Remote Package Installer when it is open, otherwise GoldHEN") else t("The first installer that answers on the PS5")
        ChoiceInput(installer, listOf<InstallerKind?>(null) + InstallerKind.of(console.console), { installer = it; status = null }, t("Installer"), Modifier.fillMaxWidth(), installer?.help ?: automatic, !isBusy) { it?.label ?: t("Automatic") }
        if (console.console == ConsoleId.PS5) {
            Hint(t("Sends the receiver of the project pkg-sender to the ELF loader of the PS5. With it, the PS5 installs packages without etaHEN."))
            SecondaryButton(t("Start the receiver"), AppIcons.Rocket, enabled = !isBusy, onClick = ::startReceiver)
        }
        NumberInput(
            port,
            {
                port = it
                if (it != null && it in PORTS) AppHost.settings.setValue(PORT, it.toString())
            },
            t("Port of the web server"),
            help = t("The console downloads the package from a small web server in this program."),
            error = if (port in PORTS) null else portError,
            enabled = !isBusy,
        )
        SwitchRow(isRelaying, { isRelaying = it; AppHost.settings.setValue(RELAY, it.toString()) }, t("Download packages from the internet through this device"), help = t("For consoles without access to the internet. It applies to addresses that you add from now on."))
    }

    private companion object {
        const val PORT = "sender.port"
        const val RELAY = "sender.relay"

        /** Android reserves the ports below for itself. */
        val PORTS = 1024..65535
        val portError get() = t("Enter a port from 1024 to 65535.")
    }
}
