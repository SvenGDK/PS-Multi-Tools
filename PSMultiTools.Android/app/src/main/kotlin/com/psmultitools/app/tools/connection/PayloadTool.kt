package com.psmultitools.app.tools.connection

import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilledTonalIconButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.JobKind
import com.psmultitools.app.jobs.JobState
import com.psmultitools.app.jobs.ResultAction
import com.psmultitools.app.jobs.ResultState
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.pages.DownloadsState
import com.psmultitools.app.settings.ConsoleAddress
import com.psmultitools.app.shell.DialogChoice
import com.psmultitools.app.shell.Page
import com.psmultitools.app.storage.FileActions
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.CardRow
import com.psmultitools.app.ui.ChooseFiles
import com.psmultitools.app.ui.ConsoleField
import com.psmultitools.app.ui.ConsolePort
import com.psmultitools.app.ui.ConsoleState
import com.psmultitools.app.ui.CopyAction
import com.psmultitools.app.ui.ExpandCard
import com.psmultitools.app.ui.FileInput
import com.psmultitools.app.ui.FileState
import com.psmultitools.app.ui.Gap
import com.psmultitools.app.ui.Heading
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.IconAction
import com.psmultitools.app.ui.JobBar
import com.psmultitools.app.ui.JobCards
import com.psmultitools.app.ui.JobPanel
import com.psmultitools.app.ui.ListCard
import com.psmultitools.app.ui.LocalPageWidth
import com.psmultitools.app.ui.LogLines
import com.psmultitools.app.ui.NumberInput
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.ProgressCard
import com.psmultitools.app.ui.ResultCard
import com.psmultitools.app.ui.ScrollContent
import com.psmultitools.app.ui.SecondaryButton
import com.psmultitools.app.ui.Section
import com.psmultitools.app.ui.SwitchRow
import com.psmultitools.app.ui.Text
import com.psmultitools.app.ui.ToolPage
import com.psmultitools.app.ui.WidePage
import com.psmultitools.app.ui.hasPanel
import com.psmultitools.app.ui.onlyFiles
import com.psmultitools.app.ui.open
import com.psmultitools.app.ui.readFiles
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.formats.FileInspector
import com.psmultitools.core.formats.FileKind
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.JoinedSource
import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.describe
import com.psmultitools.core.net.PayloadSession
import com.psmultitools.core.ps5.KernelLogReader
import com.psmultitools.core.ps5.PayloadFiles
import com.psmultitools.core.ps5.PayloadItem
import com.psmultitools.core.ps5.PayloadQueue
import com.psmultitools.core.ps5.PayloadState
import com.psmultitools.core.ps5.Ps2GameSender
import com.psmultitools.core.ps5.WebSrv
import com.psmultitools.core.text.Dates
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.util.concurrent.CancellationException

/** Sends payloads to a PS4 or PS5, one of them with a tap or the whole list in a row, and PS2 games to the mast1c0re loader. */
class PayloadTool(info: ToolInfo) : Tool(info) {
    private val console = ConsoleState(listOf(ConsoleId.PS5, ConsoleId.PS4), ConsolePort.Payload)
    private val files = KeptFiles("payloads")
    private val queue = PayloadQueue(files::find) { list -> launch { AppHost.settings.setValue(LIST, list) } }

    /** Ends when the list of the last visit is there. Files that arrive earlier wait for it. */
    private val saved = CompletableDeferred<Unit>()

    /** What has become of the payloads that the user has sent alone. */
    private val states = mutableStateMapOf<Long, PayloadState>()

    /** Why they failed. In a long list the message stands next to the button. */
    private val problems = mutableStateMapOf<Long, String>()

    /** The page moves to the progress and the result, because they say more than the row of the payload. */
    private var showsPanel by mutableStateOf(false)

    /** The payload whose settings are visible. */
    private var opened by mutableStateOf<Long?>(null)
    private var isAdding by mutableStateOf(false)
    private var isListening by mutableStateOf(AppHost.settings.value(OUTPUT) == "true")

