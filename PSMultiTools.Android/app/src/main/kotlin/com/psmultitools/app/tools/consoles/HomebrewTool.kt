package com.psmultitools.app.tools.consoles

import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.JobKind
import com.psmultitools.app.jobs.JobState
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.net.LocalNetworkPermissionException
import com.psmultitools.app.settings.ConsoleAddress
import com.psmultitools.app.storage.FileActions
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ConsoleInfo
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.BottomSpace
import com.psmultitools.app.ui.CardRow
import com.psmultitools.app.ui.ChipChoice
import com.psmultitools.app.ui.ChooseFile
import com.psmultitools.app.ui.ChooseFiles
import com.psmultitools.app.ui.ConsoleField
import com.psmultitools.app.ui.ConsoleState
import com.psmultitools.app.ui.Edge
import com.psmultitools.app.ui.EmptyState
import com.psmultitools.app.ui.ErrorText
import com.psmultitools.app.ui.ExpandCard
import com.psmultitools.app.ui.GameIcon
import com.psmultitools.app.ui.Gap
import com.psmultitools.app.ui.GroupTitle
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.IconAction
import com.psmultitools.app.ui.JobBar
import com.psmultitools.app.ui.JobPanel
import com.psmultitools.app.ui.JobPanelEffect
import com.psmultitools.app.ui.LinkButton
import com.psmultitools.app.ui.ListCard
import com.psmultitools.app.ui.LocalPageWidth
import com.psmultitools.app.ui.PageFrame
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.RowDivider
import com.psmultitools.app.ui.SearchInput
import com.psmultitools.app.ui.SecondaryButton
import com.psmultitools.app.ui.Text
import com.psmultitools.app.ui.TextInput
import com.psmultitools.app.ui.WidePage
import com.psmultitools.app.ui.atMost
import com.psmultitools.app.ui.open
import com.psmultitools.app.ui.readFiles
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.describe
import com.psmultitools.core.io.readAll
import com.psmultitools.core.net.ConsoleFtp
import com.psmultitools.core.net.FtpEntry
import com.psmultitools.core.net.RemotePath
import com.psmultitools.core.ps5.Homebrew
import com.psmultitools.core.ps5.HomebrewContent
import com.psmultitools.core.ps5.HomebrewEntry
import com.psmultitools.core.ps5.HomebrewManager
import com.psmultitools.core.ps5.HomebrewScript
import com.psmultitools.core.ps5.HomebrewState
import com.psmultitools.core.ps5.ScriptField
import com.psmultitools.core.ps5.WebSrv
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Manages the homebrew of the payload websrv: list, settings, icons, ROMs and media files. */
class HomebrewTool(info: ToolInfo) : Tool(info) {
    private enum class Tab { Settings, Roms, Media }

    /** The files of the open tab. [files] is null until the first list is there. */
    private class Listing(val folder: String, val files: List<FtpEntry>? = null, val error: String? = null)

    private val console = ConsoleState(ConsoleId.PS5)
    private val manager = HomebrewManager()
    private val pictures = RomPictures(manager)
    private val backups = BackupList(TOOL_ID)

    /** The console of the list. All tools share the address field, so it can name another one by now. */
    private var connected by mutableStateOf<ConsoleAddress?>(null)

    /** True while the app reads the list once more. A wide page keeps its two columns meanwhile. */
    private var isReadingAgain by mutableStateOf(false)

    /** Folder of the open homebrew on the console, null for the list. */
    private var opened by mutableStateOf<String?>(null)
    private var tab by mutableStateOf(Tab.Settings)
    private var listing by mutableStateOf<Listing?>(null)
    private var openFile by mutableStateOf<String?>(null)
    private var filter by mutableStateOf("")

    /** Path of the file whose row shows the progress of the running job. Null when it stands at the top of the page. */
    private var jobFile by mutableStateOf<String?>(null)

    /** Why the last job of the open file has failed. */
    private var fileProblem by mutableStateOf<String?>(null)

