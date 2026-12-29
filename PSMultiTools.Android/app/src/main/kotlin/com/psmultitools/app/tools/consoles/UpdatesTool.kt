package com.psmultitools.app.tools.consoles

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDirection
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.core.net.toUri
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.psmultitools.app.AppHost
import com.psmultitools.app.AppLog
import com.psmultitools.app.jobs.Job
import com.psmultitools.app.jobs.JobKind
import com.psmultitools.app.jobs.JobLog
import com.psmultitools.app.jobs.JobState
import com.psmultitools.app.jobs.ResultAction
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.storage.FileActions
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.BottomSpace
import com.psmultitools.app.ui.Edge
import com.psmultitools.app.ui.ErrorText
import com.psmultitools.app.ui.ExpandCard
import com.psmultitools.app.ui.FieldLabel
import com.psmultitools.app.ui.GameIcon
import com.psmultitools.app.ui.Gap
import com.psmultitools.app.ui.GroupTitle
import com.psmultitools.app.ui.Heading
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.IconAction
import com.psmultitools.app.ui.JobBar
import com.psmultitools.app.ui.JobPanelEffect
import com.psmultitools.app.ui.KeepPlace
import com.psmultitools.app.ui.LinkButton
import com.psmultitools.app.ui.LocalPageWidth
import com.psmultitools.app.ui.PageFrame
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.RowDivider
import com.psmultitools.app.ui.SecondaryButton
import com.psmultitools.app.ui.Section
import com.psmultitools.app.ui.SwitchRow
import com.psmultitools.app.ui.Text
import com.psmultitools.app.ui.TextInput
import com.psmultitools.app.ui.WidePage
import com.psmultitools.app.ui.jobPanel
import com.psmultitools.app.ui.showJobPanel
import com.psmultitools.core.Outcome
import com.psmultitools.core.downloads.FileDownload
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.describe
import com.psmultitools.core.net.UntrustedHost
import com.psmultitools.core.net.Web
import com.psmultitools.core.packages.PackageMerger
import com.psmultitools.core.ps5.GameUpdates
import com.psmultitools.core.ps5.UpdateItem
import com.psmultitools.core.ps5.UpdatePackage
import com.psmultitools.core.ps5.UpdateSite
import com.psmultitools.core.ps5.UpdateState
import com.psmultitools.core.ps5.UpdateTitle
import com.psmultitools.core.ps5.UpdatesState
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.util.concurrent.CancellationException

/** Finds official game updates on prosperopatches.com, loads their packages and joins their parts. */
class UpdatesTool(info: ToolInfo) : Tool(info) {
    private val updates = GameUpdates()
    private val downloads = DownloadQueue(info, updates) {
        keepList()
        launch { scan() }
    }

    private var searchText by mutableStateOf("")
    private var searchError by mutableStateOf<String?>(null)
    private var searching by mutableStateOf<Operation?>(null)
    private var cover by mutableStateOf<ByteArray?>(null)

    /** Names of the found games by their title ID. */
    private val names = mutableStateMapOf<String, String>()

    private var visit = SiteVisit(UpdateSite.ADDRESS, ::take)
    private var isSiteOpen by mutableStateOf(false)

    /** The update that the page scrolls to, an empty text for the start of the list. */
    private var target by mutableStateOf<String?>(null)

    /** What the last tap on the site has done, null before the first one. */
    private var message by mutableStateOf<String?>(null)
    private var loadsAtOnce by mutableStateOf(false)

    private var pasted by mutableStateOf("")
    private var pasteError by mutableStateOf<String?>(null)

    /** The update of the last merge. Progress and result stand below it. */
    private var merged by mutableStateOf<String?>(null)
    private val measured = HashSet<Long>()
    private var isScanning = false

    init {
        // Android can end the app at any time. The packages of the list are still there after the next start.
        AppHost.settings.value(ADDRESSES)?.lines()?.forEach { updates.addAddress(it) }
        AppHost.settings.value(NAMES)?.lines()?.forEach { names[it.substringBefore(' ')] = it.substringAfter(' ') }
    }

    override fun onShown() = launch {
        scan()
        measure(updates.state.value.items)
    }

    /** Looks for the updates of a game or package on this device. */
    override fun open(files: List<StorageEntry>) = launch { files.firstOrNull()?.let { findFor(it) } }

