package com.psmultitools.app.tools.editors

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.unit.dp
import androidx.core.net.toUri
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.JobKind
import com.psmultitools.app.jobs.ResultAction
import com.psmultitools.app.storage.Documents
import com.psmultitools.app.storage.FileActions
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.*
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.formats.FileInspector
import com.psmultitools.core.formats.FileKind
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.json.JsonFileType
import com.psmultitools.core.json.JsonForm
import com.psmultitools.core.json.JsonProblem
import com.psmultitools.core.json.JsonRowGroup
import com.psmultitools.core.json.JsonSaveCheck
import com.psmultitools.core.json.JsonTemplate
import com.psmultitools.core.net.RemotePath
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import kotlinx.coroutines.delay

/** Creates and edits the param.json of PS5 apps and the manifest.json of system apps: one field per value, or the plain text. */
class JsonEditorTool(info: ToolInfo, private val type: JsonFileType) : Tool(info) {
    private val form = JsonForm(type) { AppHost.toast(it) }
    private val drafts = DraftStore(info.id)

    /** The state of the form. It is copied at once after every change, so the input fields never show an older text. */
    private var state by mutableStateOf(form.state.value)

    /** Null for a new file. */
    private var source by mutableStateOf<JsonSource?>(null)

    /** The file as it was opened or saved, null for a new one. */
    private var original by mutableStateOf<ByteArray?>(null)
    private var group by mutableIntStateOf(0)
    private var list = LazyListState()

    /** The plain text, null while the values are shown. */
    private var document by mutableStateOf<TextDocument?>(null)

    /** The row that comes into view next. */
    private var target by mutableStateOf<String?>(null)
    private val rows = JsonRowViews({ state.canEditRows }, ::edit)
    private var isAdding by mutableStateOf(false)

    private val console = ConsoleState(ConsoleId.PS5, ConsolePort.Ftp)
    private val pathKey = "ps5.json.path.${type.fileName}"
    private var path by mutableStateOf(AppHost.settings.value(pathKey) ?: if (type === JsonFileType.param) "/data/homebrew/PPSA01234/sce_sys/param.json" else "/data/homebrew/App/manifest.json")
    private var pathError by mutableStateOf<String?>(null)

    init {
        restore()
    }

    override fun open(files: List<StorageEntry>) {
        files.firstOrNull()?.let { launch { open(it) } }
    }

    override fun onHidden() {
        document?.let { shown -> edit { form.typeText(shown.text) } }
        keepDraft()
    }

    private fun keepDraft() {
        val source = source
        val address = (source as? LocalSource)?.let { Documents.addressOf(it.file) }?.toString()
        val backup = (source as? BackupSource)?.let { Documents.addressOf(it.folder) }?.toString()
        val draft = Draft(Draft.encode(state.text.toByteArray()), original?.let(Draft::encode), source?.name.orEmpty(), address, (source as? ConsoleSource)?.path, backup)
        drafts.write(draft.takeIf { state.hasUnsavedChanges })
    }

    /** Shows the changes that were not saved when Android ended the app. */
    private fun restore() {
        val draft = drafts.read() ?: return
        val text = Draft.decode(draft.content)?.let { String(it, Charsets.UTF_8) } ?: return
        val saved = draft.original?.let(Draft::decode)
        try {
            form.restore(text, saved, draft.name)
        } catch (_: UserException) {
            return
        }
        original = saved
        source = runCatching { sourceOf(draft) }.getOrNull()
        showStart()
    }

    /** A text with an error has no rows to show. */
    private fun showStart() {
        state = form.state.value
        document = if (state.problem != null) TextDocument(state.text) else null
    }

    private fun sourceOf(draft: Draft): JsonSource? = when {
        draft.address != null -> LocalSource(Documents.file(AppHost.context, draft.address.toUri()))
        draft.consolePath != null -> ConsoleSource(console.address.ftp, draft.consolePath)
        draft.backup != null -> BackupSource(Documents.folder(AppHost.context, draft.backup.toUri()), type.pathInBackup)
        else -> null
    }

    private fun edit(change: () -> Unit) {
        change()
        state = form.state.value
    }

    // Opening

