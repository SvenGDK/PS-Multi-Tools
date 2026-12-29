package com.psmultitools.app.tools.connection

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.JobKind
import com.psmultitools.app.jobs.ResultState
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.storage.FileActions
import com.psmultitools.app.storage.TemporaryFiles
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.BottomSheet
import com.psmultitools.app.ui.Chip
import com.psmultitools.app.ui.ChipChoice
import com.psmultitools.app.ui.CodeText
import com.psmultitools.app.ui.ConsoleField
import com.psmultitools.app.ui.ConsoleState
import com.psmultitools.app.ui.Edge
import com.psmultitools.app.ui.EmptyState
import com.psmultitools.app.ui.Gap
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.IconAction
import com.psmultitools.app.ui.IconMenu
import com.psmultitools.app.ui.JobPanel
import com.psmultitools.app.ui.LinkButton
import com.psmultitools.app.ui.LocalPageWidth
import com.psmultitools.app.ui.MenuItem
import com.psmultitools.app.ui.PortInput
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.ScrollContent
import com.psmultitools.app.ui.SecondaryButton
import com.psmultitools.app.ui.Text
import com.psmultitools.app.ui.TextInput
import com.psmultitools.app.ui.WidePage
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.describe
import com.psmultitools.core.io.uniqueName
import com.psmultitools.core.io.write
import com.psmultitools.core.ps5.KernelLog
import com.psmultitools.core.ps5.KernelLogReader
import com.psmultitools.core.ps5.LogConnection
import com.psmultitools.core.ps5.LogFilter
import com.psmultitools.core.ps5.LogView
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.transform
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.util.concurrent.CancellationException
import kotlin.math.roundToInt

/** Shows the kernel log of a PS5 live. The connection stays open in the background until the user ends it. */
class KernelLogTool(info: ToolInfo) : Tool(info) {
    private enum class Source(val label: String, val port: Int?) {
        EtaHen("etaHEN (${KernelLogReader.ETAHEN_PORT})", KernelLogReader.ETAHEN_PORT),
        Klogsrv("klogsrv (${KernelLogReader.KLOGSRV_PORT})", KernelLogReader.KLOGSRV_PORT),
        Other("", null),
    }

    private val console = ConsoleState(ConsoleId.PS5)
    private var port by mutableIntStateOf(AppHost.settings.value(PORT)?.toIntOrNull() ?: KernelLogReader.ETAHEN_PORT)
    private var portError by mutableStateOf<String?>(null)
    private var source by mutableStateOf(sourceOf(port))

    /** Host and port of the open connection. */
    private var connected: Pair<String, Int>? = null

    /** The port of the next connection, when another page has asked for it during a connection. */
    private var nextPort: Int? = null

    private val kernel = KernelLog()
    private val style = LogStyle()

    /** A fast log sends many blocks in a second. Ten pictures are enough to read along. */
    private val views = kernel.view.transform {
        emit(it)
        delay(100)
    }

    private var showOnly by mutableStateOf("")
    private var hide by mutableStateOf("")
    private var hidesPriority by mutableStateOf(AppHost.settings.value(PRIORITY) != "show")
    private val filter = MutableStateFlow(LogFilter(hidesPriority = hidesPriority))
    private var isFilterOpen by mutableStateOf(false)

    private var isAddressPage by mutableStateOf(false)
    private var isOptionsPage by mutableStateOf(false)

    /** The line that the user has tapped. */
    private var chosen by mutableStateOf<String?>(null)

    private val list = LazyListState()

    /** The list shows the newest lines until the user scrolls up. */
    private var follows by mutableStateOf(true)

    /** Stands in the place of the number of lines for a moment. */
    private var note by mutableStateOf<String?>(null)

    /** What the list has shown last. */
    private var laidOut: LogView? = null

    init {
        launch {
            filter.collectLatest {
                // Every change goes through all lines, so it waits until the user stops typing.
                delay(250)
                follows = true
                withContext(Dispatchers.Default) { kernel.filter = it }
            }
        }
    }

