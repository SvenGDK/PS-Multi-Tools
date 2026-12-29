package com.psmultitools.app.tools.connection

import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.isImeVisible
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ExtendedFloatingActionButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.Hyphens
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.psmultitools.app.AppHost
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ConsoleInfo
import com.psmultitools.app.tools.editors.DraftStore
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.BottomSheet
import com.psmultitools.app.ui.BottomSpace
import com.psmultitools.app.ui.Chip
import com.psmultitools.app.ui.ChooseFiles
import com.psmultitools.app.ui.ChooseFolder
import com.psmultitools.app.ui.ConsoleField
import com.psmultitools.app.ui.DetailList
import com.psmultitools.app.ui.Edge
import com.psmultitools.app.ui.EmptyState
import com.psmultitools.app.ui.ExpandCard
import com.psmultitools.app.ui.Gap
import com.psmultitools.app.ui.Heading
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.IconAction
import com.psmultitools.app.ui.IconMenu
import com.psmultitools.app.ui.IconPlate
import com.psmultitools.app.ui.JobBar
import com.psmultitools.app.ui.LinkButton
import com.psmultitools.app.ui.ListCard
import com.psmultitools.app.ui.ListRow
import com.psmultitools.app.ui.LocalPageWidth
import com.psmultitools.app.ui.LogCard
import com.psmultitools.app.ui.LongTextField
import com.psmultitools.app.ui.MenuChoice
import com.psmultitools.app.ui.MenuItem
import com.psmultitools.app.ui.Notice
import com.psmultitools.app.ui.PasswordInput
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.ProgressCard
import com.psmultitools.app.ui.ResultCard
import com.psmultitools.app.ui.SearchInput
import com.psmultitools.app.ui.SecondaryButton
import com.psmultitools.app.ui.Text
import com.psmultitools.app.ui.TextInput
import com.psmultitools.app.ui.ToolPage
import com.psmultitools.app.ui.WidePage
import com.psmultitools.app.ui.flush
import com.psmultitools.app.ui.hasLargeText
import com.psmultitools.app.ui.isLowWindow
import com.psmultitools.app.ui.open
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.DetailRow
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.net.FtpEntry
import com.psmultitools.core.net.RemotePath
import com.psmultitools.core.text.Dates
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import kotlinx.coroutines.delay

/** An action for one or several entries. */
private class EntryAction(val label: String, val icon: ImageVector, val isDangerous: Boolean = false, val run: () -> Unit)

private fun actionsFor(tool: FtpTool, session: FtpTool.Session, entries: List<FtpEntry>): List<EntryAction> = buildList {
    val single = entries.singleOrNull()
    if (single != null && !single.isFolder) {
        add(EntryAction(t("Open"), AppIcons.ExternalLink) { tool.open(single) })
        if (tool.canEdit(single)) add(EntryAction(t("Edit"), AppIcons.Pencil) { tool.edit(single) })
    }
    add(EntryAction(t("Download"), AppIcons.Download) { tool.download(entries) })
    if (single != null && !single.isFolder) add(EntryAction(t(mark("button", "Share")), AppIcons.Share2) { tool.share(single) })
    if (single != null) add(EntryAction(t("Rename"), AppIcons.TextCursorInput) { tool.rename(single) })
    add(EntryAction(t("Copy path"), AppIcons.Copy) { tool.copyPath(entries) })
    if (session.offersRights) add(EntryAction(t("Permissions"), AppIcons.KeyRound) { tool.changeRights(entries) })
    add(EntryAction(t("Delete"), AppIcons.Trash, isDangerous = true) { tool.delete(entries) })
}