    private fun choosePackage() = launch { AppHost.pickers.file()?.let { findFor(it) } }

    /** Looks for the updates of a title. */
    fun search(titleId: String) {
        searchText = titleId
        search()
    }

    private fun search() = launch { find() }

    private suspend fun findFor(source: StorageEntry) {
        searchText = try {
            withContext(Dispatchers.IO) { updates.titleIdOf(source) }
        } catch (error: Exception) {
            // The picker hands over one part of an update without the others. Then the name of the file tells the game.
            UpdatePackage.parse(source.name)?.titleId ?: run {
                searchError = describe(error)
                return
            }
        }
        find()
    }

    private suspend fun find() {
        val before = searching
        val operation = Operation()
        searching = operation
        searchError = null
        cover = null
        try {
            val title = withContext(Dispatchers.IO) {
                before?.cancel()
                updates.search(searchText, operation)
            }
            names[title.titleId] = title.name
            visit = SiteVisit(updates.state.value.page ?: UpdateSite.ADDRESS, ::take)
            val picture = withContext(Dispatchers.IO) { coverOf(title) }
            if (searching === operation) cover = picture
        } catch (_: CancellationException) {
            // The user has started another search.
        } catch (error: Exception) {
            if (searching === operation) searchError = describe(error)
        } finally {
            if (searching === operation) searching = null
        }
    }

    /** The page is complete without a cover, so an error only goes to the log. */
    private fun coverOf(title: UpdateTitle): ByteArray? = try {
        title.coverUrl?.let { Web.bytes(it) }
    } catch (error: Exception) {
        AppLog.info(info.id, "No cover for ${title.titleId}", error)
        null
    }

    /** Takes over the address of a package from the site. False when it leads to something else. */
    private fun take(address: String): Boolean {
        replaceVersion(address)
        val item = updates.addAddress(address) ?: return false
        message = messageFor(item)
        onAdded(listOf(item))
        return true
    }

    private fun messageFor(item: UpdateItem): String =
        if (item.file == null) updates.state.value.message else t("{0} is already on this device. Delete it first if you want another version.", item.fileName)

    /** The packages of all versions of a game have the same names. The last chosen one counts, as long as the other one is not on its way. */
    private fun replaceVersion(address: String) {
        val name = UpdateSite.packageName(address) ?: return
        val known = updates.state.value.items.firstOrNull { it.fileName.equals(name, ignoreCase = true) } ?: return
        if (known.canLoad && known.address != address && !downloads.isActive(known)) updates.delete(listOf(known.id))
    }

    private fun addPasted() {
        val added = try {
            pasted.split(' ', '\t', '\n', '\r').forEach { replaceVersion(it.trimEnd('.', ',', ';', ':', ')', ']')) }
            updates.addText(pasted)
        } catch (error: UserException) {
            pasteError = error.message
            return
        }
        pasted = ""
        pasteError = null
        // The list is sorted, so the new packages can be far away from this field.
        target = UpdateSet.nameOf(added.first())
        AppHost.toast(if (added.size == 1) messageFor(added.first()) else t(added.size, "{0} package is in the Downloads list now.", "{0} packages are in the Downloads list now.", added.size))
        onAdded(added)
    }

    private fun onAdded(items: List<UpdateItem>) {
        keepList()
        if (loadsAtOnce) download(items) else measure(items)
    }

    private fun keepList() {
        val items = updates.state.value.items
        keep(ADDRESSES, items.filter { it.canLoad || it.state == UpdateState.Loading }.mapNotNull { it.address })
        keep(NAMES, items.map { it.titleId }.distinct().mapNotNull { id -> names[id]?.let { "$id $it" } })
    }

    private fun keep(setting: String, lines: List<String>) {
        val text = lines.joinToString("\n").ifEmpty { null }
        if (text != AppHost.settings.value(setting)) AppHost.settings.setValue(setting, text)
    }

    /** Asks the servers for the sizes, so the user sees them before the download. */
    private fun measure(items: List<UpdateItem>) = launch {
        for (item in items) {
            if (!item.canLoad || item.size > 0 || !measured.add(item.id)) continue
            val size = withContext(Dispatchers.IO) {
                try {
                    FileDownload().probe(item.address!!).size
                } catch (error: Exception) {
                    AppLog.info(info.id, "The size of ${item.fileName} is unknown", error)
                    null
                }
            }
            if (size != null) updates.setSize(item.id, size)
        }
    }