    private fun sourceOf(port: Int): Source = Source.entries.firstOrNull { it.port == port } ?: Source.Other

    private fun changePort(value: Int?) {
        port = value ?: 0
        portError = null
        AppHost.settings.setValue(PORT, value?.toString())
    }

    private fun choose(choice: Source) {
        if (choice != source) changePort(choice.port)
        source = choice
    }

    /** Connects, for example after the start of a payload. An open connection stays, unless it goes to another port than the wanted one. */
    fun connect(port: Int? = null) {
        if (isBusy) {
            if (port == null || connected == console.host to port) return
            nextPort = port
            cancel()
            return
        }
        if (port != null) {
            changePort(port)
            source = sourceOf(port)
        }
        connect()
    }

    private fun connect() = launch {
        val host = console.require()?.host
        val target = port
        portError = if (target in 1..65535) null else t("Enter a port from 1 to 65535.")
        if (host == null || portError != null) {
            isAddressPage = true
            return@launch
        }
        isAddressPage = false
        follows = true
        connected = host to target
        val status = launch {
            kernel.connection.first { it == LogConnection.Connected }
            job?.operation?.begin(kernel.stateText.value)
        }
        perform(info.name, JobKind.Console) { operation ->
            operation.begin(t("Connecting to {0}:{1}", host, target.toString()))
            try {
                kernel.run(host, target, operation)
                ToolResult(t("The console closed the connection"), ResultState.Warning)
            } catch (_: CancellationException) {
                // The user ends the log this way, so nothing went wrong.
                ToolResult(t("Disconnected"))
            }
        }
        status.cancel()
        if (result?.state == ResultState.Good) result = null
        nextPort?.let {
            nextPort = null
            connect(it)
        }
    }

    private fun changeFilter(showOnly: String = this.showOnly, hide: String = this.hide, hidesPriority: Boolean = this.hidesPriority) {
        this.showOnly = showOnly
        this.hide = hide
        if (hidesPriority != this.hidesPriority) {
            this.hidesPriority = hidesPriority
            AppHost.settings.setValue(PRIORITY, if (hidesPriority) null else "show")
        }
        filter.value = LogFilter(showOnly, hide, hidesPriority)
    }

    private fun wordsOf(text: String): List<String> = text.split(',', '\u060C', '\u3001', '\uFF0C').map { it.trim() }.filter { it.isNotEmpty() }

    /** Adds a word to a list with commas, or takes it out. */
    private fun toggled(text: String, word: String): String {
        val words = wordsOf(text)
        return (if (contains(text, word)) words.filterNot { it.equals(word, ignoreCase = true) } else words + word).joinToString(", ")
    }

    private fun contains(text: String, word: String): Boolean = wordsOf(text).any { it.equals(word, ignoreCase = true) }

    // The visible lines.

    private fun copy() = launch {
        // The clipboard has a limit, so a long log only leaves its newest lines there.
        val text = withContext(Dispatchers.Default) { kernel.text() }
        FileActions.copy(text)
        val all = kernel.view.value.size
        val copied = text.count { it == '\n' }
        if (copied >= all) return@launch
        // Android covers the lower end of the page with the copied text, so the note stands at the top.
        val message = t("Copied: {0}", t(all, "{0} of {1} line", "{0} of {1} lines", copied, all))
        note = message
        delay(8000)
        if (note === message) note = null
    }

    private fun save() = launch {
        val file = write { AppHost.output.open().folder("Logs") } ?: return@launch
        AppHost.output.announce(listOf(file))
        AppHost.toast(t("The visible lines were saved."), t("Open folder")) { FileActions.showFolder(file) }
    }

    private fun share() = launch { write { DiskFolder(TemporaryFiles.folder(AppHost.context)) }?.let { FileActions.share(listOf(it)) } }

