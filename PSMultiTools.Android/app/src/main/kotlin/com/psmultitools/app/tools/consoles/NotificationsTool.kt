package com.psmultitools.app.tools.consoles

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.JobKind
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ConsoleInfo
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.BottomSheet
import com.psmultitools.app.ui.BottomSpace
import com.psmultitools.app.ui.ChoiceInput
import com.psmultitools.app.ui.CodeText
import com.psmultitools.app.ui.ConsoleField
import com.psmultitools.app.ui.ConsolePort
import com.psmultitools.app.ui.ConsoleState
import com.psmultitools.app.ui.Edge
import com.psmultitools.app.ui.EmptyState
import com.psmultitools.app.ui.ExpandCard
import com.psmultitools.app.ui.Gap
import com.psmultitools.app.ui.GroupTitle
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.IconAction
import com.psmultitools.app.ui.JobPanelEffect
import com.psmultitools.app.ui.KeepPlace
import com.psmultitools.app.ui.LinkButton
import com.psmultitools.app.ui.LocalPageWidth
import com.psmultitools.app.ui.PageFrame
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.RowDivider
import com.psmultitools.app.ui.SearchInput
import com.psmultitools.app.ui.SecondaryButton
import com.psmultitools.app.ui.Section
import com.psmultitools.app.ui.Text
import com.psmultitools.app.ui.TextInput
import com.psmultitools.app.ui.WidePage
import com.psmultitools.app.ui.flush
import com.psmultitools.app.ui.jobPanel
import com.psmultitools.app.ui.showJobPanel
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.describe
import com.psmultitools.core.ps5.NotificationBookmark
import com.psmultitools.core.ps5.NotificationDatabase
import com.psmultitools.core.ps5.NotificationEditor
import com.psmultitools.core.ps5.NotificationEntry
import com.psmultitools.core.ps5.NotificationState
import com.psmultitools.core.ps5.PendingChange
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import java.io.IOException

/** Adds shortcuts to the notification list of a PS5 and removes notifications. */
class NotificationsTool(info: ToolInfo) : Tool(info) {
    private val console = ConsoleState(ConsoleId.PS5, ConsolePort.Ftp)
    private val backups = BackupList(NotificationDatabase.TOOL_ID)

    /** Exists from the first visit of a console on. By then the app knows the address of the start page for the browser. */
    private var editor by mutableStateOf<NotificationEditor?>(null)

    /** The notifications that go away with the next upload. */
    private var removals by mutableStateOf(emptyMap<Long, PendingChange>())
    private var linkName by mutableStateOf("")
    private var linkAddress by mutableStateOf("")
    private var linkError by mutableStateOf<String?>(null)
    private var pageName by mutableStateOf("")
    private var pageAddress by mutableStateOf("")
    private var pageError by mutableStateOf<String?>(null)
    private var isListOpen by mutableStateOf(false)
    private var filter by mutableStateOf("")

    override fun onShown() = launch { backups.refresh() }

    private fun read() = launch {
        val address = addressOf(console, isHidden = editor?.state?.value?.isLoaded == true)?.ftp ?: return@launch
        val current = editor ?: NotificationEditor(AppHost.backups, AppHost.downloadServer?.let { NotificationBookmark("PS Multi Tools Host", "$it/ps5ex/") })
        perform(t("Load the notifications"), JobKind.Console) {
            current.load(address, it)
            null
        } ?: return@launch
        editor = current
    }

    private fun save() = launch {
        val current = editor ?: return@launch
        val address = addressOf(console, isHidden = true)?.ftp ?: return@launch
        if (!AppHost.dialogs.confirm(t("Write the notifications"), current.saveQuestion(address.host), t("Write"))) return@launch
        perform(t(mark("name of a running job", "Write the notifications")), JobKind.Console) {
            val change = current.save(address, it)
            ToolResult(change.message, files = listOf(change.backup.folder))
        }
        backups.refresh()
    }

    private fun restore() = launch {
        val address = addressOf(console, isHidden = editor?.state?.value?.isLoaded == true)?.ftp ?: return@launch
        val backup = backups.choose() ?: return@launch
        val current = editor ?: NotificationEditor(AppHost.backups)
        if (!AppHost.dialogs.confirm(t("Restore the notifications"), current.restoreQuestion(backup, address.host), t("Restore"), isDangerous = true)) return@launch
        val isLoaded = editor != null
        perform(t(mark("name of a running job", "Restore the notifications")), JobKind.Console) {
            val message = current.restore(backup, address, it)
            if (isLoaded) {
                // The list on the page shows what is on the console now. The console has its old list already, so a failure here is only worth a line in the log.
                try {
                    current.load(address, it)
                } catch (error: UserException) {
                    it.log(describe(error))
                } catch (error: IOException) {
                    it.log(describe(error))
                }
            }
            ToolResult(message)
        }
        backups.refresh()
    }