    /** Changed values by the folder of their homebrew. They stay until the user saves or undoes them. */
    private var drafts by mutableStateOf(emptyMap<String, Map<ScriptField, String>>())

    override fun onShown() = launch { backups.refresh() }

    private fun connect() = launch {
        val address = addressOf(console, isHidden = manager.state.value.isConnected) ?: return@launch
        if (address.host != connected?.host) {
            // The changes belong to the console of the old list.
            val count = drafts.values.sumOf { it.size }
            val question = t(count, "{0} change on this page will be lost.", "{0} changes on this page will be lost.", count)
            if (count > 0 && !AppHost.dialogs.confirm(t("Connect"), question, t("Connect"), isDangerous = true)) return@launch
            drafts = emptyMap()
            opened = null
        }
        connected = address
        isReadingAgain = manager.state.value.isConnected
        perform(t("Connecting"), JobKind.Console) {
            manager.connect(address.ftp, it)
            null
        }
        isReadingAgain = false
        manager.state.value.entries?.let { entries -> drafts = drafts.filterKeys { path -> entries.any { it.item.path == path } } }
        listing = null
        tab = Tab.Settings
        pictures.clear()
    }

    /** The console of the list. Without a list it is the one of the address field. */
    private fun currentAddress(): ConsoleAddress? = if (manager.state.value.isConnected) connected else addressOf(console, isHidden = false)

    private fun open(entry: HomebrewEntry) {
        if (opened == entry.item.path) return
        forgetResult()
        opened = entry.item.path
        tab = Tab.Settings
        listing = null
        openFile = null
    }

    private fun closeEntry() {
        forgetResult()
        opened = null
        openFile = null
    }

    private fun openTab(entry: HomebrewEntry, next: Tab) {
        tab = next
        openFile = null
        filter = ""
        contentOf(next)?.let { loadFiles(entry, it) }
    }

    private fun contentOf(tab: Tab): HomebrewContent? = when (tab) {
        Tab.Settings -> null
        Tab.Roms -> HomebrewContent.Roms
        Tab.Media -> HomebrewContent.Media
    }

    private fun loadFiles(entry: HomebrewEntry, content: HomebrewContent) = launch {
        val folder = entry.folderOf(content) ?: return@launch
        // The old list stays visible until the new one is there.
        val current = Listing(folder, listing?.takeIf { it.folder == folder }?.files)
        listing = current
        val found = try {
            Listing(folder, withContext(Dispatchers.IO) { manager.files(entry, content, Operation()) })
        } catch (error: Exception) {
            Listing(folder, error = describe(error))
        }
        // The user can be on another tab already.
        if (listing === current) listing = found
    }

    private fun edit(entry: HomebrewEntry, field: ScriptField, text: String) {
        val path = entry.item.path
        val values = drafts[path].orEmpty().let { if (text == entry.values[field]) it - field else it + (field to text) }
        drafts = if (values.isEmpty()) drafts - path else drafts + (path to values)
    }

    /** What is wrong with the code in a field. An open bracket would break the whole script. */
    private fun problemOf(field: ScriptField, text: String): String? = try {
        val script = HomebrewScript.parse("const ARGS = [];\nconst ENVVARS = {};")
        if (field == ScriptField.Arguments) script.arguments = text
        if (field == ScriptField.Environment) script.environment = text
        null
    } catch (error: UserException) {
        error.message
    }

    private suspend fun confirmReplacement(title: String, path: String, host: String, action: String): Boolean =
        AppHost.dialogs.confirm(title, t("This replaces {0} on the PS5 at {1}. The app saves the original on this device first.", path, host), action)

    private fun save(entry: HomebrewEntry) = launch {
        val address = connected?.ftp ?: return@launch
        val changes = drafts[entry.item.path].orEmpty()
        if (changes.any { (field, text) -> problemOf(field, text) != null } || !confirmReplacement(t("Save homebrew.js"), entry.item.scriptPath, address.host, t("Save"))) return@launch
        perform(t("Save homebrew.js"), JobKind.Console) { operation ->
            val original = operation.guard(ConsoleFtp.connectToAny(address, operation)) { it.read(entry.item.scriptPath, operation) }
            if (original != null) AppHost.backups.create(address.host, TOOL_ID, t("homebrew.js of {0} changed", entry.name)).add(Homebrew.SCRIPT_NAME, entry.item.scriptPath, original)
            ToolResult(manager.save(entry, entry.values + changes, operation))
        } ?: return@launch
        drafts = drafts - entry.item.path
        backups.refresh()
    }