    private suspend fun write(folder: () -> StorageFolder): StorageFile? = try {
        withContext(Dispatchers.IO) { folder().let { target -> target.write(target.uniqueName(KernelLog.fileName())) { kernel.save(it) } } }
    } catch (error: Exception) {
        AppHost.toast(t("The log could not be saved. {0}", describe(error)))
        null
    }

    private fun clear() {
        follows = true
        kernel.clear()
    }

    // The pages.

    @Composable
    override fun Page() {
        val connection by kernel.connection.collectAsStateWithLifecycle()
        val view by views.collectAsStateWithLifecycle(remember { kernel.view.value })
        when {
            isOptionsPage -> OptionsPage()
            isAddressPage || view.total == 0 && connection != LogConnection.Connected -> AddressPage(view.total > 0)
            else -> LogPage(view, connection)
        }
    }

    @Composable
    private fun AddressPage(hasLines: Boolean) {
        val leave = { if (hasLines) isAddressPage = false else AppHost.navigator.back() }
        BackHandler(hasLines, leave)
        BarPage(info.name, AppIcons.ArrowLeft, t("Back"), leave, {}) {
            ScrollContent {
                Hint(info.summary)
                AppCard {
                    ConsoleField(console, !isBusy)
                    ChipChoice(source, Source.entries, ::choose, enabled = !isBusy) { it.label.ifEmpty { t("Other port") } }
                    if (source == Source.Other) {
                        val focus = remember { FocusRequester() }
                        PortInput(port, ::changePort, t("Log port"), portError, Modifier.focusRequester(focus), !isBusy)
                        // The field is empty when the user has just chosen it.
                        LaunchedEffect(Unit) { if (port == 0) focus.requestFocus() }
                    }
                    Hint(t("Turn on Klog in the etaHEN toolbox under Services (port 9081), or send the klogsrv payload (port 3232). Then connect."))
                    PrimaryButton(t("Connect"), AppIcons.Plug, Modifier.fillMaxWidth(), !isBusy) { connect() }
                }
                JobPanel(this@KernelLogTool)
            }
        }
    }

    @Composable
    private fun OptionsPage() {
        val leave = { isOptionsPage = false }
        BackHandler(onBack = leave)
        BarPage(t("Options"), AppIcons.ArrowLeft, t("Back"), leave, {}) { ScrollContent { LogOptions(style, hidesPriority) { changeFilter(hidesPriority = it) } } }
    }

    @Composable
    private fun LogPage(view: LogView, connection: LogConnection) {
        val isWide = LocalPageWidth.current >= WidePage
        val hasSide = LocalPageWidth.current >= 960.dp
        val isFiltered = showOnly.isNotBlank() || hide.isNotBlank()
        BarPage(info.name, AppIcons.ArrowLeft, t("Back"), { AppHost.navigator.back() }, {
            if (isWide) State(view, connection, Modifier.widthIn(max = 440.dp))
            if (!hasSide) {
                IconAction(AppIcons.ListFilter, t("Filter"), tint = if (isFiltered || isFilterOpen) palette.accentText else palette.fgDim) { isFilterOpen = !isFilterOpen }
                IconAction(AppIcons.SlidersHorizontal, t("Options")) { isOptionsPage = true }
            }
            LogMenu(view, connection == LogConnection.None)
        }) {
            if (!isWide) State(view, connection, Modifier.fillMaxWidth().padding(start = Edge, end = 4.dp))
            if (isFilterOpen && !hasSide) Filters(Modifier.padding(start = Edge, end = Edge, bottom = 8.dp), isWide)
            Row(Modifier.weight(1f).fillMaxWidth()) {
                Box(Modifier.weight(1f).fillMaxHeight().background(style.backColor?.let { Color(it) } ?: palette.bgSunken)) { if (view.isEmpty()) NoLines(view) else Lines(view) }
                if (hasSide) {
                    Column(Modifier.width(360.dp).fillMaxHeight().verticalScroll(rememberScrollState()).padding(horizontal = Gap), Arrangement.spacedBy(Gap)) {
                        AppCard { Filters(Modifier, isWide = false) }
                        LogOptions(style, hidesPriority) { changeFilter(hidesPriority = it) }
                    }
                }
            }
        }
        chosen?.let { LineSheet(it) }
    }