/** The first page: which console, and how to reach it. */
@Composable
internal fun FtpConnectPage(tool: FtpTool) = ToolPage(tool, hasPanel = false) {
    val state = tool.console
    tool.draft?.let { draft ->
        val name = "${draft.name} (${draft.address})"
        Notice(t("The changes to {0} are not saved.", name), AppIcons.Pencil, palette.warn, palette.warnSoft) {
            LinkButton(t("Discard changes"), AppIcons.Trash, Modifier.flush(), !tool.isReading) { tool.discardDraft() }
        }
    }
    AppCard {
        val help = t("Start {0} on the {1}, enter its IP address and connect.", FtpServer.of(state.console).name, ConsoleInfo.of(state.console).name)
        ConsoleField(state, !tool.isReading, help) { tool.problem = null }
        tool.problem?.let { Notice(it.text, AppIcons.CircleExclamationPoint, palette.bad, palette.badSoft) }
        if (tool.isReading) {
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f), Arrangement.spacedBy(8.dp)) {
                    Hint(t("Connecting"))
                    JobBar(null)
                }
                SecondaryButton(t("Cancel")) { tool.stopReading() }
            }
        } else {
            PrimaryButton(t("Connect"), AppIcons.PlugZap, Modifier.fillMaxWidth()) { tool.connect() }
        }
    }
    val address = state.address
    ExpandCard(t("User name and password"), summary = address.user.ifEmpty { t("Most consoles accept any name.") }) {
        Hint(t("Most consoles accept any name."))
        TextInput(
            address.user, { AppHost.settings.setConsole(state.console, state.address.copy(user = it)) }, t("User name"),
            placeholder = "anonymous", enabled = !tool.isReading, keyboard = KeyboardOptions(autoCorrectEnabled = false),
        )
        PasswordInput(address.password, { AppHost.settings.setConsole(state.console, state.address.copy(password = it)) }, t("Password"), Modifier.fillMaxWidth(), !tool.isReading)
    }
    Transfers(tool)
}

/** The files of the console. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun FtpBrowserPage(tool: FtpTool, session: FtpTool.Session) {
    val folder = tool.folder
    val selected = folder.selected
    val isWide = LocalPageWidth.current >= WidePage
    var hasPlaces by remember { mutableStateOf(false) }

    BackHandler(tool.isOpening || selected.isNotEmpty() || folder.filter != null || folder.path != "/") {
        when {
            tool.isOpening -> tool.stopReading()
            selected.isNotEmpty() -> folder.selectNone()
            folder.filter != null -> folder.filter = null
            else -> tool.go(RemotePath.folderOf(folder.path))
        }
    }
    BarPage(
        if (selected.isEmpty()) tool.info.name else t(selected.size, "{0} selected", "{0} selected", selected.size),
        if (selected.isEmpty()) AppIcons.ArrowLeft else AppIcons.X,
        if (selected.isEmpty()) t("Back") else t("Select none"),
        { if (selected.isEmpty()) AppHost.navigator.back() else folder.selectNone() },
        actions = {
            if (selected.isNotEmpty()) {
                IconAction(AppIcons.ListChecks, t("Select all"), enabled = selected.size < folder.shown.size) { folder.selectAll() }
            } else {
                IconAction(AppIcons.Search, t("Filter by name"), tint = if (folder.filter == null) palette.fgDim else palette.accentText) { folder.filter = if (folder.filter == null) "" else null }
                SortMenu(folder)
                MoreMenu(tool, session)
            }
        },
    ) {
        if (isWide) {
            Row(Modifier.weight(1f)) {
                FileArea(tool, session, true, {}, Modifier.weight(3f))
                Column(Modifier.weight(2f).fillMaxSize().verticalScroll(rememberScrollState()).padding(start = Gap / 2, end = Edge, top = 4.dp), Arrangement.spacedBy(Gap)) {
                    val open = tool.details
                    if (selected.isNotEmpty()) SelectionCard(tool, session, selected) else if (open != null) AppCard { EntryDetails(tool, session, open) { tool.details = null } }
                    Transfers(tool)
                    Places(tool, session)
                    BottomSpace()
                }
            }
        } else {
            FileArea(tool, session, false, { hasPlaces = true }, Modifier.weight(1f))
            val hasPanel = tool.isBusy || tool.result != null || tool.waiting.isNotEmpty() || tool.sideJobs.isNotEmpty()
            if (selected.isNotEmpty()) {
                SelectionBar(actionsFor(tool, session, selected))
            } else if (hasPanel && !WindowInsets.isImeVisible) {
                Column {
                    HorizontalDivider(color = palette.line)
                    Column(
                        Modifier.fillMaxWidth().heightIn(max = 260.dp).verticalScroll(rememberScrollState()).navigationBarsPadding().padding(horizontal = Edge, vertical = 8.dp),
                        Arrangement.spacedBy(8.dp),
                    ) { Transfers(tool) }
                }
            }
        }
    }
    val details = tool.details
    if (!isWide && details != null) BottomSheet({ tool.details = null }) { EntryDetails(tool, session, details, null) }
    if (!isWide && hasPlaces) {
        BottomSheet({ hasPlaces = false }) {
            Places(tool, session) { hasPlaces = false }
        }
    }
}

@Composable
private fun SortMenu(folder: FtpFolder) = IconMenu(AppIcons.ArrowUpDown, t("Sort")) { close ->
    FtpOrder.entries.forEach { order ->
        OrderItem(order.label, folder.sorting.isDescending.takeIf { order == folder.sorting.order }) {
            folder.sort(order)
            close()
        }
    }
}

/** Like the other choices in menus, but with an arrow that shows the direction. [isDescending] is null when the list has another order. */
@Composable
private fun OrderItem(text: String, isDescending: Boolean?, onClick: () -> Unit) = DropdownMenuItem(
    { Text(text, style = MaterialTheme.typography.bodyLarge, color = if (isDescending == null) palette.fg else palette.accentText) },
    onClick,
    Modifier.heightIn(min = 48.dp).semantics { selected = isDescending != null },
    leadingIcon = { if (isDescending == null) Spacer(Modifier.size(20.dp)) else Icon(if (isDescending) AppIcons.ArrowDown else AppIcons.ArrowUp, null, Modifier.size(20.dp), palette.accentText) },
)