    /** Lists the packages of the output folder. Files that are still loading would appear twice. */
    private suspend fun scan() {
        if (isScanning || downloads.isRunning) return
        isScanning = true
        try {
            withContext(Dispatchers.IO) { AppHost.output.find()?.let { updates.scan(it, Operation()) } }
        } catch (error: Exception) {
            AppLog.warn(info.id, "The app could not search the output folder", error)
        } finally {
            isScanning = false
        }
    }

    private fun download(items: List<UpdateItem>) = launch { downloads.add(items) }

    private fun merge(update: UpdateSet) = launch {
        val part = update.parts.lastOrNull { it.file != null } ?: return@launch
        val question = updates.mergeQuestion(part.id)
        if (question != null && !AppHost.dialogs.confirm(t("Merge again"), question, t("Merge again"))) return@launch
        merged = update.name
        perform(t("Merge parts")) { operation ->
            val target = AppHost.output.open()
            val outcome = if (update.single == null) updates.merge(part.id, target, operation) else update.mergeSingle(target, operation)
            ToolResult(outcome.message, files = outcome.files, actions = if (AppHost.tools.find(SENDER) == null) emptyList() else listOf(ResultAction(t("Send to console"), { AppIcons.Send }) { send(outcome.files) }))
        }
        scan()
    }

    private fun send(files: List<StorageEntry>) = AppHost.openTool(SENDER, files)

    private fun delete(items: List<UpdateItem>) = launch {
        val ids = items.map { it.id }
        val question = updates.deleteQuestion(ids)
        if (question != null && !AppHost.dialogs.confirm(t("Delete packages"), question, t("Delete"), isDangerous = true)) return@launch
        val problems = withContext(Dispatchers.IO) { updates.delete(ids) }
        // Without its update, the message of the last merge is of no use.
        if (updates.state.value.items.none { UpdateSet.nameOf(it) == merged }) forgetResult()
        if (problems.isNotEmpty()) refuse(problems.joinToString("\n"))
        keepList()
        scan()
    }