    /** The state of the connection, the number of lines and the button for the connection. */
    @Composable
    private fun State(view: LogView, connection: LogConnection, modifier: Modifier) = Row(modifier.heightIn(min = 48.dp).padding(vertical = 4.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
        val text by kernel.stateText.collectAsStateWithLifecycle()
        val problem = result?.takeIf { it.state == ResultState.Bad }?.message
        if (connection == LogConnection.Connecting) CircularProgressIndicator(Modifier.size(12.dp), palette.accent, 2.dp)
        else Box(Modifier.size(10.dp).clip(CircleShape).background(if (connection == LogConnection.Connected) palette.ok else if (problem == null) palette.fgMuted else palette.bad))
        // In the title bar the state only takes the room that it needs.
        Column(Modifier.weight(1f, fill = LocalPageWidth.current < WidePage)) {
            Text(problem ?: text, Modifier.semantics { liveRegion = LiveRegionMode.Polite }, if (problem == null) palette.fg else palette.bad, style = MaterialTheme.typography.bodySmall)
            Hint(note ?: view.countText)
        }
        if (connection == LogConnection.None) LinkButton(t("Connect"), AppIcons.Plug, enabled = !isBusy) { connect() }
        else LinkButton(t("Disconnect"), AppIcons.Unplug, enabled = job?.isStopping != true, onClick = ::cancel)
    }

    @Composable
    private fun LogMenu(view: LogView, canChangeAddress: Boolean) = IconMenu { close ->
        val item = @Composable { text: String, icon: ImageVector, isEnabled: Boolean, run: () -> Unit ->
            MenuItem(text, icon, isEnabled) {
                close()
                run()
            }
        }
        // The filter can hide all lines, but they are still there.
        val hasLines = !view.isEmpty()
        item(t("Copy"), AppIcons.Copy, hasLines) { copy() }
        item(t("Save"), AppIcons.Save, hasLines) { save() }
        item(t(mark("button", "Share")), AppIcons.Share2, hasLines) { share() }
        item(t("Clear"), AppIcons.Trash, view.total > 0, ::clear)
        if (canChangeAddress) {
            item(t("IP address"), AppIcons.Router, true) {
                result = null
                isAddressPage = true
            }
        }
    }

    @Composable
    private fun Filters(modifier: Modifier, isWide: Boolean) {
        val help = t("Separate several words with commas")
        if (isWide) {
            Row(modifier, Arrangement.spacedBy(10.dp)) {
                FilterInput(showOnly, t("Show only lines with"), help, Modifier.weight(1f)) { changeFilter(showOnly = it) }
                FilterInput(hide, t("Hide lines with"), "", Modifier.weight(1f)) { changeFilter(hide = it) }
            }
        } else {
            Column(modifier, Arrangement.spacedBy(4.dp)) {
                FilterInput(showOnly, t("Show only lines with"), "") { changeFilter(showOnly = it) }
                FilterInput(hide, t("Hide lines with"), help) { changeFilter(hide = it) }
            }
        }
    }

    @Composable
    private fun FilterInput(value: String, label: String, help: String, modifier: Modifier = Modifier, onChange: (String) -> Unit) = TextInput(
        value,
        onChange,
        label,
        modifier,
        help = help,
        keyboard = KeyboardOptions(KeyboardCapitalization.None, autoCorrectEnabled = false),
        trailing = if (value.isEmpty()) null else ({ IconAction(AppIcons.X, t("Clear")) { onChange("") } }),
    )

    @Composable
    private fun NoLines(view: LogView) = Box(Modifier.fillMaxSize().verticalScroll(rememberScrollState()), Alignment.TopCenter) {
        if (view.total == 0) EmptyState(AppIcons.ScrollText, t("Waiting for the first data"), "")
        else EmptyState(AppIcons.ListFilter, view.countText, "") { SecondaryButton(t("Show all"), AppIcons.List) { changeFilter("", "") } }
    }

    /** The lines. Only the visible ones exist as text on the screen, so the length of the log does not matter. */
    @Composable
    private fun Lines(view: LogView) {
        SideEffect {
            val before = laidOut
            if (view === before) return@SideEffect
            laidOut = view
            // The list finds its first line again by the number, but not after the log has dropped half of its lines.
            if (!follows && before != null && view.first != before.first) list.requestScrollToItem(maxOf(0, list.firstVisibleItemIndex - (view.first - before.first)).toInt(), list.firstVisibleItemScrollOffset)
            else if (follows && !list.isScrollInProgress) list.requestScrollToItem(view.size - 1)
        }
        LaunchedEffect(Unit) {
            snapshotFlow { list.isScrollInProgress to list.canScrollForward }.collect { (moves, hasMore) -> if (!hasMore) follows = true else if (moves) follows = false }
        }
        LaunchedEffect(Unit) {
            // The keyboard, a turned screen or another text size move the newest line out of sight.
            snapshotFlow { Triple(list.layoutInfo.viewportSize, style.size, style.wraps) }.collect { if (follows) goToEnd() }
        }
        val bottom = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()
        // The lines are English, also in languages that run from right to left.
        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
            if (style.wraps) LineList(view, Modifier.fillMaxSize(), bottom) else WideLines(view, bottom)
        }
        BoxWithConstraints(Modifier.fillMaxSize().padding(bottom = bottom), Alignment.TopEnd) {
            Handle(view.size, constraints.maxHeight)
            if (!follows) {
                Surface(
                    ::goToEnd,
                    Modifier.align(Alignment.BottomEnd).padding(end = 28.dp, bottom = 16.dp).size(48.dp),
                    shape = CircleShape,
                    color = palette.accent,
                    contentColor = palette.fgOnAccent,
                    shadowElevation = 4.dp,
                ) {
                    Box(contentAlignment = Alignment.Center) { Icon(AppIcons.ArrowDown, t("Scrolls to the newest line"), Modifier.size(22.dp)) }
                }
            }
        }
    }