@Composable
private fun MoreMenu(tool: FtpTool, session: FtpTool.Session) = IconMenu { close ->
    val folder = tool.folder

    @Composable
    fun item(text: String, icon: ImageVector, enabled: Boolean = true, onClick: () -> Unit) = MenuItem(text, icon, enabled) {
        close()
        onClick()
    }
    val isFavorite = folder.path in session.favorites.paths
    item(t("Read again"), AppIcons.RefreshCw) { tool.refresh() }
    item(t("Select all"), AppIcons.ListChecks, folder.shown.isNotEmpty()) { folder.selectAll() }
    item(t("New folder"), AppIcons.FolderPlus) { tool.addFolder() }
    if (folder.path != "/") item(if (isFavorite) t("Remove from favorites") else t("Add to favorites"), AppIcons.Star) { session.favorites.set(folder.path, !isFavorite) }
    HorizontalDivider(color = palette.line)
    item(t("Send FTP command"), AppIcons.Terminal) { tool.sendCommand() }
    if (session.console != ConsoleId.PS3) item(t("Make system folders writable"), AppIcons.LockOpen) { tool.remount() }
    item(t("Disconnect"), AppIcons.Unplug) { tool.disconnect() }
}

/** The way to the open folder, the list, and the button for uploads. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun FileArea(tool: FtpTool, session: FtpTool.Session, isWide: Boolean, onPlaces: () -> Unit, modifier: Modifier) {
    val folder = tool.folder
    val filter = folder.filter
    var isPulled by remember { mutableStateOf(false) }
    LaunchedEffect(tool.isReading) { if (!tool.isReading) isPulled = false }
    Box(modifier.fillMaxSize()) {
        Column {
            if (filter == null) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    PathLine(ConsoleInfo.of(session.console).name, folder.path, Modifier.weight(1f)) { tool.go(it) }
                    if (!isWide) IconAction(AppIcons.Star, t("Frequently used folders"), Modifier.padding(end = 4.dp), onClick = onPlaces)
                }
            } else {
                SearchInput(filter, { folder.filter = it }, t("Filter by name"), Modifier.padding(horizontal = Edge, vertical = 2.dp), takesFocus = true)
            }
            Box(Modifier.fillMaxWidth().height(4.dp).padding(horizontal = Edge)) { if (tool.isReading && !isPulled) JobBar(null) }
            tool.problem?.let { ProblemNotice(it, tool) }
            PullToRefreshBox(isPulled, { isPulled = true; tool.refresh() }, Modifier.weight(1f)) { FileList(tool, session, isWide) }
        }
        if (folder.selected.isEmpty() && filter == null) UploadButton(tool, Modifier.align(Alignment.BottomEnd))
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ProblemNotice(problem: FtpTool.Problem, tool: FtpTool) = Notice(problem.text, AppIcons.CircleExclamationPoint, palette.bad, palette.badSoft, Modifier.padding(horizontal = Edge, vertical = 4.dp)) {
    FlowRow(Modifier.flush()) {
        if (problem.folder != null) LinkButton(t("Read again"), AppIcons.RefreshCw) { tool.go(problem.folder) }
        LinkButton(t("Close"), AppIcons.X) { tool.problem = null }
    }
}

/** Every folder on the way is a link. */
@Composable
private fun PathLine(console: String, path: String, modifier: Modifier, onOpen: (String) -> Unit) {
    val scroll = rememberScrollState()
    LaunchedEffect(path, scroll.maxValue) { scroll.animateScrollTo(scroll.maxValue) }
    Row(modifier.horizontalScroll(scroll).padding(horizontal = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        val names = path.split('/').filter { it.isNotEmpty() }
        Crumb(console, names.isEmpty()) { onOpen("/") }
        names.forEachIndexed { i, name ->
            Icon(AppIcons.ChevronRight, null, Modifier.size(14.dp), palette.fgMuted)
            Crumb(name, i == names.lastIndex) { onOpen("/" + names.take(i + 1).joinToString("/")) }
        }
    }
}

@Composable
private fun Crumb(name: String, isLast: Boolean, onClick: () -> Unit) {
    Box(Modifier.clip(MaterialTheme.shapes.small).clickable(!isLast, role = Role.Button, onClick = onClick).heightIn(min = 48.dp).widthIn(min = 40.dp, max = 240.dp).padding(horizontal = 8.dp), Alignment.Center) {
        Text(name, style = MaterialTheme.typography.titleSmall, color = if (isLast) palette.fg else palette.accentText, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

@Composable
private fun FileList(tool: FtpTool, session: FtpTool.Session, isWide: Boolean) {
    val folder = tool.folder
    val entries = folder.shown
    val isSelecting = folder.selected.isNotEmpty()
    val bar = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()
    LazyColumn(Modifier.fillMaxSize(), folder.scroll, PaddingValues(bottom = 88.dp + bar)) {
        if (!isWide && folder.path == "/" && folder.filter == null && !isSelecting) {
            item(contentType = "places") {
                Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = Edge, vertical = 4.dp), Arrangement.spacedBy(8.dp)) {
                    FtpServer.of(session.console).places.forEach { place -> Chip(place.name, false, onClick = { tool.go(place.path) }) }
                }
            }
        }
        if (entries.isEmpty()) {
            item(contentType = "empty") {
                if (folder.isEmpty) EmptyState(AppIcons.FolderOpen, t("The folder is empty."), "") else EmptyState(AppIcons.Search, t("Nothing matches the filter."), "")
            }
        }
        items(entries, { it.path }, { "entry" }) { entry ->
            EntryRow(
                entry, folder.isSelected(entry), isSelecting, entry.path in folder.changed || isWide && tool.details?.path == entry.path,
                onClick = { tool.tap(entry) }, onHold = { folder.toggle(entry) }, onMore = { tool.details = entry },
            )
        }
    }
}

@Composable
private fun EntryRow(entry: FtpEntry, isSelected: Boolean, isSelecting: Boolean, isMarked: Boolean, onClick: () -> Unit, onHold: () -> Unit, onMore: () -> Unit) {
    val background = if (isSelected) palette.accentSelection else if (isMarked) palette.accentSoft else Color.Transparent
    Row(
        Modifier.fillMaxWidth().background(background).combinedClickable(onLongClickLabel = t("Select"), onLongClick = onHold, onClick = onClick).semantics { selected = isSelected }
            .heightIn(min = 60.dp).padding(start = Edge, end = 4.dp, top = 6.dp, bottom = 6.dp),
        Arrangement.spacedBy(14.dp),
        Alignment.CenterVertically,
    ) {
        EntryIcon(entry, isSelected)
        Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
            Text(entry.name, style = MaterialTheme.typography.bodyLarge, color = palette.fg, maxLines = 2, overflow = TextOverflow.Ellipsis)
            val date = remember(entry) { dateOf(entry) }
            if (!entry.isFolder || date.isNotEmpty()) {
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    if (entry.isLink) Hint(t("Link"), maxLines = 1) else if (!entry.isFolder) Hint(ByteSize.format(entry.size), maxLines = 1)
                    if (date.isNotEmpty()) Hint(date, maxLines = if (hasLargeText) 2 else 1)
                }
            }
        }
        // An IconAction with its tooltip in every row would make the list slow.
        if (isSelecting) Spacer(Modifier.size(12.dp))
        else Box(Modifier.size(48.dp).clip(CircleShape).clickable(role = Role.Button, onClick = onMore), Alignment.Center) { Icon(AppIcons.EllipsisVertical, t("Details"), Modifier.size(22.dp), palette.fgDim) }
    }
}