    @Composable
    override fun Page() {
        val state by updates.state.collectAsStateWithLifecycle()
        val isWide = LocalPageWidth.current >= WidePage
        val list = rememberLazyListState()
        KeepPlace(this, list, isWide)
        if (isSiteOpen) {
            UpdateSiteView(visit, state.title?.name ?: SiteVisit.HOST, message ?: UpdatesState().message, { isSiteOpen = false }) {
                SecondaryButton(state.downloadsLabel, AppIcons.List) {
                    target = ""
                    isSiteOpen = false
                }
            }
            return
        }
        val sets = remember(state.items) { UpdateSet.of(state.items) }
        // The panel of a job stands below the update of the last merge, otherwise below the title.
        val place = sets.indexOfFirst { it.name == merged }
        val title = if (isWide) 0 else 1
        JobPanelEffect(this) { list.showJobPanel(title + 2 + place) }
        LaunchedEffect(target) {
            val wanted = target ?: return@LaunchedEffect
            val index = sets.indexOfFirst { it.name.equals(wanted, ignoreCase = true) }
            list.scrollToItem(if (index < 0) title else title + 1 + index + if (place < index) 1 else 0)
            target = null
        }
        PageFrame(info.name, actions = { IconAction(AppIcons.ExternalLink, t("Open in browser")) { FileActions.browse(updates.browserPage(searchText)) } }) {
            if (isWide) {
                Row(Modifier.weight(1f)) {
                    Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = Edge, end = Gap / 2, top = 4.dp), Arrangement.spacedBy(Gap)) {
                        Cards(state)
                        Addresses()
                        BottomSpace()
                    }
                    LazyColumn(Modifier.weight(1f), list, PaddingValues(start = Gap / 2, end = Edge, top = 4.dp)) {
                        packages(state, sets, place)
                        item("end") { BottomSpace() }
                    }
                }
            } else {
                LazyColumn(Modifier.weight(1f), list, PaddingValues(horizontal = Edge, vertical = 4.dp)) {
                    item("cards") { Column(Modifier.padding(bottom = Gap), Arrangement.spacedBy(Gap)) { Cards(state) } }
                    packages(state, sets, place)
                    item("addresses") { Addresses() }
                    item("end") { BottomSpace() }
                }
            }
        }
    }

    /** What stands above the list on narrow pages and beside it on wide ones. */
    @Composable
    private fun Cards(state: UpdatesState) {
        Hint(info.summary)
        Search()
        Found(state)
    }

    @Composable
    private fun Search() {
        val keyboard = LocalSoftwareKeyboardController.current
        val start = {
            keyboard?.hide()
            search()
        }
        Section(t("Search for a game by its title ID")) {
            SearchField(searchText, { searchText = it; searchError = null }, searchError, start)
            if (searching != null) JobBar(null)
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                PrimaryButton(t("Search"), AppIcons.Search, onClick = start)
                SecondaryButton(t("Choose a package of the game"), AppIcons.Package, onClick = ::choosePackage)
            }
        }
    }

    /** The found game, and the way to the site. Without a game the site opens with its start page, which finds games by their names. */
    @Composable
    private fun Found(state: UpdatesState) = AppCard {
        val title = state.title
        if (title != null) {
            Row(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically) {
                GameIcon(cover, AppIcons.Gamepad2, 84.dp)
                Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
                    Text(title.name, style = MaterialTheme.typography.titleMedium, color = palette.fg)
                    Hint(title.details)
                }
            }
        }
        Hint(t("The updates come from prosperopatches.com. Choose an update on the page and click its download buttons: every numbered part and SC. The packages are collected in the Downloads list."))
        val open = {
            message = null
            isSiteOpen = true
        }
        if (title != null) PrimaryButton(t("Choose updates"), AppIcons.Globe, onClick = open) else SecondaryButton(t("Open website"), AppIcons.Globe, onClick = open)
        SwitchRow(loadsAtOnce, { loadsAtOnce = it }, t("Download immediately"), help = t("Otherwise the packages wait in the Downloads list"))
    }

    @Composable
    private fun Addresses() = ExpandCard(t("Add addresses"), summary = t("For download links that you have copied in your browser"), isOpenAtFirst = pasted.isNotEmpty()) {
        val focus = LocalFocusManager.current
        TextInput(
            pasted,
            {
                pasted = it
                pasteError = null
            },
            t("Addresses of .pkg files"),
            error = pasteError,
            isCode = true,
            lines = 6,
            keyboard = KeyboardOptions(autoCorrectEnabled = false),
        )
        SecondaryButton(t("Add"), AppIcons.Plus) {
            // A list keeps the field with the focus visible, and the new packages are somewhere else.
            focus.clearFocus()
            addPasted()
        }
    }

    /** @param place Number of the update that has the panel of the last job below it, -1 for the title. */
    private fun LazyListScope.packages(state: UpdatesState, sets: List<UpdateSet>, place: Int) {
        item("title") {
            val new = state.items.filter { it.canLoad && !downloads.isActive(it) }
            GroupTitle(state.downloadsLabel, Modifier.padding(bottom = Gap)) {
                if (downloads.isBusy) LinkButton(t("Cancel"), AppIcons.X, onClick = downloads::cancelAll)
                else if (new.size > 1) LinkButton(t("Download all"), AppIcons.Download) { download(new) }
            }
        }
        if (place < 0) jobPanel(this@UpdatesTool)
        if (sets.isEmpty()) item("empty") {
            AppCard(Modifier.padding(bottom = Gap)) { Hint(t("No packages yet. Click the download buttons on the site, or copy their addresses from your browser. Update packages in your download folder are listed here as well.")) }
        }
        sets.forEachIndexed { index, update ->
            item(update.name) { Update(update) }
            if (index == place) jobPanel(this@UpdatesTool)
        }
    }

    /** One update with its parts. */
    @Composable
    private fun Update(update: UpdateSet) = AppCard(Modifier.padding(bottom = Gap), PaddingValues(0.dp), 0.dp) {
        Column(Modifier.padding(start = 16.dp, end = 16.dp, top = 14.dp, bottom = 8.dp), Arrangement.spacedBy(3.dp)) {
            Heading(names[update.titleId] ?: update.titleId.ifEmpty { update.name })
            val version = update.version?.let { t("Version {0}", it) }
            val state = if (update.parts.isEmpty()) null else if (update.isMerged) t("Merged") else t("Not merged")
            val details = listOfNotNull(update.titleId.takeIf { it in names }, version, state)
            if (details.isNotEmpty()) Hint(Texts.listOf(details))
            if (update.titleId.isNotEmpty() && update.items.all { update.shortNameOf(it) != it.fileName }) Hint(update.name)
        }
        update.items.forEach {
            RowDivider()
            PackageRow(it, update.shortNameOf(it), downloads, { download(listOf(it)) }) { delete(listOf(it)) }
        }
        val new = update.items.filter { it.canLoad && !downloads.isActive(it) }
        val isActive = update.items.any { downloads.isActive(it) }
        val file = update.items.firstNotNullOfOrNull { it.file }
        // While all packages are on their way, only their own buttons are of use.
        if (isActive && new.isEmpty() && file == null) return@AppCard
        RowDivider()
        FlowRow(Modifier.padding(horizontal = 16.dp, vertical = 12.dp), Arrangement.spacedBy(8.dp), Arrangement.spacedBy(8.dp)) {
            if (new.isNotEmpty()) PrimaryButton(t("Download"), AppIcons.Download) { download(new) }
            if (update.isComplete) {
                if (update.isMerged) SecondaryButton(t("Merge again"), AppIcons.Combine, enabled = !isBusy) { merge(update) }
                else PrimaryButton(t("Merge parts"), AppIcons.Combine, enabled = !isBusy) { merge(update) }
            }
            if (update.whole.isNotEmpty() && AppHost.tools.find(SENDER) != null) SecondaryButton(t("Send to console"), AppIcons.Send) { send(update.whole.mapNotNull { it.file }) }
            if (file != null) SecondaryButton(t("Show in folder"), AppIcons.FolderOpen) { FileActions.showFolder(file) }
            // After the merge the parts are of no use anymore, and the merged package has its own button in its row.
            if (isActive) return@FlowRow
            if (update.isMerged && update.parts.isNotEmpty()) SecondaryButton(t("Delete parts"), AppIcons.Trash, enabled = !isBusy, isDangerous = true) { delete(update.parts) }
            else if (update.items.size > 1) SecondaryButton(t("Delete"), AppIcons.Trash, enabled = !isBusy, isDangerous = true) { delete(update.items) }
        }
    }

    private companion object {

        const val SENDER = "ps5.pkg-sender"
        const val ADDRESSES = "ps5.patches.addresses"
        const val NAMES = "ps5.patches.names"
    }
}