    private var isGamePage by mutableStateOf(false)
    private val gameConsole = ConsoleState(listOf(ConsoleId.PS5, ConsoleId.PS4))
    private val game = FileState()
    private val config = FileState()

    init {
        launch {
            withContext(Dispatchers.IO) { queue.load(AppHost.settings.value(LIST), console.console) }
            saved.complete(Unit)
        }
    }

    override fun useConsole(console: ConsoleId) {
        if (!isBusy) this.console.choose(console)
    }

    override fun open(files: List<StorageEntry>) = launch {
        val payloads = mutableListOf<StorageFile>()
        for (file in files.onlyFiles()) {
            val extension = FileNames.extension(file.name)
            when {
                extension == ".iso" || withContext(Dispatchers.IO) { FileInspector.identify(file) } == FileKind.Ps2Iso -> game.set(file)
                extension == ".conf" -> config.set(file)
                else -> payloads += file
            }
        }
        if (payloads.isNotEmpty()) isGamePage = false else openGamePage()
        add(payloads)
    }

    // The list.

    private suspend fun add(files: List<StorageFile>) {
        saved.await()
        isAdding = true
        val problems = mutableListOf<String>()
        for (file in files) {
            try {
                if (!PayloadFiles.isPayload(file.name)) throw UserException(t("{0} is not a payload. ELF, BIN, JAR, JS and LUA files can be sent.", file.name))
                val (key, own) = withContext(Dispatchers.IO) { this@PayloadTool.files.keep(file) }
                val known = queue.items.value.firstOrNull { it.key == key }
                if (known != null) {
                    forget(known)
                    AppHost.toast(t("{0} is already in the list.", file.name))
                }
                withContext(Dispatchers.IO) { if (known == null) queue.add(key, own, console.console) else queue.check(console.console).let { null } }?.let { problems += it }
            } catch (error: Exception) {
                problems += describe(error)
            }
        }
        isAdding = false
        if (problems.isNotEmpty()) result = ToolResult(problems.joinToString("\n"), ResultState.Bad)
    }

    private fun remove(item: PayloadItem) = launch {
        queue.remove(item.id)
        forget(item)
        withContext(Dispatchers.IO) { files.forget(item.key) }
    }

    private fun forget(item: PayloadItem) {
        states -= item.id
        problems -= item.id
    }

    /** Offers the payloads that the app has downloaded. Folders with games are full of BIN files that are no payloads, so only the folder of the downloads counts. */
    private fun search() = launch {
        val choices = load(t("Reading the folder")) { operation ->
            val folder = AppHost.output.find()?.find(DOWNLOADS) as? StorageFolder ?: return@load emptyList()
            PayloadFiles.find(folder, operation).take(MOST_FOUND).map { file ->
                val inside = file.location.removePrefix(folder.location).trim('/').substringBeforeLast('/', "")
                val date = if (file.modified > 0) Dates.dateTime(file.modified) else ""
                DialogChoice(file, file.name, listOf(inside, date).filter { it.isNotEmpty() }.joinToString("  "), { AppIcons.FileCode })
            }
        } ?: return@launch
        if (choices.isNotEmpty()) {
            AppHost.dialogs.choose(t("From downloads"), choices)?.let { add(listOf(it)) }
            return@launch
        }
        val folder = "${AppHost.output.label}/$DOWNLOADS"
        if (AppHost.dialogs.confirm(t("From downloads"), t("The folder {0} has no payloads. The download list for the {1} offers some.", folder, console.console.label), t("Downloads"))) {
            DownloadsState.show(console.console)
            AppHost.navigator.open(Page.Downloads)
        }
    }

    // Sending.