@Composable
private fun EntryIcon(entry: FtpEntry, isSelected: Boolean) = when {
    isSelected -> IconPlate(AppIcons.Check, palette.fgOnAccent, palette.accent)
    entry.isFolder -> IconPlate(AppIcons.Folder, palette.accentText, palette.accentSoft)
    else -> IconPlate(iconOf(entry), palette.fgDim, palette.bgControl)
}

private fun iconOf(entry: FtpEntry): ImageVector = if (entry.isLink) AppIcons.Link else when (FileNames.extension(entry.name)) {
    ".pkg" -> AppIcons.Package
    ".png", ".jpg", ".jpeg", ".gif", ".webp", ".dds", ".jxr", ".bmp" -> AppIcons.FileImage
    ".mp4", ".webm", ".mkv", ".avi", ".pam", ".pamf" -> AppIcons.FileVideoCamera
    ".mp3", ".at3", ".at9", ".wav", ".ogg", ".flac" -> AppIcons.FileMusic
    ".zip", ".7z", ".rar", ".tar", ".gz", ".xz" -> AppIcons.FileArchive
    ".iso", ".cso", ".img", ".chd", ".exfat", ".ffpkg" -> AppIcons.Disc3
    ".elf", ".bin", ".self", ".sprx", ".prx", ".sys" -> AppIcons.FileCog
    ".json", ".xml", ".js", ".lua", ".html", ".css", ".py", ".sh" -> AppIcons.FileCode
    ".txt", ".ini", ".cfg", ".conf", ".log", ".md", ".csv" -> AppIcons.FileText
    else -> AppIcons.File
}