    private fun goToEnd() {
        follows = true
        list.requestScrollToItem(maxOf(0, list.layoutInfo.totalItemsCount - 1))
    }

    /** A fast log replaces all visible lines at once, so a line is only a text. The list looks for the line below the finger. */
    @Composable
    private fun LineList(view: LogView, modifier: Modifier, bottom: Dp) {
        val shown by rememberUpdatedState(view)
        val font = style.font()
        val rules = style.rules
        val label = t("Options")
        val taps = Modifier.pointerInput(Unit) {
            detectTapGestures { place ->
                val y = place.y + list.layoutInfo.viewportStartOffset
                list.layoutInfo.visibleItemsInfo.firstOrNull { y >= it.offset && y < it.offset + it.size }?.let { chosen = shown.getOrNull(it.index) }
            }
        }
        LazyColumn(modifier.then(taps), list, PaddingValues(top = 6.dp, bottom = 8.dp + bottom)) {
            items(view.size, { view.first + it }) { index ->
                val line = view[index]
                val action = Modifier.semantics {
                    onClick(label) {
                        chosen = line
                        true
                    }
                }
                BasicText(remember(line, rules) { paint(line, rules) }, action.padding(horizontal = 12.dp, vertical = 1.dp), font, softWrap = style.wraps)
            }
        }
    }

    /** Every line in one row. The width only grows, so the text does not jump sideways while it scrolls. */
    @Composable
    private fun WideLines(view: LogView, bottom: Dp) = BoxWithConstraints(Modifier.fillMaxSize()) {
        var widest by remember(style.size) { mutableIntStateOf(constraints.maxWidth) }
        Box(Modifier.fillMaxSize().horizontalScroll(rememberScrollState())) {
            LineList(view, Modifier.fillMaxHeight().widthIn(min = with(LocalDensity.current) { widest.toDp() }).onSizeChanged { widest = maxOf(widest, it.width) }, bottom)
        }
    }