    private fun addOwn(editor: NotificationEditor) {
        linkError = editor.addLink(linkName, linkAddress)
        if (linkError != null) return
        linkName = ""
        linkAddress = ""
    }

    private fun addPage(editor: NotificationEditor) {
        pageError = editor.addPage(pageName, pageAddress)
        if (pageError != null) return
        pageName = ""
        pageAddress = ""
    }

    private fun remove(editor: NotificationEditor, entry: NotificationEntry) {
        val before = editor.state.value.changes
        editor.remove(entry)
        editor.state.value.changes.lastOrNull { it !in before }?.let { removals = removals + (entry.id to it) }
    }

    @Composable
    override fun Page() = PageFrame(info.name) {
        val editor = editor
        val state = if (editor == null) NotificationState() else editor.state.collectAsStateWithLifecycle().value
        val isWide = LocalPageWidth.current >= WidePage && editor != null
        val list = rememberLazyListState()
        KeepPlace(this@NotificationsTool, list, isWide)
        JobPanelEffect(this@NotificationsTool) { list.showJobPanel(if (isWide) 0 else 1) }
        Row(Modifier.weight(1f).fillMaxWidth()) {
            if (isWide) {
                Column(Modifier.weight(1f).fillMaxHeight().verticalScroll(rememberScrollState()).padding(start = Edge, end = Gap / 2, top = 4.dp), Arrangement.spacedBy(Gap)) {
                    Cards(editor, state)
                    BottomSpace()
                }
            }
            val margin = if (isWide) PaddingValues(start = Gap / 2, end = Edge, top = 4.dp, bottom = 4.dp) else PaddingValues(horizontal = listMargin(), vertical = 4.dp)
            LazyColumn(Modifier.weight(1f), list, margin) {
                if (!isWide) item("cards") { Column(Modifier.padding(bottom = Gap), Arrangement.spacedBy(Gap)) { Cards(editor, state) } }
                jobPanel(this@NotificationsTool)
                if (editor != null) {
                    if (state.changes.isNotEmpty()) item("changes") { Changes(editor, state.changes) }
                    entries(editor, state)
                }
                item("end") { BottomSpace() }
            }
        }
        if (editor != null && state.changes.isNotEmpty()) {
            BottomBar(t(state.changes.size, "{0} change", "{0} changes", state.changes.size)) {
                PrimaryButton(t("Write to console"), AppIcons.Upload, enabled = !isBusy) { save() }
            }
        }
        if (isListOpen) KnownAddresses()
    }

    /** What stands above the list on narrow pages and beside it on wide ones. */
    @Composable
    private fun Cards(editor: NotificationEditor?, state: NotificationState) {
        Hint(info.summary)
        Connection(editor != null)
        if (editor != null) NewShortcuts(editor, state)
        BackupCard(backups, !isBusy) { restore() }
    }

    @Composable
    private fun Connection(wasRead: Boolean) {
        val content: @Composable ColumnScope.() -> Unit = {
            ConsoleField(console, !isBusy)
            if (wasRead) {
                SecondaryButton(t("Read again"), AppIcons.RefreshCw, enabled = !isBusy) { read() }
            } else {
                Hint(t("Start an FTP server on the console, for example etaHEN or the ftpsrv payload. Nothing changes before you write the new list."))
                PrimaryButton(t("Load notifications"), AppIcons.Bell, Modifier.fillMaxWidth(), !isBusy) { read() }
            }
        }
        if (wasRead) ExpandCard(ConsoleInfo.of(ConsoleId.PS5).name, summary = console.host, content = content) else AppCard(content = content)
    }