/** The packages of one update: its parts in their order and the merged file. */
private class UpdateSet(val name: String, val items: List<UpdateItem>) {
    val titleId: String = items.first().titleId

    /** The only piece of a small update. It has no number in its name, so only the last part tells that it is not a whole package. */
    val single: UpdateItem? = items.firstOrNull { it.fileName.equals("$name.pkg", ignoreCase = true) }?.takeIf {
        val parts = items.mapNotNull { item -> item.update }.filter { update -> update.part.isNotEmpty() }
        parts.isNotEmpty() && parts.all { update -> update.isSource }
    }
    val parts: List<UpdateItem> = items.filter { it === single || !it.update?.part.isNullOrEmpty() }
    val isMerged: Boolean = items.any { it.isMerged }

    /** True when all listed parts are on this device. */
    val isComplete: Boolean = parts.isNotEmpty() && parts.all { it.state == UpdateState.Loaded }

    /** Packages that a console can install as they are. */
    val whole: List<UpdateItem> = items.filter { it.state == UpdateState.Loaded && it !in parts }

    /** For example "01.10" in "UP9000-PPSA01325_00-ASTROBOT00000000-A0110-V0100". */
    val version: String? = versionInName.find(name)?.let { "${it.groupValues[1]}.${it.groupValues[2]}" }

    /** Joins [single] and the last part. The merger knows the first piece of an update by its number. */
    fun mergeSingle(target: StorageFolder, operation: Operation): Outcome {
        val files = parts.mapNotNull { it.file }.map { file -> if (file.name.equals("$name.pkg", ignoreCase = true)) object : StorageFile by file { override val name = "${this@UpdateSet.name}_0.pkg" } else file }
        val set = PackageMerger.find(files).sets.single()
        val file = PackageMerger.merge(set, target, operation)
        return Outcome(t(set.parts.size, "{0} part was merged into {1}.", "{0} parts were merged into {1}.", set.parts.size, set.outputName), files = listOf(file))
    }