    /** Sends one payload at once. Its wait only matters in the list. */
    private fun send(item: PayloadItem) = launch {
        val address = console.require() ?: return@launch
        val target = console.console
        val before = job
        val listens = isListening
        val isAlone = queue.items.value.size == 1
        showsPanel = listens || isAlone
        forget(item)
        states[item.id] = PayloadState.Sending
        val sent = perform(t("Sending {0}", item.name), JobKind.Console) { operation ->
            val file = files.find(item.key) ?: throw UserException(t("{0} does not exist anymore. Remove the line or choose the file again.", item.name))
            val message = if (listens) listen(item, file, address, operation) else sendAlone(item, file, address, target, operation)
            ToolResult(message, actions = actionsAfter(listOf(item), target, address.host))
        }
        states[item.id] = when {
            sent != null -> PayloadState.Sent
            job === before || job?.state == JobState.Cancelled -> PayloadState.Waiting
            else -> PayloadState.Failed
        }
        if (states[item.id] != PayloadState.Failed || isAlone) return@launch
        // The message stands in the row now.
        problems[item.id] = result?.message.orEmpty()
        result = null
        if (log.lines.size == 1) log.clear()
    }

    /** The core sends whole lists, so the payload gets a list of its own. */
    private fun sendAlone(item: PayloadItem, file: StorageFile, address: ConsoleAddress, target: ConsoleId, operation: Operation): String {
        val single = PayloadQueue(files::find)
        single.add(item.key, file, target)?.let { throw UserException(it) }
        val id = single.items.value.single().id
        single.setPort(id, item.port)
        single.setHeader(id, item.usesHeader)
        return single.run(address.host, address.payloadPort, target, operation) { askAgain(it, operation) }
    }

    /** Sends a payload and writes what it prints into the log until it ends. */
    private fun listen(item: PayloadItem, file: StorageFile, address: ConsoleAddress, operation: Operation): String = file.open().use { data ->
        val source = NotedSource(if (item.usesHeader) JoinedSource(listOf(MemorySource(PayloadFiles.mast1coreHeader(data.size)), data)) else data)
        try {
            val output = PayloadSession.run(address.host, item.port ?: address.payloadPort, item.name, source, operation, operation::log)
            if (output.isBlank()) t("The payload was sent and ended without output.") else t("{0} was sent.", item.name)
        } catch (error: CancellationException) {
            // The user has only stopped to listen when the progress of the transfer is over.
            if (source.isRead && operation.progress.value.fraction == null) t("{0} was sent.", item.name) else throw error
        }
    }

    /** Knows when the last byte was read. */
    private class NotedSource(private val source: RandomSource) : RandomSource by source {
        @Volatile var isRead = false
            private set

        override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int = source.read(position, buffer, offset, count).also { if (position + it >= size) isRead = true }
    }

    private fun sendAll() = launch {
        val address = console.require() ?: return@launch
        val target = console.console
        val all = queue.items.value
        states.clear()
        problems.clear()
        showsPanel = true
        perform(t("Sending {0}", Texts.firstOf(all.map { it.name }, 2)), JobKind.Console) { operation ->
            val message = queue.run(address.host, address.payloadPort, target, operation) { askAgain(it, operation) }
            ToolResult(message, actions = actionsAfter(all, target, address.host))
        }
    }

    /** Asks the user while the job waits. */
    private fun askAgain(question: String, operation: Operation): Boolean {
        operation.begin(PayloadQueue.refusedTitle)
        return AppHost.dialogs.ask(operation) { confirm(PayloadQueue.refusedTitle, question, t("Continue")) }
    }

    /** Pages that show what the payloads do. */
    private fun actionsAfter(items: List<PayloadItem>, target: ConsoleId, host: String): List<ResultAction> = if (target != ConsoleId.PS5) emptyList() else buildList {
        val logPort = if (items.any { it.name.contains("klogsrv", ignoreCase = true) }) KernelLogReader.KLOGSRV_PORT else null
        add(ResultAction(t("Kernel log"), { AppIcons.ScrollText }) { KernelLogTool.show(logPort) })
        if (items.any { it.name.contains("websrv", ignoreCase = true) }) add(ResultAction(t("websrv in the browser"), { AppIcons.ExternalLink }) { openStartPage(host) })
    }

    private fun openStartPage(host: String) = launch {
        load(t("Connecting"), JobKind.Console) { WebSrv.pageAddress(host, WebSrv.START_PAGE) }?.let(FileActions::browse)
    }