    @OptIn(ExperimentalLayoutApi::class)
    @Composable
    private fun NewShortcuts(editor: NotificationEditor, state: NotificationState) {
        Section(t("Add a shortcut"), help = t("Shortcuts are entries of the notification list that open a page of the PS5.")) {
            // With one user on the console there is nobody to choose.
            if (state.users.size > 2) ChoiceInput(state.user, state.users, { user -> user?.let(editor::choose) }, t("Who gets the new notifications"), Modifier.fillMaxWidth(), enabled = !isBusy) { it?.label.orEmpty() }
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                NotificationDatabase.readyLinks.forEach { link -> SecondaryButton(link.name.trimStart('\u2605'), AppIcons.Plus, enabled = !isBusy) { editor.add(link) } }
            }
        }
        // After turning the device, a card is new. It opens again when the user has already typed something.
        ExpandCard(t("Custom shortcut"), summary = t("Opens another page of the system or a web page."), isOpenAtFirst = linkName.isNotEmpty() || linkAddress.isNotEmpty()) {
            TextInput(linkName, { linkName = it; linkError = null }, t("Name"), enabled = !isBusy)
            TextInput(
                linkAddress,
                { linkAddress = it; linkError = null },
                t("Address"),
                placeholder = "pssettings:play?function=network",
                error = linkError,
                enabled = !isBusy,
                isCode = true,
                keyboard = KeyboardOptions(autoCorrectEnabled = false, keyboardType = KeyboardType.Uri),
            )
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                SecondaryButton(t("Known addresses"), AppIcons.List, enabled = !isBusy) { isListOpen = true }
                SecondaryButton(t("Add"), AppIcons.Plus, enabled = !isBusy) { addOwn(editor) }
            }
        }
        ExpandCard(t("Web browser"), summary = Texts.listOf(state.pages.map { it.name }), isOpenAtFirst = pageName.isNotEmpty() || pageAddress.isNotEmpty()) {
            Hint(t("Adds a notification that opens the web browser of the PS5 with these pages."))
            state.pages.forEach { page ->
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Text(page.name, style = MaterialTheme.typography.bodyLarge, color = palette.fg, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Hint(page.url, maxLines = 1)
                    }
                    IconAction(AppIcons.X, t("Remove {0}", page.name), enabled = !isBusy) { editor.removePage(page) }
                }
            }
            if (state.pages.isEmpty()) Hint(t("Add at least one page for the web browser."))
            TextInput(pageName, { pageName = it; pageError = null }, t("Name of a new page"), enabled = !isBusy)
            TextInput(
                pageAddress,
                { pageAddress = it; pageError = null },
                t("Address"),
                placeholder = "https://",
                error = pageError,
                enabled = !isBusy,
                keyboard = KeyboardOptions(autoCorrectEnabled = false, keyboardType = KeyboardType.Uri),
            )
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                LinkButton(t("Add page"), AppIcons.Plus, Modifier.flush(), !isBusy) { addPage(editor) }
                SecondaryButton(t("Add web browser"), AppIcons.Globe, enabled = !isBusy && state.pages.isNotEmpty()) { editor.addBrowser() }
            }
        }
    }

    @Composable
    private fun Changes(editor: NotificationEditor, changes: List<PendingChange>) = Section(t("Not written yet"), Modifier.padding(bottom = Gap)) {
        changes.forEach { change ->
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(if (change.isRemoval) AppIcons.Trash else AppIcons.Plus, if (change.isRemoval) t("Remove") else t("Add"), Modifier.size(18.dp), if (change.isRemoval) palette.bad else palette.accentText)
                Column(Modifier.weight(1f)) {
                    Text(change.text, style = MaterialTheme.typography.bodyLarge, color = palette.fg, maxLines = 2, overflow = TextOverflow.Ellipsis)
                    Hint(change.detail, maxLines = 2)
                }
                IconAction(AppIcons.Undo2, t("Undo this change"), enabled = !isBusy) { editor.takeBack(change) }
            }
        }
    }

    private fun LazyListScope.entries(editor: NotificationEditor, state: NotificationState) {
        item("title") { GroupTitle(t("On the console"), Modifier.padding(bottom = Gap)) { Hint(state.countText) } }
        if (state.entries.isEmpty()) item("empty") { EmptyState(AppIcons.BellOff, t("This console has no notifications."), t("Add a shortcut and write it to the console.")) }
        items(state.entries, { "entry ${it.id}" }) { entry ->
            val removal = removals[entry.id]?.takeIf { it in state.changes }
            AppCard(Modifier.padding(bottom = Gap), PaddingValues(start = 16.dp, end = 4.dp, top = 6.dp, bottom = 6.dp)) {
                Row(Modifier.heightIn(min = 48.dp), verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                        Text(entry.text, style = MaterialTheme.typography.bodyLarge, color = if (removal == null) palette.fg else palette.fgMuted, maxLines = 2, overflow = TextOverflow.Ellipsis)
                        if (removal != null) Hint(t("Will be removed.")) else if (entry.address.isNotEmpty()) Hint(entry.address, maxLines = 1)
                    }
                    if (removal == null) IconAction(AppIcons.Trash, t("Remove"), enabled = !isBusy) { remove(editor, entry) }
                    else IconAction(AppIcons.Undo2, t("Undo this change"), enabled = !isBusy, tint = palette.accentText) { editor.takeBack(removal) }
                }
            }
        }
    }

    /** The list with the addresses of system pages. */
    @Composable
    private fun KnownAddresses() = BottomSheet({ isListOpen = false }, t("Known addresses")) {
        Hint(t("Addresses that end with = need a value, for example a title ID."))
        SearchInput(filter, { filter = it }, t("Filter"))
        val found = editor?.addresses(filter).orEmpty()
        if (found.isEmpty()) Hint(t("Nothing matches the filter."))
        // The sheet scrolls, too, so the list needs a limit.
        LazyColumn(Modifier.heightIn(max = LocalWindowInfo.current.containerDpSize.height * 0.6f)) {
            items(found) { address ->
                RowDivider()
                Box(
                    Modifier.fillMaxWidth().clickable {
                        linkAddress = address
                        linkError = null
                        isListOpen = false
                    }.heightIn(min = 48.dp).padding(vertical = 10.dp),
                    Alignment.CenterStart,
                ) { CodeText(address, palette.fg) }
            }
        }
    }
}