    /** The name of the update stands above all files, so only their ends are different. */
    fun shortNameOf(item: UpdateItem): String = if (item.fileName.length > name.length + 4 && item.fileName.startsWith(name, ignoreCase = true)) "\u2026" + item.fileName.substring(name.length) else item.fileName

    companion object {
        private val versionInName = Regex("-A(\\d{2})(\\d{2})-V\\d{4}$", RegexOption.IGNORE_CASE)

        fun nameOf(item: UpdateItem): String = item.update?.set ?: item.fileName

        fun of(items: List<UpdateItem>): List<UpdateSet> = items.groupBy { nameOf(it).lowercase() }.toSortedMap().values.map { group -> UpdateSet(nameOf(group.first()), group.sortedBy(::placeOf)) }

        private fun placeOf(item: UpdateItem): Int {
            val part = item.update?.part.orEmpty()
            return if (part.isEmpty()) -1 else part.toIntOrNull() ?: Int.MAX_VALUE
        }
    }
}

/**
 * Loads the packages that the user has chosen, at most three at once.
 * @param onChange Runs after every download.
 */
private class DownloadQueue(private val info: ToolInfo, private val updates: GameUpdates, private val onChange: () -> Unit) {
    private val waiting = mutableStateListOf<Long>()
    private val running = mutableStateMapOf<Long, Job>()

    /** Packages that wait for the check of their server. */
    private val checked = mutableStateListOf<Long>()

    /** Why the last download of a package has failed. */
    private val problems = mutableStateMapOf<Long, String>()

    /** Servers with an unknown certificate that the user has accepted, by the host in the address of the package. */
    private val accepted = HashMap<String, UntrustedHost>()

    val isRunning: Boolean get() = running.isNotEmpty()

    val isBusy: Boolean get() = isRunning || waiting.isNotEmpty() || checked.isNotEmpty()

    fun jobOf(item: UpdateItem): Job? = running[item.id]

    fun problemOf(item: UpdateItem): String? = problems[item.id]

    fun isActive(item: UpdateItem): Boolean = item.id in running || item.id in waiting || item.id in checked

    /** Starts downloads. The question about a certificate comes now and not when the package has its turn, because the user may be away then. */
    suspend fun add(items: List<UpdateItem>) {
        val (unsure, others) = items.filter { it.canLoad && !isActive(it) }.partition { it.mayHaveCertificateProblem && hostOf(it) !in accepted }
        checked += unsure.map { it.id }
        waiting += others.map { it.id }
        if (isBusy) AppHost.permissions.notifications()
        startNext()
        for (item in unsure) {
            val isAllowed = item.id in checked && isAllowed(item)
            // The user can cancel while the app asks the server.
            if (checked.remove(item.id) && isAllowed) waiting += item.id
            startNext()
        }
    }

    fun cancel(item: UpdateItem) {
        waiting -= item.id
        checked -= item.id
        running[item.id]?.let(AppHost.jobs::cancel)
    }

    fun cancelAll() {
        waiting.clear()
        checked.clear()
        running.values.toList().forEach(AppHost.jobs::cancel)
    }

    private suspend fun isAllowed(item: UpdateItem): Boolean {
        if (hostOf(item) in accepted) return true
        val host = withContext(Dispatchers.IO) {
            try {
                UntrustedHost.find(item.address!!)
            } catch (error: Exception) {
                // The download itself tells the user about other problems.
                AppLog.info(info.id, "The certificate of ${item.fileName} is unknown", error)
                null
            }
        } ?: return true
        if (!AppHost.dialogs.confirm(t("The certificate is not trusted"), updates.certificateQuestion(item, host.host), t("Download from {0}", host.host), isDangerous = true)) return false
        accepted[hostOf(item)] = host
        return true
    }

    private fun startNext() {
        while (running.size < MOST_AT_ONCE && waiting.isNotEmpty()) {
            val id = waiting.removeAt(0)
            val item = updates.state.value.items.firstOrNull { it.id == id && it.canLoad } ?: continue
            problems -= id
            val host = accepted[hostOf(item)]
            running[id] = AppHost.jobs.start(info.id, item.fileName, { AppIcons.CloudDownload }, JobKind.Work, JobLog(), { onEnd(id, it) }) { operation ->
                val folder = AppHost.output.open()
                val file = updates.load(id, folder) { address, name -> FileDownload(host).download(address, folder, name, operation) }
                ToolResult(Texts.titled(item.fileName, t("Downloaded")), files = listOf(file))
            }
        }
    }