    // PS2 games.

    private fun openGamePage() {
        gameConsole.choose(console.console)
        isGamePage = true
    }

    private fun closeGamePage() {
        console.choose(gameConsole.console)
        isGamePage = false
    }

    /** The two files are easy to mix up in the system picker. A file with the extension of the other field goes there. */
    private fun correct(field: FileState, other: FileState, extension: String) {
        val file = field.file ?: return
        if (FileNames.extension(file.name) != extension) return
        field.set(null)
        other.set(file)
    }

    private fun sendGame() = launch {
        val address = gameConsole.require()
        val file = game.require()
        if (address == null || file == null) return@launch
        if (!AppHost.dialogs.confirm(t("Send the game"), Ps2GameSender.question(file, gameConsole.console, address.host), t("Send"))) return@launch
        val next = if (config.file == null) emptyList() else listOf(ResultAction(t("Send config file"), { AppIcons.FileCog }, ::sendConfig))
        perform(t("Sending {0}", file.name), JobKind.Console) { ToolResult(Ps2GameSender.sendGame(file, address.host, it), actions = next) }
    }

    private fun sendConfig() {
        val address = gameConsole.require()
        val file = config.require()
        if (address != null && file != null) launch { perform(t("Sending {0}", file.name), JobKind.Console) { ToolResult(Ps2GameSender.sendConfig(file, address.host, it)) } }
    }

    // The page.

    @Composable
    override fun Page() {
        if (isGamePage) {
            GamePage()
            return
        }
        val items by queue.items.collectAsStateWithLifecycle()
        val isWide = LocalPageWidth.current >= WidePage
        ToolPage(this, hasPanel = false, side = if (isWide) ({ Payloads(items) }) else null) {
            AppCard { ConsoleField(console, !isBusy) }
            if (!isWide) Payloads(items)
            ExpandCard(t("Options"), summary = if (isListening) t("Send and show output") else "") {
                SwitchRow(
                    isListening,
                    {
                        isListening = it
                        AppHost.settings.setValue(OUTPUT, it.toString())
                    },
                    t("Send and show output"),
                    help = Texts.sentences(t("Start a payload loader on the console first. The page listens until the payload ends. \"Cancel\" closes the connection."), t("This option applies to payloads that you send individually.")),
                    enabled = !isBusy,
                )
            }
            ListCard { CardRow(t("PS2 game for mast1c0re"), "", AppIcons.Disc3, onClick = ::openGamePage) }
        }
        // Files can be gone since the last visit, and a PS4 runs other files than a PS5.
        LaunchedEffect(console.console) {
            saved.await()
            withContext(Dispatchers.IO) { queue.check(console.console) }
        }
    }