    private fun replaceIcon(entry: HomebrewEntry, file: StorageFile) = launch {
        val address = connected?.ftp ?: return@launch
        if (!confirmReplacement(t("Replace icon"), entry.item.iconPath, address.host, t("Replace"))) return@launch
        perform(t("Replace icon"), JobKind.Console) { operation ->
            val png = HomebrewPictures.convert(read(file), isPng = true, HomebrewPictures.ICON)
            entry.icon?.let { AppHost.backups.create(address.host, TOOL_ID, t("icon of {0} replaced", entry.name)).add("icon0.png", entry.item.iconPath, it) }
            ToolResult(manager.replaceIcon(entry, png, operation))
        }
        backups.refresh()
    }

    private fun restore() = launch {
        val address = currentAddress()?.ftp ?: return@launch
        val backup = backups.choose() ?: return@launch
        val question = t("The files from the backup \"{0}\" will be written to the PS5 at {1}. Changes that the console has made since then will be lost.", backup.title, address.host)
        if (!AppHost.dialogs.confirm(t("Restore the backup"), question, t("Restore"), isDangerous = true)) return@launch
        val isConnected = manager.state.value.isConnected
        perform(t(mark("name of a running job", "Restore a backup")), JobKind.Console) { operation ->
            // Without a guard: after "Cancel" the connection still has to remove the unfinished file.
            ConsoleFtp.connectToAny(address, operation).use { backup.restore(it, operation) }
            // The page shows the restored values.
            if (isConnected) manager.connect(address, operation)
            ToolResult(t("The original files are back on the PS5."))
        }
        pictures.clear()
    }

    private fun install() = launch {
        val folder = AppHost.pickers.folder() ?: return@launch
        val problem = try {
            withContext(Dispatchers.IO) { Homebrew.checkFolder(folder) }
        } catch (error: Exception) {
            describe(error)
        }
        if (problem != null) {
            refuse(problem)
            return@launch
        }
        val update = manager.updateQuestion(folder)
        val isAllowed = if (update != null) AppHost.dialogs.confirm(t("Update the homebrew"), update, t(mark("button", "Update")))
        else AppHost.dialogs.confirm(t("Install {0}", folder.name), t("This copies the folder to {0} on the PS5.", Homebrew.MAIN_FOLDER), t("Install"))
        if (!isAllowed) return@launch
        perform(t("Install {0}", folder.name), JobKind.Console) { ToolResult(manager.install(folder, it)) } ?: return@launch
        opened = RemotePath.combine(Homebrew.MAIN_FOLDER, folder.name)
        tab = Tab.Settings
    }

    private fun delete(entry: HomebrewEntry) = launch {
        if (!AppHost.dialogs.confirm(t("Delete the homebrew"), manager.deleteQuestion(entry), t("Delete"), isDangerous = true)) return@launch
        perform(t("Delete {0}", entry.name), JobKind.Console) { ToolResult(manager.delete(entry, it)) } ?: return@launch
        drafts = drafts - entry.item.path
        if (opened == entry.item.path) opened = null
    }