private fun dateOf(entry: FtpEntry): String = if (entry.modified <= 0) "" else Dates.dateTime(entry.modified)

@Composable
private fun UploadButton(tool: FtpTool, modifier: Modifier) {
    val folder = tool.folder
    val files = rememberLauncherForActivityResult(ChooseFiles) { if (it.isNotEmpty()) tool.uploadFiles(it, folder.path) }
    val tree = rememberLauncherForActivityResult(ChooseFolder) { if (it != null) tool.uploadFolder(it, folder.path) }
    var isOpen by remember { mutableStateOf(false) }
    val isAtTop by remember { derivedStateOf { folder.scroll.firstVisibleItemIndex == 0 } }
    Box(modifier.navigationBarsPadding().padding(Edge)) {
        ExtendedFloatingActionButton(
            { Text(t("Upload"), style = MaterialTheme.typography.labelLarge) },
            { Icon(AppIcons.Upload, t("Upload"), Modifier.size(20.dp)) },
            { isOpen = true },
            expanded = isAtTop,
            containerColor = palette.accent,
            contentColor = palette.fgOnAccent,
        )
        DropdownMenu(isOpen, { isOpen = false }, containerColor = palette.bgPopup) {
            MenuItem(t("Upload files"), AppIcons.FilePlus) {
                isOpen = false
                files.open(arrayOf("*/*"))
            }
            MenuItem(t("Upload folder"), AppIcons.FolderInput) {
                isOpen = false
                tree.open(null)
            }
            MenuItem(t("New folder"), AppIcons.FolderPlus) {
                isOpen = false
                tool.addFolder()
            }
        }
    }
}