    private fun show(newSource: JsonSource?, data: ByteArray?, start: () -> Unit) {
        try {
            start()
        } catch (error: UserException) {
            showError(error)
            return
        }
        source = newSource
        original = data
        group = 0
        list = LazyListState()
        result = null
        showStart()
    }

    private suspend fun open(entry: StorageEntry) {
        if (!mayLeave()) return
        val file = when (entry) {
            is StorageFile -> entry
            is StorageFolder -> load(t("Reading the folder")) { type.findIn(entry) ?: entry } as? StorageFile ?: return createIn(entry)
        }
        val isPackage = load(t("Reading the file")) { FileInspector.identify(file) == FileKind.Ps5Package } ?: return
        open(if (isPackage) PackageSource(file) else LocalSource(file))
    }

    private suspend fun open(newSource: JsonSource) {
        val data = load(t("Reading {0}", newSource.name), if (newSource is ConsoleSource) JobKind.Console else JobKind.Short) {
            newSource.read(it) ?: throw UserException(if (newSource is ConsoleSource) t("{0} does not exist on the console.", newSource.place) else t("{0} does not exist.", newSource.place))
        } ?: return
        show(newSource, data) { form.open(data, newSource.name) }
    }

    /** Offers a new file for a backup that has none. */
    private suspend fun createIn(folder: StorageFolder) {
        if (!AppHost.dialogs.confirm(t("Create {0}", type.fileName), t("{0} has no {1}.", folder.name, type.fileName), t("Create"))) return
        create(type.templates.first(), BackupSource(folder, type.pathInBackup))
    }

    private fun create(template: JsonTemplate, place: JsonSource? = null) = show(place, null) { form.create(template) }

    private fun chooseFile() = launch { AppHost.pickers.file()?.let { open(it) } }

    private fun chooseFolder() = launch { AppHost.pickers.folder()?.let { open(it) } }

    private fun openFromConsole() {
        val address = console.require()
        val wanted = path.trim()
        pathError = if (wanted.startsWith("/") && wanted.endsWith(".json", ignoreCase = true)) null else t("Enter a path that starts with / and ends with .json.")
        if (address == null || pathError != null) return
        AppHost.settings.setValue(pathKey, wanted)
        launch { open(ConsoleSource(address.ftp, RemotePath.clean(wanted))) }
    }

    private fun leave() = launch {
        if (!mayLeave()) return@launch
        source = null
        document = null
        result = null
        edit { form.close() }
    }

    private suspend fun mayLeave(): Boolean {
        document?.let { shown -> edit { form.typeText(shown.text) } }
        if (!state.hasFile || !state.hasUnsavedChanges) return true
        val text = source?.let { t("The changes to {0} are not saved.", it.name) } ?: t("The changes to the new file are not saved.")
        return AppHost.dialogs.confirm(t("Unsaved changes"), text, t("Discard changes"), isDangerous = true)
    }

    // Saving

    private fun save(asksForPlace: Boolean = false): Unit = launch {
        document?.let { shown -> edit { form.typeText(shown.text) } }
        val check = form.checkBeforeSaving()
        state = form.state.value
        when (check) {
            is JsonSaveCheck.Refused -> {
                AppHost.dialogs.message(check.title, check.message)
                val wrong = check.path
                if (wrong != null) showRow(wrong) else state.problem?.let(::showProblem)
                return@launch
            }
            is JsonSaveCheck.Question -> if (!AppHost.dialogs.confirm(check.title, check.message + "\n\n" + check.details.joinToString("\n"), t("Save"))) return@launch
            JsonSaveCheck.Ready -> Unit
        }
        val present = source?.takeUnless { asksForPlace || it.isReadOnly }
        val place = present ?: AppHost.pickers.newFile(type.fileName)?.let(::LocalSource) ?: return@launch
        val data = form.toBytes()
        state = form.state.value
        val isSaved = load(t("Saving {0}", place.name), if (place is ConsoleSource) JobKind.Console else JobKind.Short) { operation ->
            val now = if (present == null) null else place.read(operation)
            val mayReplace = now == null || form.isUntouched(now) ||
                AppHost.dialogs.ask(operation) { confirm(t("Replace the file?"), t("{0} was changed by another program after you opened it.", place.name), t("Replace"), isDangerous = true) }
            if (mayReplace) place.write(data, operation)
            mayReplace
        }
        if (isSaved == null && present != null) {
            result = result?.withAction(ResultAction(t("Save as"), { AppIcons.FileOutput }) { save(asksForPlace = true) })
            list.scrollToItem(0)
        }
        if (isSaved != true) return@launch
        source = place
        original = data
        edit { form.markSaved(data) }
        document?.replace(state.text)
        drafts.write(null)
        when (place) {
            is LocalSource -> AppHost.toast(t("{0} was saved.", place.name), t(mark("button", "Share"))) { FileActions.share(listOf(place.file)) }
            is ConsoleSource -> AppHost.toast(t("{0} was saved on the console.", place.name))
            else -> AppHost.toast(t("{0} was saved.", place.name))
        }
    }