    private fun upload(entry: HomebrewEntry, content: HomebrewContent, files: List<StorageFile>) = launch {
        val folder = entry.folderOf(content) ?: return@launch
        val replaced = manager.replaceQuestion(entry, content, listing?.files.orEmpty(), files)
        val isAllowed = if (replaced != null) AppHost.dialogs.confirm(t("Replace files"), replaced, t("Replace")) else {
            val size = ByteSize.format(files.sumOf { it.size })
            AppHost.dialogs.confirm(t("Add files"), t(files.size, "This copies {0} file ({1}) to {2} on the PS5.", "This copies {0} files ({1}) to {2} on the PS5.", files.size, size, folder), t("Add files"))
        }
        if (!isAllowed) return@launch
        perform(t(mark("name of a running job", "Upload files")), JobKind.Console) { ToolResult(manager.upload(entry, content, files, it)) }
        // Also after a failure, because some of the files can be there. The new ones can be pictures of ROMs.
        pictures.clear()
        loadFiles(entry, content)
    }

    /** Runs a job for the open file. Its row shows the progress and the problem, so the list keeps its place. */
    private suspend fun performFor(file: FtpEntry, title: String, work: (Operation) -> ToolResult): Boolean {
        jobFile = file.path
        fileProblem = null
        val isDone = perform(title, JobKind.Console, work = work) != null
        jobFile = null
        val isFailure = !isDone && job?.state != JobState.Cancelled
        // The user can be elsewhere by now. Then the problem stays at the top of the page.
        if (isFailure && openFile != file.path) return false
        if (isFailure) fileProblem = result?.message else result?.let { AppHost.toast(it.message) }
        forgetResult()
        return isDone
    }

    private fun deleteFile(content: HomebrewContent, file: FtpEntry) = launch {
        if (!AppHost.dialogs.confirm(t("Delete the file"), manager.deleteQuestion(file, content), t("Delete"), isDangerous = true)) return@launch
        val isDeleted = performFor(file, t("Delete {0}", file.name)) {
            manager.delete(file, content, it)
            ToolResult(t("{0} was deleted.", file.name))
        }
        if (isDeleted) listing = listing?.let { list -> Listing(list.folder, list.files?.filter { it.path != file.path }, list.error) }
    }

    private fun replacePicture(entry: HomebrewEntry, rom: FtpEntry, file: StorageFile) = launch {
        val address = connected?.ftp ?: return@launch
        val isNew = pictures.cached(rom) == null
        val title = if (isNew) t("Add picture") else t("Replace picture")
        val question = t("{0} will be the picture of {1} on the PS5.", file.name, rom.name) + if (isNew) "" else " " + t("The app saves the old picture on this device first.")
        if (!AppHost.dialogs.confirm(title, question, t("Save"))) return@launch
        performFor(rom, title) { operation ->
            val picture = HomebrewPictures.convert(read(file), entry.pictureExtension == ".png", HomebrewPictures.ROM)
            val path = Homebrew.picturePath(rom.path, entry.pictureExtension)
            val original = operation.guard(ConsoleFtp.connectToAny(address, operation)) { it.read(path, operation) }
            if (original != null) AppHost.backups.create(address.host, TOOL_ID, t("picture of {0} replaced", rom.name)).add(RemotePath.nameOf(path), path, original)
            manager.replacePicture(entry, rom, picture, operation)
            ToolResult(t("The PS5 has the new picture of {0}.", rom.name))
        }
        // Also after a failure, because the console can have the new picture already.
        pictures.forget(rom)
        backups.refresh()
    }

    private fun read(file: StorageFile): ByteArray = file.open().use { it.readAll(MAX_PICTURE) }

    /** Opens a page of websrv in the browser of this device. */
    private fun browse(path: String) = launch {
        val address = currentAddress() ?: return@launch
        if (!AppHost.permissions.localNetwork()) {
            refuse(describe(LocalNetworkPermissionException()))
            return@launch
        }
        load(t("Open websrv")) { WebSrv.pageAddress(address.host, path) }?.let(FileActions::browse)
    }

    private fun start(entry: HomebrewEntry, command: Pair<String, List<String>>) = launch {
        val address = connected ?: return@launch
        perform(t("Start {0}", entry.name), JobKind.Console) {
            WebSrv.start(address.host, command.first, entry.item.path, command.second, it)
            ToolResult(t("{0} is starting on the console.", entry.name))
        }
    }