    /** 100,000 lines are too far for swiping, so a handle at the edge jumps to every place. */
    @Composable
    private fun Handle(count: Int, height: Int) {
        val isNeeded by remember(count) { derivedStateOf { count - list.layoutInfo.visibleItemsInfo.size >= 200 } }
        if (!isNeeded) return
        // The list moves with every frame. Only the layout reads its place, so Compose does not build the handle again and again.
        val range = { maxOf(1, count - list.layoutInfo.visibleItemsInfo.size) }
        val place = { (list.firstVisibleItemIndex.toFloat() / range()).coerceIn(0f, 1f) }
        val track = height - with(LocalDensity.current) { HANDLE.toPx() }
        var held by remember { mutableStateOf<Float?>(null) }
        val drag = rememberDraggableState { distance ->
            val target = ((held ?: place()) + distance / track).coerceIn(0f, 1f)
            held = target
            if (target >= 1f) goToEnd() else {
                follows = false
                list.requestScrollToItem((target * range()).roundToInt())
            }
        }
        Box(
            Modifier.offset { IntOffset(0, ((held ?: place()) * track).roundToInt()) }.size(28.dp, HANDLE).draggable(drag, Orientation.Vertical, onDragStarted = { held = place() }, onDragStopped = { held = null }),
            Alignment.CenterEnd,
        ) { Box(Modifier.padding(end = 5.dp).size(6.dp, HANDLE - 8.dp).clip(CircleShape).background(if (held == null) palette.fgMuted else palette.accent)) }
    }

    /** A whole line, and its words for the filter and the colors. That is easier than typing them. */
    @Composable
    private fun LineSheet(line: String) = BottomSheet({ chosen = null }) {
        SelectionContainer { CodeText(line, palette.fg) }
        SecondaryButton(t("Copy"), AppIcons.Copy) {
            FileActions.copy(line)
            chosen = null
        }
        val words = remember(line) { tagsOf(line) }
        if (words.isEmpty()) return@BottomSheet
        WordChoice(t("Show only lines with"), words, { contains(showOnly, it) }) { changeFilter(showOnly = toggled(showOnly, it)) }
        WordChoice(t("Hide lines with"), words, { contains(hide, it) }) { changeFilter(hide = toggled(hide, it)) }
        WordChoice(t("Colored words"), words, style::hasColor, style::toggle)
    }

    @OptIn(ExperimentalLayoutApi::class)
    @Composable
    private fun WordChoice(title: String, words: List<String>, isOn: (String) -> Boolean, onToggle: (String) -> Unit) = Column {
        Hint(title)
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) { words.forEach { word -> Chip(word, isOn(word), icon = if (isOn(word)) AppIcons.Check else null) { onToggle(word) } } }
    }

    /** The names in brackets at the start of most lines. A line without them offers its first word. */
    private fun tagsOf(line: String): List<String> {
        val tags = TAG.findAll(line).map { it.value }.distinct().take(6).toList()
        return tags.ifEmpty { listOfNotNull(line.split(' ', '\t', ',').firstOrNull { word -> word.count(Char::isLetter) >= 3 }?.trimEnd(':', '.')) }
    }

    companion object {
        /** Opens the page and connects. */
        fun show(port: Int? = null) {
            AppHost.openTool(ID)
            (AppHost.tools.find(ID)?.let(AppHost.tools::page) as? KernelLogTool)?.connect(port)
        }

        const val ID = "ps5.log"
        private const val PORT = "ps5.log.port"
        private const val PRIORITY = "ps5.log.priority"
        private val HANDLE = 56.dp
        private val TAG = Regex("""\[[^\[\],]{2,40}]""")
    }
}