    @OptIn(ExperimentalLayoutApi::class)
    @Composable
    private fun Payloads(items: List<PayloadItem>) {
        val picker = rememberLauncherForActivityResult(ChooseFiles) { uris -> readFiles(uris, { result = ToolResult(it, ResultState.Bad) }) { open(it) } }
        val choose: () -> Unit = { picker.open(arrayOf("*/*")) }
        // A small phone has no room for a picture in the empty list: the button is what counts.
        Section(t("Payloads"), help = if (items.isEmpty()) t("ELF, BIN, JAR, JS or LUA. The app keeps the list for the next time.") else "") {
            items.forEachIndexed { index, item ->
                key(item.id) {
                    if (index > 0) HorizontalDivider(color = palette.line)
                    Item(item, index, items.size)
                }
            }
            if (isAdding) JobBar(null)
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                if (items.isEmpty()) PrimaryButton(t("Add files"), AppIcons.FilePlus, onClick = choose) else SecondaryButton(t("Add files"), AppIcons.FilePlus, onClick = choose)
                SecondaryButton(t("From downloads"), AppIcons.Download, enabled = !isBusy, onClick = ::search)
            }
        }
        if (items.size == 1) PrimaryButton(t("Send {0}", items[0].name), AppIcons.Send, Modifier.fillMaxWidth(), !isBusy) { send(items[0]) }
        if (items.size > 1) PrimaryButton(t("Send payloads"), AppIcons.Send, Modifier.fillMaxWidth(), !isBusy, ::sendAll)
        Panel()
    }

    /** Progress, result and log. The rows show what happens to single payloads of a longer list, so the page only moves here when there is more to see. */
    @Composable
    private fun Panel() {
        if (!hasPanel) return
        // One line at the end is mostly a note about the job.
        val hasOutput = isListening && (log.lines.size > 1 || isBusy && log.lines.isNotEmpty())
        val place = remember { BringIntoViewRequester() }
        Column(Modifier.bringIntoViewRequester(place), Arrangement.spacedBy(Gap)) {
            if (hasOutput) {
                job?.let { if (it.isActive) ProgressCard(it, ::cancel) }
                result?.let { ResultCard(it) { result = null } }
                Output()
            } else {
                JobCards(this@PayloadTool)
            }
        }
        LaunchedEffect(job, result, hasOutput) {
            if (!showsPanel) return@LaunchedEffect
            // The cards get their size in the next frame.
            withFrameNanos { }
            place.bringIntoView()
            if (!isBusy) showsPanel = false
        }
    }

    /** What the payload prints. The height is fixed, so the page does not move with every line. */
    @Composable
    private fun Output() = AppCard(spacing = 8.dp) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Heading(t(mark("the messages of a tool", "Log")), Modifier.weight(1f))
            CopyAction(log::toText)
        }
        LogLines(log, Modifier.height(260.dp))
    }

    @Composable
    private fun Item(item: PayloadItem, index: Int, count: Int) {
        val isOpen = opened == item.id
        val state = states[item.id] ?: item.state
        Column(Modifier.animateContentSize(), Arrangement.spacedBy(8.dp)) {
            Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                Row(
                    Modifier.weight(1f).clip(MaterialTheme.shapes.small)
                        .clickable(onClickLabel = if (isOpen) t("Close") else t("Options"), role = Role.Button) { opened = if (isOpen) null else item.id }
                        .heightIn(min = 56.dp),
                    Arrangement.spacedBy(12.dp),
                    Alignment.CenterVertically,
                ) {
                    StateIcon(state)
                    Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                        Text(item.name, style = MaterialTheme.typography.titleSmall, color = palette.fg, maxLines = 2, overflow = TextOverflow.Ellipsis)
                        val wait = if (count > 1 && item.delay > 0) Texts.titled(t("Wait (s)"), item.delay.toString()) else null
                        Hint(Texts.listOf(listOf(Texts.titled(t("Port"), (item.port ?: console.portNumber).toString()), wait)))
                        val problem = problems[item.id]
                        // The advice to use the port of mast1c0re is done with this port.
                        val isDone = item.port == PayloadFiles.MAST1CORE_PORT && item.hint == t("This is a program for the PS2. Send it to the mast1c0re loader on port 9045.")
                        (problem ?: item.hint?.takeUnless { isDone })?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = if (problem == null) palette.warn else palette.bad) }
                    }
                    Icon(if (isOpen) AppIcons.ChevronUp else AppIcons.ChevronDown, null, Modifier.size(18.dp), palette.fgMuted)
                }
                if (count > 1 && state == PayloadState.Sending && isBusy) {
                    IconAction(AppIcons.X, t("Cancel"), enabled = job?.isStopping != true, onClick = ::cancel)
                } else if (count > 1) {
                    val colors = IconButtonDefaults.filledTonalIconButtonColors(palette.accentSoft, palette.accentText, palette.bgControl, palette.fgDisabled)
                    FilledTonalIconButton({ send(item) }, enabled = !isBusy, colors = colors) { Icon(AppIcons.Send, t("Send {0}", item.name), Modifier.size(20.dp)) }
                }
            }
            if (isOpen) ItemSettings(item, index, count)
        }
    }

    @Composable
    private fun StateIcon(state: PayloadState) = when (state) {
        PayloadState.Waiting -> Icon(AppIcons.FileCode, null, Modifier.size(22.dp), palette.fgDim)
        PayloadState.Sending -> CircularProgressIndicator(Modifier.size(22.dp), palette.accent, 2.5.dp, palette.bgControl)
        PayloadState.Sent -> Icon(AppIcons.CircleCheck, t("Sent"), Modifier.size(22.dp), palette.ok)
        PayloadState.Failed -> Icon(AppIcons.CircleExclamationPoint, t("Failed"), Modifier.size(22.dp), palette.bad)
    }

    @OptIn(ExperimentalLayoutApi::class)
    @Composable
    private fun ItemSettings(item: PayloadItem, index: Int, count: Int) = Column(Modifier.padding(bottom = 8.dp), Arrangement.spacedBy(8.dp)) {
        // The list answers a moment later, so the fields keep what the user types.
        var port by remember(console.portNumber) { mutableStateOf<Int?>(item.port ?: console.portNumber) }
        var delay by remember { mutableStateOf(item.delay.takeIf { it > 0 }) }
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            NumberInput(
                port,
                {
                    // The queue turns the header on for the port of mast1c0re. The usual loaders refuse a payload with it.
                    if (port == PayloadFiles.MAST1CORE_PORT) queue.setHeader(item.id, false)
                    port = it
                    // A payload without a port of its own follows the port of the console.
                    queue.setPort(item.id, it?.takeIf { number -> number != console.portNumber })
                },
                t("Port"),
                Modifier.weight(1f),
                error = if (port == null || port in 1..65535) null else t("Enter a port from 1 to 65535."),
                enabled = !isBusy,
            )
            if (count > 1) {
                NumberInput(
                    delay,
                    {
                        delay = it?.coerceAtMost(PayloadQueue.MAX_DELAY)
                        queue.setDelay(item.id, delay ?: 0)
                    },
                    t("Wait (s)"),
                    Modifier.weight(1f),
                    enabled = !isBusy,
                )
            }
        }
        if (count > 1) Hint(t("Seconds before this file is sent, after the previous one is finished"))
        SwitchRow(item.usesHeader, { queue.setHeader(item.id, it) }, "mast1c0re", help = t("Sends the size before the file, as the network game loader of mast1c0re expects it"), enabled = !isBusy)
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            if (count > 1) {
                SecondaryButton(t("Move up"), AppIcons.ArrowUp, enabled = !isBusy && index > 0) { queue.move(item.id, down = false) }
                SecondaryButton(t("Move down"), AppIcons.ArrowDown, enabled = !isBusy && index < count - 1) { queue.move(item.id, down = true) }
            }
            SecondaryButton(t("Remove"), AppIcons.Trash, enabled = !isBusy, isDangerous = true) { remove(item) }
        }
    }

    @OptIn(ExperimentalLayoutApi::class)
    @Composable
    private fun GamePage() {
        BackHandler(onBack = ::closeGamePage)
        BarPage(t("PS2 game for mast1c0re"), AppIcons.ArrowLeft, t("Back"), ::closeGamePage, {}) {
            ScrollContent {
                AppCard { ConsoleField(gameConsole, !isBusy, Ps2GameSender.note) }
                AppCard {
                    FileInput(game, t("PS2 game"), enabled = !isBusy) { correct(game, config, ".conf") }
                    FileInput(config, t("Config file"), t("Optional. It is sent after the game."), !isBusy, canClear = true) { correct(config, game, ".iso") }
                }
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    PrimaryButton(t("Send game"), AppIcons.Send, enabled = !isBusy, onClick = ::sendGame)
                    SecondaryButton(t("Send config file"), AppIcons.FileCog, enabled = !isBusy, onClick = ::sendConfig)
                }
                JobPanel(this@PayloadTool)
            }
        }
    }

    private companion object {
        const val LIST = "payload.list"
        const val OUTPUT = "payload.output"
        const val MOST_FOUND = 200

        /** Folder of the downloads below the output folder. */
        const val DOWNLOADS = "Downloads"
    }
}