    /** Program and arguments of a homebrew. Null when its script decides them, for example from a list of ROMs. Then only the page of websrv can start it. */
    private fun commandOf(entry: HomebrewEntry): Pair<String, List<String>>? {
        if (!entry.item.hasScript) return RemotePath.combine(entry.item.path, Homebrew.PROGRAM_NAME) to emptyList()
        val values = entry.values
        val program = values[ScriptField.Program]?.takeIf { it.isNotEmpty() && !isCalculated(it) } ?: return null
        if (listOf(ScriptField.Environment, ScriptField.RomFolder, ScriptField.MediaFolder).any { !values[it].isNullOrEmpty() }) return null
        val list = values[ScriptField.Arguments].orEmpty()
        if (!plainArguments.matches(list)) return null
        return RemotePath.combine(entry.item.path, program) to argument.findAll(list).map { it.groupValues[1] + it.groupValues[2] }.toList()
    }

    /** True for a template text with variables, for example "${window.workingDir}/media". Only the script knows its value. */
    private fun isCalculated(value: String): Boolean = "\${" in value

    @Composable
    override fun Page() {
        val state by manager.state.collectAsStateWithLifecycle()
        val entry = state.entries?.firstOrNull { it.item.path == opened }
        val isWide = LocalPageWidth.current >= WidePage && (state.isConnected || isReadingAgain)
        // Both lists keep their places when a homebrew opens or closes and when the user turns the device.
        val list = rememberLazyListState()
        val details = key(opened) { rememberLazyListState() }
        // After a homebrew was deleted, or while its job still runs, the start of the list tells about it.
        LaunchedEffect(opened) { if (opened == null && (isBusy || result != null)) list.scrollToItem(0) }
        if (entry != null && !isWide) {
            BackHandler { closeEntry() }
            DetailsFrame(entry.name, ::closeEntry) { Details(entry, details, Modifier.weight(1f).fillMaxWidth(), Edge) }
            return
        }
        PageFrame(info.name) {
            if (!isWide) {
                Entries(state, list, Modifier.weight(1f).fillMaxWidth(), listMargin(), hasPanel = true)
                return@PageFrame
            }
            Row(Modifier.weight(1f)) {
                Entries(state, list, Modifier.weight(0.42f), Edge, hasPanel = entry == null)
                Column(Modifier.weight(0.58f)) {
                    if (entry != null) Details(entry, details, Modifier.weight(1f).fillMaxWidth(), Gap / 2) else EmptyState(AppIcons.Gamepad2, t("Choose a homebrew"), t("Its settings and files appear here."))
                }
            }
        }
    }