/** The actions for the selection, below the list where the thumb is. */
@Composable
private fun SelectionBar(actions: List<EntryAction>) {
    Surface(color = palette.bgCard) {
        Column {
            HorizontalDivider(color = palette.line)
            // Five buttons fit next to each other on the smallest phones only with short words.
            val first = if (actions.size <= 4) actions else actions.filter { it.label in listOf(t("Download"), t("Copy path"), t("Delete")) }
            val rest = actions - first.toSet()
            Row(Modifier.fillMaxWidth().navigationBarsPadding().padding(horizontal = 8.dp, vertical = 4.dp)) {
                first.forEach { ActionButton(it.label, it.icon, it.isDangerous, Modifier.weight(1f), it.run) }
                if (rest.isNotEmpty()) {
                    var isOpen by remember { mutableStateOf(false) }
                    Box(Modifier.weight(1f)) {
                        ActionButton(t("More options"), AppIcons.Ellipsis, false, Modifier.fillMaxWidth()) { isOpen = true }
                        DropdownMenu(isOpen, { isOpen = false }, containerColor = palette.bgPopup) {
                            rest.forEach { action ->
                                MenuItem(action.label, action.icon) {
                                    isOpen = false
                                    action.run()
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun ActionButton(label: String, icon: ImageVector, isDangerous: Boolean, modifier: Modifier, onClick: () -> Unit) {
    val color = if (isDangerous) palette.bad else palette.fg
    Column(
        modifier.clip(MaterialTheme.shapes.small).clickable(role = Role.Button, onClick = onClick).heightIn(min = 60.dp).padding(horizontal = 4.dp, vertical = 8.dp),
        Arrangement.spacedBy(4.dp, Alignment.CenterVertically),
        Alignment.CenterHorizontally,
    ) {
        Icon(icon, null, Modifier.size(22.dp), if (isDangerous) palette.bad else palette.accentText)
        Text(label, style = MaterialTheme.typography.labelMedium.copy(hyphens = Hyphens.Auto), color = color, textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis)
    }
}

/** All actions at once, so nothing hides in a menu. */
@Composable
private fun ActionGrid(actions: List<EntryAction>) {
    val columns = if (hasLargeText) 2 else if (LocalDensity.current.fontScale > 1.15f || LocalPageWidth.current in WidePage..800.dp) 3 else 4
    Column {
        actions.chunked(columns).forEach { row ->
            Row {
                row.forEach { ActionButton(it.label, it.icon, it.isDangerous, Modifier.weight(1f), it.run) }
                repeat(columns - row.size) { Spacer(Modifier.weight(1f)) }
            }
        }
    }
}

@Composable
private fun SelectionCard(tool: FtpTool, session: FtpTool.Session, entries: List<FtpEntry>) = AppCard {
    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Heading(t(entries.size, "{0} selected", "{0} selected", entries.size))
        val files = entries.filter { !it.isFolder && !it.isLink }
        if (files.isNotEmpty()) Hint(ByteSize.format(files.sumOf { it.size }))
    }
    ActionGrid(actionsFor(tool, session, entries))
}

@Composable
private fun EntryDetails(tool: FtpTool, session: FtpTool.Session, entry: FtpEntry, onClose: (() -> Unit)?) {
    LaunchedEffect(entry.path) { tool.loadRights(entry) }
    Row(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically) {
        EntryIcon(entry, false)
        SelectionContainer(Modifier.weight(1f)) { Text(entry.name, style = MaterialTheme.typography.titleMedium, color = palette.fg, isExact = true) }
        if (onClose != null) IconAction(AppIcons.X, t("Close"), onClick = onClose)
    }
    ActionGrid(actionsFor(tool, session, listOf(entry)))
    val rows = buildList {
        add(DetailRow(t("Type"), if (entry.isLink) t("Link") else if (entry.isFolder) t("Folder") else t("File")))
        if (!entry.isFolder && !entry.isLink) add(DetailRow(t("Size"), ByteSize.format(entry.size)))
        dateOf(entry).let { if (it.isNotEmpty()) add(DetailRow(t("Modified"), it)) }
        entry.mode?.let { add(DetailRow(t("Permissions"), it.toString().padStart(3, '0'))) }
        if (entry.owner.isNotEmpty()) add(DetailRow(t("Owner"), entry.owner))
        add(DetailRow(t("Path"), entry.path))
    }
    DetailList(rows)
}

/** Own favorites and the folders that most people need. */
@Composable
private fun Places(tool: FtpTool, session: FtpTool.Session, onOpen: () -> Unit = {}) {
    fun open(path: String) {
        onOpen()
        tool.go(path)
    }
    val favorites = session.favorites.paths
    if (favorites.isNotEmpty()) {
        Heading(t("Favorites"))
        ListCard {
            favorites.forEach { path ->
                ListRow(
                    RemotePath.nameOf(path),
                    text = path,
                    leading = { Icon(AppIcons.Star, null, Modifier.size(22.dp), palette.accentText) },
                    trailing = { IconAction(AppIcons.X, t("Remove from favorites")) { session.favorites.set(path, false) } },
                ) { open(path) }
            }
        }
    }
    Heading(t("Frequently used folders"))
    ListCard {
        FtpServer.of(session.console).places.forEach { place ->
            ListRow(place.name, text = place.path, leading = { Icon(AppIcons.Folder, null, Modifier.size(22.dp), palette.accentText) }) { open(place.path) }
        }
    }
}

/** The running transfer, the ones after it, and what has become of the last one. */
@Composable
private fun Transfers(tool: FtpTool) {
    val job = tool.job
    if (job != null && job.isActive) ProgressCard(job, tool::cancel)
    val result = tool.result
    if (result != null) ResultCard(result) { tool.result = null }
    tool.sideJobs.forEach { side -> ProgressCard(side) { AppHost.jobs.cancel(side) } }
    if (tool.waiting.isNotEmpty()) WaitingTransfers(tool)
    // The log needs room that the list could use, so it has to say more than the result.
    if (result != null && tool.log.lines.any { it != t("Canceled.") && it != t("Error: {0}", result.message) }) LogCard(tool.log, isOpen = false)
}

@Composable
private fun WaitingTransfers(tool: FtpTool) = AppCard(spacing = 4.dp) {
    Heading(t("Waiting"))
    tool.waiting.forEach { transfer ->
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(if (transfer.isUpload) AppIcons.Upload else AppIcons.Download, if (transfer.isUpload) t("Upload") else t("Download"), Modifier.size(20.dp), palette.fgDim)
            Text(transfer.names, Modifier.weight(1f), style = MaterialTheme.typography.bodyLarge, color = palette.fg, maxLines = 2, overflow = TextOverflow.Ellipsis)
            IconAction(AppIcons.X, t("Remove")) { tool.waiting -= transfer }
        }
    }
    if (!tool.isTransferring) SecondaryButton(t("Continue"), AppIcons.Play) { tool.runTransfers() }
}

/** A text file of the console. */
@Composable
internal fun FtpEditorPage(tool: FtpTool, open: FtpTool.OpenText) {
    val document = open.document
    BackHandler { tool.closeEditor() }
    LaunchedEffect(document.version) {
        if (document.version == 0) return@LaunchedEffect
        delay(DraftStore.WAIT)
        tool.keepDraft()
    }
    BarPage(
        open.entry.name, AppIcons.X, t("Close"), { tool.closeEditor() },
        actions = {
            IconAction(AppIcons.Undo2, t("Undo"), enabled = document.version > 0) { document.undo() }
            IconAction(AppIcons.Redo2, t("Redo"), enabled = document.version > 0) { document.redo() }
            IconAction(AppIcons.Save, t("Save"), enabled = document.hasChanges && !tool.isReading, tint = palette.accentText) { tool.save(open) }
            IconMenu { close ->
                MenuChoice(t("Wrap lines"), document.wrapsLines) {
                    document.wrapsLines = !document.wrapsLines
                    close()
                }
            }
        },
    ) {
        // A phone that is turned sideways has only room for a few lines above an open keyboard.
        if (!isLowWindow()) Hint(open.entry.path, Modifier.padding(horizontal = Edge), maxLines = 1)
        Box(Modifier.fillMaxWidth().height(4.dp).padding(horizontal = Edge)) { if (tool.isReading || !document.isReady) JobBar(null) }
        tool.problem?.let { ProblemNotice(it, tool) }
        LongTextField(document, open.entry.name, Modifier.weight(1f).fillMaxWidth().navigationBarsPadding())
    }
}