    // Moving on the page

    private fun undo() = edit(form::undo).also { document?.replace(state.text) }

    private fun redo() = edit(form::redo).also { document?.replace(state.text) }

    private fun showValues() {
        document?.let { shown ->
            edit {
                form.typeText(shown.text)
                form.read()
            }
        }
        document = null
    }

    private fun showText() {
        if (document == null) document = TextDocument(state.text)
    }

    private fun showRow(keyName: String) {
        showValues()
        val index = state.groups.indexOfFirst { group -> group.rows.any { it.keyName == keyName } }
        if (index >= 0) group = index
        target = keyName
    }

    private fun showProblem(problem: JsonProblem) {
        showText()
        val lines = state.text.split('\n')
        val offset = lines.take(maxOf(0, problem.line - 1)).sumOf { it.length + 1 } + maxOf(0, problem.column - 1)
        document?.moveTo(offset)
    }

    @Composable
    override fun Page() {
        EditorPage(
            this,
            state.hasFile,
            state.canUndo,
            state.canRedo,
            state.hasUnsavedChanges || state.hasExtras || original == null,
            ::undo,
            ::redo,
            { save() },
            menu = { close ->
                MenuItem(t("Save as"), AppIcons.FileOutput) { close(); save(asksForPlace = true) }
                MenuItem(t("Open file"), AppIcons.FolderOpen) { close(); chooseFile() }
                MenuItem(t("New file"), AppIcons.FilePlus) { close(); leave() }
                if (type === JsonFileType.param) MenuItem(t("Description of the keys (psdevwiki.com)"), AppIcons.Globe) { close(); FileActions.browse("https://www.psdevwiki.com/ps5/Param.json") }
            },
            extra = { if (document == null && state.canEditRows) IconAction(AppIcons.Plus, t("Add value")) { isAdding = true } },
        ) {
            val shown = document
            when {
                !state.hasFile -> StartPage()
                shown != null -> TextPage(shown)
                LocalPageWidth.current >= WidePage -> WideValues()
                else -> Values(hasGroups = true)
            }
        }
        if (isAdding) AddSheet()
        LaunchedEffect(state) {
            delay(DraftStore.WAIT)
            keepDraft()
        }
    }

    // Without a file