    /** A page inside of the page. Its arrow leads back to the list. */
    @Composable
    private fun DetailsFrame(title: String, onBack: () -> Unit, content: @Composable ColumnScope.() -> Unit) {
        Column(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Top)).imePadding()) {
            Row(Modifier.fillMaxWidth().heightIn(min = 56.dp).padding(horizontal = 4.dp), Arrangement.spacedBy(4.dp), Alignment.CenterVertically) {
                IconAction(AppIcons.ArrowLeft, t("Back"), tint = palette.fg, onClick = onBack)
                Text(title, Modifier.weight(1f).semantics { heading() }, style = MaterialTheme.typography.titleLarge.atMost(24.dp), color = palette.fg, maxLines = 2, overflow = TextOverflow.Ellipsis)
            }
            content()
        }
    }

    @Composable
    private fun Entries(state: HomebrewState, list: LazyListState, modifier: Modifier, margin: Dp, hasPanel: Boolean) {
        JobPanelEffect(this) { if (hasPanel && list.firstVisibleItemIndex > 0) list.animateScrollToItem(0) }
        val entries = state.entries
        LazyColumn(modifier, list, PaddingValues(horizontal = margin, vertical = 4.dp), verticalArrangement = Arrangement.spacedBy(Gap)) {
            item("start") {
                Column(verticalArrangement = Arrangement.spacedBy(Gap)) {
                    Hint(info.summary)
                    if (entries == null) AppCard { Connection(state) } else ExpandCard(ConsoleInfo.of(ConsoleId.PS5).name, summary = state.text) { Connection(state) }
                    if (hasPanel) JobPanel(this@HomebrewTool)
                }
            }
            if (entries != null) {
                item("title") { GroupTitle(t("Installed")) { LinkButton(t("Add or update"), AppIcons.FolderPlus, enabled = !isBusy, onClick = ::install) } }
                if (entries.isEmpty()) item("empty") { EmptyState(AppIcons.Gamepad2, t("No homebrew in /data/homebrew or on USB drives."), t("\"Add or update\" copies a homebrew folder from this device to /data/homebrew.")) }
                items(entries, { it.item.path }) { EntryRow(it) }
            }
            item("pages") {
                ListCard {
                    CardRow(t("Start page"), t("Starts homebrew and games from the browser"), AppIcons.CirclePlay, trailing = AppIcons.ExternalLink) { browse(WebSrv.START_PAGE) }
                    RowDivider()
                    CardRow(t("File browser"), t("Shows the files of the PS5 in the browser, read-only"), AppIcons.FolderTree, trailing = AppIcons.ExternalLink) { browse(WebSrv.FILE_BROWSER) }
                }
            }
            if (backups.items.isNotEmpty()) item("backups") { BackupCard(backups, !isBusy) { restore() } }
            item("end") { BottomSpace() }
        }
    }

    @Composable
    private fun ColumnScope.Connection(state: HomebrewState) {
        val isOther = state.isConnected && console.host != connected?.host
        ConsoleField(console, !isBusy)
        if (isOther) Hint(state.text)
        Hint(t("Send the ftpsrv payload or turn on the FTP server of etaHEN. Its port is found automatically. The start page and the file browser need the websrv payload."))
        if (state.isConnected && !isOther) SecondaryButton(t("Read again"), AppIcons.RefreshCw, enabled = !isBusy) { connect() }
        else PrimaryButton(t("Connect"), AppIcons.PlugZap, Modifier.fillMaxWidth(), !isBusy) { connect() }
    }

    @Composable
    private fun EntryRow(entry: HomebrewEntry) {
        val isSelected = entry.item.path == opened
        AppCard(padding = PaddingValues(horizontal = 12.dp, vertical = 10.dp), onClick = { open(entry) }) {
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                GameIcon(entry.icon, AppIcons.Gamepad2, 48.dp)
                Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                    Text(entry.name, style = MaterialTheme.typography.titleMedium, color = if (isSelected) palette.accentText else palette.fg, maxLines = 2, overflow = TextOverflow.Ellipsis)
                    Hint(entry.item.path, maxLines = 2)
                    if (entry.item.path in drafts) Text(t("not saved"), style = MaterialTheme.typography.bodySmall, color = palette.warn)
                }
                Icon(AppIcons.ChevronRight, null, Modifier.size(18.dp), palette.fgMuted)
            }
        }
    }

    /** Everything about one homebrew, with its save bar. */
    @Composable
    private fun ColumnScope.Details(entry: HomebrewEntry, list: LazyListState, modifier: Modifier, start: Dp) = key(entry.item.path) {
        val scope = rememberCoroutineScope()
        val covered = WindowInsets.navigationBars.getBottom(LocalDensity.current)
        JobPanelEffect(this@HomebrewTool) { if (jobFile == null) list.animateScrollToItem(0) }
        val content = contentOf(tab)
        val isInRow = content != null && jobFile != null && listing?.files.orEmpty().any { it.path == jobFile }
        val filePicker = rememberLauncherForActivityResult(ChooseFiles) { uris ->
            contentOf(tab)?.let { target -> readFiles(uris, AppHost::toast) { upload(entry, target, it) } }
        }
        val picturePicker = rememberLauncherForActivityResult(ChooseFile) { uri ->
            val rom = listing?.files?.firstOrNull { it.path == openFile }
            if (rom != null) readFiles(listOfNotNull(uri), AppHost::toast) { replacePicture(entry, rom, it.single()) }
        }
        LazyColumn(modifier, list, PaddingValues(start = start, end = Edge, top = 4.dp, bottom = 4.dp), verticalArrangement = Arrangement.spacedBy(Gap)) {
            item("header") {
                Column(verticalArrangement = Arrangement.spacedBy(Gap)) {
                    if (!isInRow) JobPanel(this@HomebrewTool)
                    Header(entry)
                }
            }
            val tabs = Tab.entries.filter { tab -> contentOf(tab)?.let { content -> entry.folderOf(content)?.let { !isCalculated(it) } ?: false } ?: true }
            if (tabs.size > 1) item("tabs") {
                ChipChoice(tab, tabs, { openTab(entry, it) }) {
                    when (it) {
                        Tab.Settings -> t("Settings")
                        Tab.Roms -> t("ROMs")
                        Tab.Media -> t("Media files")
                    }
                }
            }
            if (content == null) item("settings") { Values(entry) }
            else files(
                entry,
                content,
                list,
                onAdd = { filePicker.open(arrayOf("*/*")) },
                onPicture = { picturePicker.open(arrayOf("image/*")) },
                onOpen = { file ->
                    toggle(file)
                    if (openFile != null) scope.launch { list.show(file, covered) }
                },
            )
            item("end") { BottomSpace() }
        }
        val changes = drafts[entry.item.path].orEmpty()
        if (changes.isNotEmpty()) {
            BottomBar(t(changes.size, "{0} change", "{0} changes", changes.size)) {
                IconAction(AppIcons.Undo2, t("Undo all"), enabled = !isBusy) { drafts = drafts - entry.item.path }
                PrimaryButton(t("Save homebrew.js"), AppIcons.Save, enabled = !isBusy) { save(entry) }
            }
        }
    }

    @Composable
    private fun Header(entry: HomebrewEntry) {
        val picker = rememberLauncherForActivityResult(ChooseFile) { uri -> readFiles(listOfNotNull(uri), AppHost::toast) { replaceIcon(entry, it.single()) } }
        val command = commandOf(entry)
        AppCard {
            Row(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically) {
                GameIcon(entry.icon, AppIcons.Gamepad2, 84.dp)
                Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
                    Text(entry.name, style = MaterialTheme.typography.titleMedium, color = palette.fg)
                    Hint(entry.item.path)
                }
            }
            if (command != null) PrimaryButton(t("Start on the console"), AppIcons.Play, enabled = !isBusy) { start(entry, command) }
            else {
                PrimaryButton(t("Open websrv"), AppIcons.ExternalLink, enabled = !isBusy) { browse(WebSrv.START_PAGE) }
                Hint(t("The script of this homebrew starts it on the start page of websrv."))
            }
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                SecondaryButton(t("Replace icon"), AppIcons.Image, enabled = !isBusy) { picker.open(arrayOf("image/*")) }
                SecondaryButton(t("Delete"), AppIcons.Trash, enabled = !isBusy, isDangerous = true) { delete(entry) }
            }
        }
    }

    @Composable
    private fun Values(entry: HomebrewEntry) = AppCard {
        if (!entry.item.hasScript) {
            Hint(t("This homebrew has no homebrew.js, so there is nothing to set. websrv starts its eboot.elf directly."))
            return@AppCard
        }
        if (entry.values.isEmpty()) {
            if (isBusy) JobBar(null) else Hint(t("This homebrew.js has no values that you can change here."))
            return@AppCard
        }
        val drafts = drafts[entry.item.path].orEmpty()
        entry.values.forEach { (field, value) ->
            val text = drafts[field] ?: value
            TextInput(
                text,
                { edit(entry, field, it) },
                field.label,
                help = field.help,
                error = if (field in drafts) problemOf(field, text) else null,
                enabled = !isBusy,
                isCode = field.isCode,
                lines = if (field == ScriptField.Arguments || field == ScriptField.Environment) 8 else 1,
                keyboard = KeyboardOptions(autoCorrectEnabled = !field.isCode),
            )
        }
        val missing = ScriptField.entries.filter { it !in entry.values }
        if (missing.isNotEmpty()) Hint(Texts.titled(t("Not in this script"), Texts.listOf(missing.map { it.label })))
    }

    private fun LazyListScope.files(entry: HomebrewEntry, content: HomebrewContent, list: LazyListState, onAdd: () -> Unit, onPicture: () -> Unit, onOpen: (FtpEntry) -> Unit) {
        val current = listing
        val files = current?.files
        item("add") {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Hint(entry.folderOf(content).orEmpty())
                SecondaryButton(t("Add files"), AppIcons.Plus, enabled = !isBusy && files != null, onClick = onAdd)
            }
        }
        if (files != null && files.size > MANY_FILES) item("filter") { FilterInput(list) }
        when {
            current?.error != null -> item("error") {
                AppCard {
                    ErrorText(current.error)
                    SecondaryButton(t("Try again"), AppIcons.RefreshCw) { loadFiles(entry, content) }
                }
            }
            files == null -> item("reading") { JobBar(null) }
            files.isEmpty() -> item("empty") { EmptyState(AppIcons.FolderOpen, t("The folder is empty."), t("Add files from this device.")) }
            else -> {
                val shown = if (files.size > MANY_FILES) files.filter { it.path == jobFile || it.path.contains(filter.trim(), ignoreCase = true) } else files
                if (shown.isEmpty()) item("none") { Hint(t("Nothing matches the filter."), Modifier.padding(vertical = 12.dp)) }
                items(shown, { it.path }) { file ->
                    val isWorking = jobFile == file.path
                    HomebrewFileRow(entry, file, current.folder, if (content == HomebrewContent.Roms) pictures else null, isWorking || openFile == file.path, { onOpen(file) }) { hasPicture ->
                        if (isWorking) FileProgress() else FileButtons(content, file, hasPicture, onPicture)
                    }
                }
            }
        }
    }

    /** With the open keyboard the field stands at the top, so there is room for the files that it finds. */
    @Composable
    private fun FilterInput(list: LazyListState) {
        val scope = rememberCoroutineScope()
        val moveUp = Modifier.onFocusChanged { state ->
            val place = list.layoutInfo.visibleItemsInfo.firstOrNull { it.key == "filter" }?.index
            if (state.isFocused && place != null) scope.launch { list.animateScrollToItem(place) }
        }
        SearchInput(filter, { filter = it }, t("Filter"), moveUp)
    }

    private fun toggle(file: FtpEntry) {
        openFile = if (openFile == file.path) null else file.path
        fileProblem = null
    }

    @Composable
    private fun FileProgress() {
        val job = job ?: return
        Hint(if (job.isStopping) t("Stopping") else job.progress.status, maxLines = 3)
        JobBar(job.progress.fraction)
        if (job.isStopping) return
        if (job.amount.isNotEmpty()) Hint(job.amount)
        SecondaryButton(t("Cancel"), onClick = ::cancel)
    }

    @Composable
    private fun FileButtons(content: HomebrewContent, file: FtpEntry, hasPicture: Boolean, onPicture: () -> Unit) {
        ErrorText(fileProblem)
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            if (content == HomebrewContent.Roms) SecondaryButton(if (hasPicture) t("Replace picture") else t("Add picture"), AppIcons.Image, enabled = !isBusy, onClick = onPicture)
            SecondaryButton(t("Delete"), AppIcons.Trash, enabled = !isBusy, isDangerous = true) { deleteFile(content, file) }
        }
    }

    private companion object {
        const val TOOL_ID = "ps5.websrv"
        const val MAX_PICTURE = 64 shl 20
        const val MANY_FILES = 15

        /** A list that only consists of texts, for example "'-fullscreen', '-joy'". Only the script understands texts with a backslash or a variable. */
        val argument = Regex("""'([^'\\]*)'|"([^"\\]*)"""")
        val plainArguments = Regex("""\s*(?:(?:'[^'\\]*'|"[^"\\]*")\s*(?:,\s*(?:'[^'\\]*'|"[^"\\]*")\s*)*,?\s*)?""")
    }
}