    private fun onEnd(id: Long, job: Job) {
        running -= id
        if (job.state == JobState.Failed) problems[id] = job.result?.message.orEmpty()
        startNext()
        onChange()
        // One message at the end is enough when all went well.
        if (job.state == JobState.Failed || !isBusy) AppHost.onJobEnd(job)
    }

    private fun hostOf(item: UpdateItem): String = item.address.orEmpty().toUri().host.orEmpty().lowercase()

    private companion object {
        const val MOST_AT_ONCE = 3
    }
}

/** One file of an update with its state. */
@Composable
private fun PackageRow(item: UpdateItem, name: String, downloads: DownloadQueue, onDownload: () -> Unit, onDelete: () -> Unit) {
    val job = downloads.jobOf(item)
    val isActive = downloads.isActive(item)
    Row(Modifier.fillMaxWidth().heightIn(min = 56.dp).padding(start = 16.dp, end = 6.dp, top = 6.dp, bottom = 6.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        when {
            isActive -> Icon(AppIcons.CloudDownload, null, Modifier.size(20.dp), palette.accentText)
            item.state == UpdateState.Loaded -> Icon(AppIcons.CircleCheck, null, Modifier.size(20.dp), palette.ok)
            item.state == UpdateState.Failed -> Icon(AppIcons.CircleExclamationPoint, null, Modifier.size(20.dp), palette.bad)
            else -> Icon(AppIcons.Circle, null, Modifier.size(20.dp), palette.fgMuted)
        }
        Column(Modifier.weight(1f), Arrangement.spacedBy(3.dp)) {
            Text(name, style = MaterialTheme.typography.bodyLarge, color = palette.fg, maxLines = 3, overflow = TextOverflow.Ellipsis)
            when {
                job != null -> {
                    Hint(if (job.isStopping) t("Stopping") else job.progress.status, maxLines = 2)
                    JobBar(job.progress.fraction, Modifier.padding(top = 2.dp, bottom = 2.dp))
                    if (job.amount.isNotEmpty() && !job.isStopping) Hint(job.amount, maxLines = 2)
                }
                isActive -> Hint(t("Waiting"))
                else -> {
                    Hint(Texts.listOf(listOf(item.state.text, item.sizeText)))
                    ErrorText(downloads.problemOf(item))
                }
            }
        }
        if (isActive) IconAction(AppIcons.X, t("Cancel")) { downloads.cancel(item) }
        else {
            if (item.canLoad) IconAction(AppIcons.Download, t("Download"), tint = palette.accentText, onClick = onDownload)
            IconAction(AppIcons.Trash, t("Delete"), onClick = onDelete)
        }
    }
}

/** The input line for a title ID. The keyboard has a button that starts the search. */
@Composable
private fun SearchField(value: String, onValueChange: (String) -> Unit, error: String?, onSearch: () -> Unit) = OutlinedTextField(
    value,
    { onValueChange(Texts.withoutMarks(it)) },
    Modifier.fillMaxWidth(),
    textStyle = MaterialTheme.typography.bodyLarge.copy(
        fontFamily = FontFamily.Monospace,
        textDirection = TextDirection.Ltr,
        textAlign = if (LocalLayoutDirection.current == LayoutDirection.Rtl) TextAlign.Right else TextAlign.Left,
    ),
    label = { FieldLabel(t("Title ID")) },
    placeholder = { Text("PPSA01650") },
    supportingText = { if (error == null) Hint(t("A title ID has four letters and five digits, for example PPSA01650.")) else ErrorText(error) },
    isError = error != null,
    keyboardOptions = KeyboardOptions(KeyboardCapitalization.Characters, autoCorrectEnabled = false, imeAction = ImeAction.Search),
    keyboardActions = KeyboardActions { onSearch() },
    singleLine = true,
    shape = MaterialTheme.shapes.medium,
    colors = OutlinedTextFieldDefaults.colors(
        focusedContainerColor = palette.bgSunken,
        unfocusedContainerColor = palette.bgSunken,
        errorContainerColor = palette.bgSunken,
        focusedLabelColor = palette.accentText,
        unfocusedLabelColor = palette.fgDim,
        focusedPlaceholderColor = palette.fgMuted,
        unfocusedPlaceholderColor = palette.fgMuted,
    ),
)