    @Composable
    private fun StartPage() = LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(start = Edge, end = Edge, top = 4.dp), verticalArrangement = Arrangement.spacedBy(Gap)) {
        item { Hint(info.summary) }
        item {
            Section(t("Open {0}", type.fileName), help = if (type === JsonFileType.param) t("Choose the file, the folder of a backup or a PS5 package.") else t("Choose the file or the folder of an app.")) {
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    PrimaryButton(t("Open file"), AppIcons.File) { chooseFile() }
                    SecondaryButton(t("Open folder"), AppIcons.FolderOpen) { chooseFolder() }
                }
            }
        }
        item {
            ExpandCard(t("Open from the console"), summary = t("Reads and saves the file over FTP.")) {
                ConsoleField(console, !isBusy)
                TextInput(path, { path = it; pathError = null }, t("Full path of the file on the console."), error = pathError, enabled = !isBusy, isCode = true, lines = 3, keyboard = codeKeyboard)
                PrimaryButton(t("Open"), AppIcons.Download, Modifier.fillMaxWidth(), !isBusy, ::openFromConsole)
            }
        }
        if (isBusy || result != null) item { ResultPanel() }
        item { GroupTitle(t("Create a new file")) }
        tileRows(type.templates, 1) { template, modifier ->
            ListCard(modifier) { ListRow(template.name, text = template.description, leading = { IconPlate(AppIcons.FilePlus, palette.accentText, palette.accentSoft, 40.dp) }, maxTextLines = 4) { create(template) } }
        }
        item { BottomSpace() }
    }

    @Composable
    private fun ResultPanel() = Column(verticalArrangement = Arrangement.spacedBy(Gap)) { JobPanel(this@JsonEditorTool) }

    // The values

    @Composable
    private fun Header() = AppCard {
        FileHeader(state.title.ifEmpty { type.fileName }, form.placeText(source?.place, source?.isReadOnly == true), state.hasUnsavedChanges)
        ViewChoice()
    }

    @Composable
    private fun ViewChoice(modifier: Modifier = Modifier) = ChipChoice(document != null, listOf(false, true), { if (it) showText() else showValues() }, modifier) { if (it) t("Text") else t("Values") }

    @Composable
    private fun Notices() {
        state.problem?.let { ProblemNotice(it) }
        if (state.hasExtras) Notice(t("The file has comments or a comma after the last value. The console may refuse it. Saving removes both."), AppIcons.TriangleExclamationPoint, palette.warn, palette.warnSoft)
        if (state.issues.isEmpty()) return
        Notice(t("These values look wrong. The console may ignore the file."), AppIcons.TriangleExclamationPoint, palette.warn, palette.warnSoft) {
            state.issues.forEach { issue ->
                Text(issue.text, Modifier.fillMaxWidth().clickable { showRow(issue.path) }.heightIn(min = 36.dp).padding(vertical = 6.dp), style = MaterialTheme.typography.bodyMedium, color = palette.accentText)
            }
        }
    }

    /** One line, because the keyboard leaves little room for the text. */
    @Composable
    private fun ProblemNotice(problem: JsonProblem) = Row(
        Modifier.fillMaxWidth().clip(MaterialTheme.shapes.medium).background(palette.badSoft).padding(start = 14.dp, end = 4.dp),
        Arrangement.spacedBy(10.dp),
        Alignment.CenterVertically,
    ) {
        Icon(AppIcons.TriangleExclamationPoint, null, Modifier.size(20.dp), palette.bad)
        Text(problem.toString(), Modifier.weight(1f).padding(vertical = 10.dp), style = MaterialTheme.typography.bodyMedium, color = palette.fg)
        LinkButton(t("Show")) { showProblem(problem) }
    }

    /** All values of one group. On narrow pages the names of the groups stand above them. */
    @OptIn(ExperimentalFoundationApi::class)
    @Composable
    private fun Values(hasGroups: Boolean, modifier: Modifier = Modifier) {
        val chosen = state.groups.getOrNull(group) ?: return
        val parts = rows.partsOf(chosen) { isAdding = true }
        val hasNotices = state.problem != null || state.hasExtras || state.issues.isNotEmpty()
        val isPanelShown = isBusy || result != null
        val before = listOf(hasGroups, isPanelShown, hasNotices, hasGroups).count { it }
        LazyColumn(modifier.fillMaxSize(), list, PaddingValues(start = if (hasGroups) Edge else 0.dp, end = Edge, top = 4.dp)) {
            if (hasGroups) item { Column(Modifier.padding(bottom = Gap)) { Header() } }
            if (isPanelShown) item { Column(Modifier.padding(bottom = Gap)) { ResultPanel() } }
            if (hasNotices) item { Column(Modifier.padding(bottom = Gap), Arrangement.spacedBy(Gap)) { Notices() } }
            if (hasGroups) stickyHeader { GroupChips(state.groups) }
            values(parts)
            item { BottomSpace() }
        }
        LaunchedEffect(state.problem != null) {
            // The notice tells why the values are locked. Without this, the list keeps its first value at the top and the notice stays above it.
            if (state.problem != null) list.scrollToItem(0)
        }
        LaunchedEffect(target) {
            val wanted = target ?: return@LaunchedEffect
            val index = parts.indexOfFirst { it.key == wanted }
            // The names of the groups cover the first line below them.
            if (index >= 0) list.animateScrollToItem(before + index, if (hasGroups) -200 else -40)
            target = null
        }
        var shownGroup by remember { mutableIntStateOf(group) }
        LaunchedEffect(group) {
            // Another group starts with its first value. What stands above the names of the groups stays where it is.
            if (group != shownGroup && target == null && list.firstVisibleItemIndex >= before - 1) list.scrollToItem(if (hasGroups) before - 1 else 0)
            shownGroup = group
        }
    }

    private fun LazyListScope.values(parts: List<JsonRowPart>) = itemsIndexed(parts, { _, part -> part.key }, { _, part -> part.kind }) { i, part ->
        Column(Modifier.cardPart(i == 0, i == parts.lastIndex)) { part.content() }
    }

    @Composable
    private fun GroupChips(groups: List<JsonRowGroup>) {
        val chips = remember { LazyListState(maxOf(0, group - 1)) }
        LaunchedEffect(group) { chips.animateScrollToItem(maxOf(0, group - 1)) }
        LazyRow(Modifier.background(palette.background).fillMaxWidth(), chips, PaddingValues(bottom = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            itemsIndexed(groups) { i, item -> Chip(if (item.count > 0) "${item.name} (${item.count})" else item.name, i == group) { group = i } }
        }
    }

    @Composable
    private fun WideValues() = Row(Modifier.fillMaxSize()) {
        Column(Modifier.width(300.dp).verticalScroll(rememberScrollState()).padding(start = Edge, end = Gap, top = 4.dp), Arrangement.spacedBy(Gap)) {
            Header()
            ListCard {
                state.groups.forEachIndexed { i, item ->
                    if (i > 0) RowDivider()
                    Row(
                        Modifier.fillMaxWidth().background(if (i == group) palette.accentSoft else palette.bgCard).clickable { group = i }.heightIn(min = 48.dp).padding(horizontal = 16.dp, vertical = 8.dp),
                        Arrangement.spacedBy(10.dp),
                        Alignment.CenterVertically,
                    ) {
                        Text(item.name, Modifier.weight(1f), style = MaterialTheme.typography.bodyLarge, color = if (i == group) palette.accentText else palette.fg)
                        if (item.count > 0) Hint(item.count.toString())
                    }
                }
            }
            BottomSpace()
        }
        Values(hasGroups = false, Modifier.weight(1f))
    }

    // The text

    @Composable
    private fun TextPage(shown: TextDocument) = Column(Modifier.fillMaxSize()) {
        Row(Modifier.fillMaxWidth().padding(horizontal = Edge), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            ViewChoice(Modifier.weight(1f))
            Hint(source?.name ?: type.fileName, maxLines = 1)
        }
        if (isBusy || result != null) Column(Modifier.padding(horizontal = Edge, vertical = 6.dp)) { ResultPanel() }
        state.problem?.let { Column(Modifier.padding(horizontal = Edge, vertical = 6.dp)) { ProblemNotice(it) } }
        LongTextField(shown, t("Text"), Modifier.fillMaxWidth().weight(1f).padding(top = 4.dp).background(palette.bgSunken))
        LaunchedEffect(shown, shown.version) {
            if (shown.version == 0) return@LaunchedEffect
            edit { form.typeText(shown.text) }
            // The text is checked when the user stops typing.
            delay(300)
            edit(form::read)
        }
    }

    @Composable
    private fun AddSheet() {
        var name by remember { mutableStateOf("") }
        var value by remember { mutableStateOf("") }
        var error by remember { mutableStateOf<String?>(null) }
        BottomSheet({ isAdding = false }, t("Add value")) {
            TextInput(name, { name = it; error = null }, t("Key"), placeholder = "newKey", help = t("A dot separates groups: pubtools.toolVersion."), error = error, isCode = true, keyboard = codeKeyboard)
            TextInput(value, { value = it }, t("Value"), placeholder = t("12, true or text"), help = t("Lists and groups are written as JSON: [1, 2] or { \"a\": 1 }."), isCode = true, lines = 5, keyboard = codeKeyboard)
            PrimaryButton(t("Add"), AppIcons.Plus, Modifier.fillMaxWidth(), name.isNotBlank()) {
                edit { error = form.addValue(name, value) }
                if (error == null) {
                    isAdding = false
                    showRow(name.trim())
                }
            }
        }
    }
}
