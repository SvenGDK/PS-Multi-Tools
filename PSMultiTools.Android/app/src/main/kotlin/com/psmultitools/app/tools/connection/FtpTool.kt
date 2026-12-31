package com.psmultitools.app.tools.connection

import android.net.Uri
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.psmultitools.app.AppHost
import com.psmultitools.app.AppLog
import com.psmultitools.app.jobs.Job
import com.psmultitools.app.jobs.JobKind
import com.psmultitools.app.jobs.JobLog
import com.psmultitools.app.jobs.JobState
import com.psmultitools.app.jobs.ResultLine
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.net.LocalNetworkPermissionException
import com.psmultitools.app.shell.DialogChoice
import com.psmultitools.app.shell.nameFor
import com.psmultitools.app.storage.Documents
import com.psmultitools.app.storage.FileActions
import com.psmultitools.app.storage.TemporaryFiles
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.tools.editors.Draft
import com.psmultitools.app.tools.editors.DraftStore
import com.psmultitools.app.ui.ConsolePort
import com.psmultitools.app.ui.ConsoleState
import com.psmultitools.app.ui.TextDocument
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.formats.FileInspector
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.describe
import com.psmultitools.core.io.uniqueName
import com.psmultitools.core.io.write
import com.psmultitools.core.net.ConsoleFtp
import com.psmultitools.core.net.FtpAddress
import com.psmultitools.core.net.FtpEntry
import com.psmultitools.core.net.RemotePath
import com.psmultitools.core.text.TextFormat
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.time.LocalDateTime
import java.time.format.DateTimeFormatter
import java.util.Locale
import java.util.concurrent.CancellationException
import java.util.concurrent.atomic.AtomicReference

/** A file manager for the FTP server of a console. The list has its own connection, so the user can go on during a transfer. */
class FtpTool(info: ToolInfo) : Tool(info) {
    /** The connection of the list. */
    internal class Session(val console: ConsoleId, val address: FtpAddress, val ftp: ConsoleFtp, val offersRights: Boolean) {
        val favorites = FtpFavorites(console)
    }

    /** A copy that waits for its turn. [names] are the files and folders in it. */
    internal class Transfer(val isUpload: Boolean, val names: String, val address: FtpAddress, val onEnd: () -> Unit, val work: (ConsoleFtp, Operation) -> ToolResult) {
        /** Title of the running job. */
        val title: String get() = if (isUpload) t("Uploading {0}", names) else t("Downloading {0}", names)
    }

    /** A text file of the console in the editor. */
    internal class OpenText(val entry: FtpEntry, var format: TextFormat, val document: TextDocument)

    /** Something went wrong. [folder] is the one that the console did not show. */
    internal class Problem(val text: String, val folder: String? = null)

    private enum class Answer { Replace, Merge, Skip, KeepBoth }

    /** A question to the console. [folder] is the one that the answer opens. */
    private class Question(val folder: String?) {
        val operation = Operation()
    }

    internal val console = ConsoleState(listOf(ConsoleId.PS5, ConsoleId.PS4, ConsoleId.PS3), ConsolePort.Ftp)
    internal val folder = FtpFolder()

    /** Transfers run one after the other. */
    internal val waiting = mutableStateListOf<Transfer>()
    internal var isTransferring by mutableStateOf(false)
        private set

    /** Jobs next to a transfer, for example deleting. */
    internal val sideJobs = mutableStateListOf<Job>()
    internal var session by mutableStateOf<Session?>(null)
        private set

    /** The answer that the page waits for. Another folder ends it. */
    private var reading by mutableStateOf<Question?>(null)
    private var changes by mutableIntStateOf(0)
    internal val isReading: Boolean get() = reading != null || changes > 0

    /** Another folder is on its way. */
    internal val isOpening: Boolean get() = reading?.folder.let { it != null && it != folder.path }

    /** What went wrong with the list or a change. */
    internal var problem by mutableStateOf<Problem?>(null)

    /** The entry whose details are open. */
    internal var details by mutableStateOf<FtpEntry?>(null)
    internal var editor by mutableStateOf<OpenText?>(null)
        private set

    /** Keeps the changes in the editor, because Android can end an app in the background at any time. */
    private val drafts = DraftStore(info.id)

    /** Changes from before the end of the app. The editor opens them with the next connection to their console. */
    internal var draft by mutableStateOf<Draft?>(null)
        private set

    init {
        launch { draft = withContext(Dispatchers.IO) { drafts.read() } }
    }

    override fun onHidden() = keepDraft()

    override fun useConsole(console: ConsoleId) {
        if (isBusy || isTransferring) return
        this.console.choose(console)
        // The list still belongs to another console.
        if (editor == null && session.let { it != null && it.console != console }) disconnect()
    }

    @Composable
    override fun Page() {
        val text = editor
        val open = session
        if (text != null) FtpEditorPage(this, text) else if (open != null) FtpBrowserPage(this, open) else FtpConnectPage(this)
    }

    // The connection and the list.

    internal fun connect() = launch {
        val address = console.require()?.ftp ?: return@launch
        problem = null
        if (!AppHost.permissions.localNetwork()) {
            problem = Problem(describe(LocalNetworkPermissionException()))
            return@launch
        }
        val target = console.console
        val last = AppHost.settings.value(LAST + target.name)
        val made = AtomicReference<ConsoleFtp>()
        val found = read { operation ->
            val ftp = ConsoleFtp.connectToAny(address, operation).also(made::set)
            val rights = ftp.list("/", operation, withRights = true).any { it.mode != null }
            val (path, entries) = firstFolder(ftp, last ?: "/", operation)
            Triple(Session(target, address.copy(port = ftp.port), ftp, rights), path, folder.sorting.sort(entries))
        }
        if (found == null) {
            // Something went wrong, or the user has canceled, perhaps just when the last answer came.
            made.get()?.let { AppHost.scope.launch(Dispatchers.IO) { it.close() } }
            return@launch
        }
        val (next, path, entries) = found
        session = next
        folder.show(path, entries, emptySet())
        draft?.takeIf { it.address == target.name }?.let(::openDraft)
    }

    /** The folder of the last visit, or the next one above it that still exists. */
    private fun firstFolder(ftp: ConsoleFtp, last: String, operation: Operation): Pair<String, List<FtpEntry>> {
        var path = RemotePath.clean(last)
        while (path != "/") {
            try {
                return path to ftp.list(path, operation)
            } catch (error: UserException) {
                if (!ftp.isAlive(operation)) throw error
            }
            path = RemotePath.folderOf(path)
        }
        return path to ftp.list(path, operation)
    }

    /** Ends the connection of the list. Transfers go on. */
    internal fun disconnect() {
        val old = session ?: return
        stopReading()
        session = null
        details = null
        problem = null
        AppHost.scope.launch(Dispatchers.IO) { old.ftp.close() }
    }

    internal fun stopReading() {
        val old = reading ?: return
        reading = null
        AppHost.scope.launch(Dispatchers.IO) { old.operation.cancel() }
    }

    /** Asks the console something next to the jobs. The newest question counts. Null when it has failed or another one came. */
    private suspend fun <T : Any> read(folder: String? = null, work: (Operation) -> T): T? {
        stopReading()
        val question = Question(folder)
        reading = question
        return try {
            withContext(Dispatchers.IO) { work(question.operation) }.takeIf { reading === question }
        } catch (_: CancellationException) {
            null
        } catch (error: Exception) {
            if (reading === question) fail(error, folder)
            null
        } finally {
            if (reading === question) reading = null
        }
    }

    /** Shows an error that belongs to no job. The log file gets it, too. */
    private fun fail(error: Exception, folder: String? = null) {
        val message = describe(error)
        if (error is UserException) AppLog.info(info.id, message, error.cause) else AppLog.error(info.id, message, error)
        problem = Problem(message, folder)
    }

    internal fun go(path: String) = launch {
        problem = null
        show(path)
    }

    internal fun refresh() = go(folder.path)

    private suspend fun show(path: String, changed: Set<String> = emptySet()) {
        val current = session ?: return
        val entries = read(path) { folder.sorting.sort(current.ftp.list(path, it)) } ?: return
        if (session !== current) return
        folder.show(path, entries, changed)
        updateDetails(entries)
        AppHost.settings.setValue(LAST + current.console.name, path)
    }

    /** Most lists come without permissions. The known ones stay until the app has asked for them again, because a command can have changed them. */
    private fun updateDetails(entries: List<FtpEntry>) {
        val open = details ?: return
        val entry = entries.firstOrNull { it.path == open.path }
        details = if (entry?.mode == null) entry?.copy(mode = open.mode, owner = open.owner) else entry
        if (entry != null) launch { loadRights(entry) }
    }

    /** Opens a folder, or shows what can be done with a file. */
    internal fun tap(entry: FtpEntry) {
        when {
            folder.selected.isNotEmpty() -> folder.toggle(entry)
            entry.isFolder -> go(entry.path)
            entry.isLink -> follow(entry)
            else -> details = entry
        }
    }

    private fun follow(link: FtpEntry) = launch {
        val current = session ?: return@launch
        problem = null
        val isFolder = read { FtpTransfers.isFolder(current.ftp, link, it) } ?: return@launch
        if (isFolder) show(link.path) else details = link
    }

    /** Some servers list no permissions. The app asks for them when somebody wants to see them. */
    internal suspend fun loadRights(entry: FtpEntry) {
        val current = session ?: return
        if (entry.mode != null || !current.offersRights) return
        val full = withContext(Dispatchers.IO) {
            try {
                current.ftp.list(RemotePath.folderOf(entry.path), Operation(), withRights = true).firstOrNull { it.path == entry.path }
            } catch (_: UserException) {
                null
            }
        }
        if (full != null && details?.path == entry.path) details = full
    }

    // Small changes over the connection of the list.

    /** Runs a change and reads the folder again. Nothing ends it, because half a change is worse than a short wait. */
    private suspend fun change(changed: Set<String> = emptySet(), work: (ConsoleFtp, Operation) -> Unit): Boolean {
        val current = session ?: return false
        val path = folder.path
        problem = null
        changes++
        val isDone = try {
            withContext(Dispatchers.IO) { work(current.ftp, Operation()) }
            true
        } catch (error: Exception) {
            fail(error)
            false
        } finally {
            changes--
        }
        // The console may have done a part of several changes.
        if (session === current && folder.path == path) show(path, if (isDone) changed else emptySet())
        return isDone
    }

    private fun checkName(name: String, own: String? = null): String? = when {
        name.isEmpty() -> t("Enter a name.")
        name == "." || name == ".." -> t("This name is reserved.")
        name.any { it in "/\r\n\u0000" } -> t("The name cannot contain a slash.")
        name != own && folder.has(name) -> t("{0} already exists.", name)
        else -> null
    }

    internal fun addFolder() = launch {
        val parent = folder.path
        val name = AppHost.dialogs.prompt(t("New folder"), t("Name"), action = t("Create"), text = t("Name of the new folder in {0}", parent)) { checkName(it.trim()) }?.trim() ?: return@launch
        val path = RemotePath.combine(parent, name)
        change(setOf(path)) { ftp, operation -> ftp.createFolder(path, operation) }
    }

    internal fun rename(entry: FtpEntry) = launch {
        // An unchanged name stays as it is, also when it begins or ends with a space. A typed one loses these spaces, because keyboards add them.
        val typed = AppHost.dialogs.prompt(t("Rename"), t("New name"), entry.name, t("Rename"), t("New name of {0}", entry.name)) { if (it == entry.name) null else checkName(it.trim(), entry.name) } ?: return@launch
        val name = typed.trim()
        if (typed == entry.name || name == entry.name) return@launch
        details = null
        val path = RemotePath.combine(RemotePath.folderOf(entry.path), name)
        change(setOf(path)) { ftp, operation ->
            // The console can have made a file with this name in the meantime. Renaming would replace it.
            if (!name.equals(entry.name, ignoreCase = true) && ftp.exists(path, operation)) throw UserException(t("{0} already exists.", name))
            ftp.rename(entry.path, path, operation)
        }
    }

    internal fun changeRights(entries: List<FtpEntry>) = launch {
        val current = session ?: return@launch
        val first = entries.first()
        val present = first.mode ?: read { operation -> current.ftp.list(RemotePath.folderOf(first.path), operation, withRights = true).firstOrNull { it.path == first.path } ?: first }?.mode
        val mode = AppHost.dialogs.prompt(
            t("Change permissions"),
            t("Permissions"),
            (present ?: 777).toString().padStart(3, '0'),
            t("Change"),
            t("New permissions of {0} as an octal number: 777 allows everything, 755 lets only the owner write.", Texts.firstOf(entries.map { it.name })),
        ) { text -> if (text.trim().let { it.length in 3..4 && it.all { digit -> digit in '0'..'7' } }) null else t("Enter three or four digits from 0 to 7.") } ?: return@launch
        details = null
        val isDone = change(entries.mapTo(HashSet()) { it.path }) { ftp, operation -> entries.forEach { ftp.sendCommand("SITE CHMOD ${mode.trim()} ${it.path}", operation) } }
        if (isDone) AppHost.toast(Texts.titled(t("Permissions"), mode.trim()))
    }

    internal fun copyPath(entries: List<FtpEntry>) {
        FileActions.copy(entries.joinToString("\n") { it.path })
        folder.selectNone()
        // The message would stay behind the open sheet.
        details = null
    }

    internal fun sendCommand() = launch {
        val help = t("For example \"SITE HELP\", \"FEAT\" or \"SITE CHMOD 777 /data/file\". The text is sent to the console as it is.")
        val command = AppHost.dialogs.prompt(t("Send FTP command"), t("Command"), AppHost.settings.value(COMMAND).orEmpty(), t("Send"), help) { checkCommand(it.trim()) }?.trim() ?: return@launch
        AppHost.settings.setValue(COMMAND, command)
        send(command)
    }

    /** The commands of a transfer would get the connection out of step. */
    private fun checkCommand(command: String): String? = when (command.substringBefore(' ').uppercase(Locale.ROOT)) {
        "" -> t("Enter a command.")
        "USER", "PASS", "PORT", "EPRT", "PASV", "EPSV", "LIST", "MLSD", "NLST", "RETR", "STOR", "STOU", "APPE", "REST", "ABOR", "REIN", "QUIT", "TYPE", "MODE", "STRU", "AUTH", "PROT" ->
            t("This command belongs to the connection. Use the buttons of the page instead.")
        else -> null
    }

    /** System folders are read-only until the server mounts them again. */
    internal fun remount() = launch {
        val text = t("The FTP server mounts the system folders with write access (command MTRW). Wrong changes there can stop the console from starting.")
        if (AppHost.dialogs.confirm(t("Make system folders writable"), text, t("Continue"), isDangerous = true)) send("MTRW")
    }

    private suspend fun send(command: String) {
        val current = session ?: return
        problem = null
        val (isAccepted, answer) = read { current.ftp.tryCommand(command, it) } ?: return
        AppHost.dialogs.message(if (isAccepted) t("The console accepted the command") else t("The console refused the command"), "$command\n\n${answer.ifEmpty { t("No text in the answer.") }}")
        show(folder.path)
    }

    // Jobs.

    /** Runs a job next to a transfer. Null when it has failed or the user has canceled it. */
    private suspend fun <T : Any> runAside(title: String, work: (Operation) -> T): T? {
        problem = null
        var value: T? = null
        val end = CompletableDeferred<Job>()
        val job = AppHost.jobs.start(info.id, title, info.icon, JobKind.Console, JobLog(), end::complete) { operation ->
            value = work(operation)
            null
        }
        sideJobs += job
        val ended = end.await()
        sideJobs -= job
        if (ended.state == JobState.Failed) {
            problem = Problem(ended.result?.message.orEmpty())
            AppHost.onJobEnd(ended)
        }
        return value.takeIf { ended.state == JobState.Done }
    }

    internal fun delete(entries: List<FtpEntry>) = launch {
        val current = session ?: return@launch
        val parent = RemotePath.folderOf(entries.first().path)
        val text = if (entries.size == 1) t("Delete {0} on the console?", entries[0].path)
        else t(entries.size, "Delete {0} entry of {1} on the console?", "Delete {0} entries of {1} on the console?", entries.size, parent) + "\n\n" + Texts.firstOf(entries.map { it.name }, 10) + "\n"
        val warning = Texts.sentences(if (entries.any { it.isFolder }) t("Folders are deleted with everything in them.") else null, t("This cannot be undone."))
        if (!AppHost.dialogs.confirm(t("Delete on the console"), if (entries.size == 1) Texts.sentences(text, warning) else "$text\n$warning", t("Delete"), isDangerous = true)) return@launch
        folder.selectNone()
        details = null
        val message = runAside(t("Deleting {0}", Texts.firstOf(entries.map { it.name }, 2))) { operation ->
            for (entry in entries) FtpTransfers.delete(current.ftp, entry, operation)
            if (entries.size == 1) t("{0} was deleted.", entries[0].name) else t(entries.size, "{0} entry was deleted.", "{0} entries were deleted.", entries.size)
        }
        if (message != null) AppHost.toast(message)
        if (session === current && folder.path == parent) show(parent)
    }

    /** Loads a file into the memory of the app, for another app or tool. */
    private suspend fun fetch(entry: FtpEntry): StorageFile? {
        val current = session ?: return null
        val size = ByteSize.format(entry.size)
        if (entry.size > LARGE && !AppHost.dialogs.confirm(t("Open {0}", entry.name), t("The file is {0} large. The app downloads it completely and deletes its copy at the next start.", size), t("Continue"))) return null
        details = null
        return runAside(t("Opening {0}", entry.name)) { operation ->
            // Files with the same name from other folders must not replace one that another app still shows.
            val place = Integer.toHexString(listOf(current.address.host, entry.path, entry.size, entry.modified).hashCode())
            val target = DiskFolder(TemporaryFiles.folder(AppHost.context)).folder("ftp").folder(place)
            val name = FtpTransfers.nameOf(entry)
            (target.find(name) as? StorageFile)?.takeIf { entry.modified > 0 && it.size == entry.size }
                ?: ConsoleFtp.connect(current.address, operation).use { it.downloadFile(entry.path, target, name, operation) }
        }
    }

    internal fun open(entry: FtpEntry) = launch {
        val file = fetch(entry) ?: return@launch
        val tools = withContext(Dispatchers.IO) { AppHost.tools.accepting(FileInspector.identify(file)) }
        // Without a visible window, Android does not let the app open another one. The question waits for the user then.
        if (tools.isEmpty() && AppHost.isVisible) {
            FileActions.open(file)
            return@launch
        }
        val choices = tools.map { tool -> DialogChoice({ AppHost.openTool(tool.id, listOf(file)) }, tool.name, tool.summary, tool.icon) } +
            DialogChoice({ FileActions.open(file) }, t("Another app"), icon = { AppIcons.ExternalLink })
        AppHost.dialogs.choose(t("Open with"), choices, entry.name)?.invoke()
    }

    internal fun share(entry: FtpEntry) = launch { fetch(entry)?.let { FileActions.share(listOf(it)) } }

    // Transfers.

    internal fun download(entries: List<FtpEntry>) = launch {
        val current = session ?: return@launch
        folder.selectNone()
        details = null
        problem = null
        val work = try {
            chooseDownload(current, entries)
        } catch (error: Exception) {
            fail(error)
            null
        } ?: return@launch
        start(Transfer(isUpload = false, Texts.firstOf(entries.map { it.name }, 2), current.address, {}, work))
    }

    /** Asks what to do with files that exist on this device. Null when the user cancels. */
    private suspend fun chooseDownload(current: Session, entries: List<FtpEntry>): ((ConsoleFtp, Operation) -> ToolResult)? {
        val output = withContext(Dispatchers.IO) { AppHost.output.find() }
        val single = entries.singleOrNull()
        if (single != null && !single.isFolder && !single.isLink) {
            val name = AppHost.dialogs.nameFor(output, FtpTransfers.nameOf(single)) ?: return null
            return { ftp, operation -> FtpTransfers.download(ftp, entries, AppHost.output.open(), skipsComplete = false, operation, name) }
        }
        val present = withContext(Dispatchers.IO) { output?.list().orEmpty().mapTo(HashSet()) { it.name.lowercase() } }
        val existing = entries.filter { FtpTransfers.nameOf(it).lowercase() in present }
        if (output == null || existing.isEmpty()) return { ftp, operation -> FtpTransfers.download(ftp, entries, AppHost.output.open(), skipsComplete = false, operation) }
        val text = t(
            existing.size,
            "{0} is already in {1}. \"Replace\" downloads everything again. \"Skip\" keeps files of the same size and downloads the rest.",
            "{0} are already in {1}. \"Replace\" downloads everything again. \"Skip\" keeps files of the same size and downloads the rest.",
            Texts.firstOf(existing.map { it.name }), AppHost.output.label,
        )
        // Several entries get a folder of their own next to the existing ones. It has the name of the folder on the console.
        val parent = FileNames.clean(RemotePath.nameOf(RemotePath.folderOf(entries[0].path)).ifEmpty { current.console.name }, "_")
        val other = withContext(Dispatchers.IO) { if (single == null) output.uniqueName(parent, isFolder = true) else output.uniqueName(FtpTransfers.nameOf(single), single.isFolder) }
        val answer = ask(t("Files already exist"), text, Answer.Skip, Answer.Replace, Answer.KeepBoth, free = other) ?: return null
        return { ftp, operation ->
            val target = AppHost.output.open()
            when {
                answer != Answer.KeepBoth -> FtpTransfers.download(ftp, entries, target, answer == Answer.Skip, operation)
                single == null -> FtpTransfers.download(ftp, entries, target.folder(other), skipsComplete = false, operation)
                else -> FtpTransfers.download(ftp, entries, target, skipsComplete = false, operation, other)
            }
        }
    }

    /** Uploads files from the system picker into the folder that was open at that moment. */
    internal fun uploadFiles(uris: List<Uri>, target: String) = upload(target) { uris.map { Documents.file(AppHost.context, it) } }

    internal fun uploadFolder(uri: Uri, target: String) = upload(target) { listOf(Documents.folder(AppHost.context, uri)) }

    private fun upload(target: String, find: () -> List<StorageEntry>) = launch {
        val current = session ?: return@launch
        problem = null
        val (found, entries) = read { operation -> find() to current.ftp.list(target, operation) } ?: return@launch
        val present = entries.associateBy { it.name }
        val removed = mutableListOf<FtpEntry>()
        var items = found
        val files = items.filter { present[it.name]?.isFolder == false }
        if (files.isNotEmpty()) {
            val text = t(files.size, "{0} is already in {1} on the console.", "{0} are already in {1} on the console.", Texts.firstOf(files.map { it.name }), target)
            if (ask(t("Files already exist"), text, Answer.Skip, Answer.Replace).let { it ?: return@launch } == Answer.Skip) items = items - files.toSet()
            // A folder cannot have the place of a file, so the file has to go first.
            else removed += files.filterIsInstance<StorageFolder>().map { present.getValue(it.name) }
        }
        val folders = items.filter { it is StorageFolder && present[it.name]?.isFolder == true }
        if (folders.isNotEmpty()) {
            val text = t(
                folders.size,
                "{0} is already in {1} on the console. \"Merge\" adds the files and replaces those with the same name. \"Replace\" deletes the folder on the console first.",
                "{0} are already in {1} on the console. \"Merge\" adds the files and replaces those with the same name. \"Replace\" deletes the folders on the console first.",
                Texts.firstOf(folders.map { it.name }), target,
            )
            if (ask(t("Folders already exist"), text, Answer.Merge, Answer.Replace).let { it ?: return@launch } == Answer.Replace) removed += folders.map { present.getValue(it.name) }
        }
        if (items.isEmpty()) return@launch
        val paths = items.mapTo(HashSet()) { RemotePath.combine(target, it.name) }
        start(Transfer(isUpload = true, Texts.firstOf(items.map { it.name }, 2), current.address, { showNew(current, target, paths) }) { ftp, operation -> FtpTransfers.upload(ftp, items, target, removed, operation) })
    }

    /** Reads the folder of an upload again when it is still the open one. */
    private fun showNew(from: Session, path: String, changed: Set<String>) {
        if (session === from && folder.path == path) launch { show(path, changed) }
    }

    /** @param free The other name for [Answer.KeepBoth]. */
    private suspend fun ask(title: String, text: String, vararg answers: Answer, free: String = ""): Answer? = AppHost.dialogs.choose(
        title,
        answers.map { answer ->
            when (answer) {
                Answer.Replace -> DialogChoice(answer, t("Replace"), icon = { AppIcons.Replace })
                Answer.Merge -> DialogChoice(answer, t("Merge"), icon = { AppIcons.Merge })
                Answer.Skip -> DialogChoice(answer, t("Skip"), icon = { AppIcons.FileCheck })
                Answer.KeepBoth -> DialogChoice(answer, t("Keep both"), free, { AppIcons.Copy })
            }
        },
        text,
    )

    private fun start(transfer: Transfer) {
        waiting += transfer
        runTransfers()
    }

    /** Runs the waiting transfers. After an error or a stop, the others wait until the user goes on. */
    internal fun runTransfers() = launch {
        if (isTransferring) return@launch
        isTransferring = true
        val done = mutableListOf<ToolResult>()
        while (waiting.isNotEmpty()) {
            val transfer = waiting.removeAt(0)
            val outcome = perform(transfer.title, JobKind.Console, keepLog = done.isNotEmpty()) { operation ->
                // After "Cancel", an upload needs the connection once more to delete its partial file, so the job must not close it.
                ConsoleFtp.connect(transfer.address, operation).use { transfer.work(it, operation) }
            }
            transfer.onEnd()
            done += outcome ?: break
        }
        isTransferring = false
        val last = result ?: return@launch
        val earlier = done.filter { it !== last }
        if (earlier.isNotEmpty()) result = ToolResult(last.message, last.state, last.files + earlier.flatMap { it.files }, earlier.map { ResultLine(it.state, it.message) }, last.actions)
    }

    // The editor.

    internal fun canEdit(entry: FtpEntry): Boolean = !entry.isFolder && entry.size <= MOST_TEXT && FileNames.extension(entry.name) !in binary

    internal fun edit(entry: FtpEntry) = launch {
        val current = session ?: return@launch
        // The app keeps the changes of one file. There can still be some for another console.
        if (!dropDraft()) return@launch
        details = null
        problem = null
        val (text, format) = read { operation ->
            val data = current.ftp.read(entry.path, operation, MOST_TEXT) ?: throw UserException(t("{0} does not exist on the console.", entry.path))
            TextFormat.read(data) ?: throw UserException(t("{0} is not a text file.", entry.name))
        } ?: return@launch
        editor = OpenText(entry, format, TextDocument(text))
    }

    internal fun save(open: OpenText) = launch {
        val current = session ?: return@launch
        val document = open.document
        val version = document.version
        val text = document.text
        val path = open.entry.path
        var format = open.format
        val letter = format.missingIn(text)
        if (letter != null) {
            val question = t("The file uses {0}, which does not include the character \"{1}\". Save it as UTF-8 instead?", format.name, letter)
            if (!AppHost.dialogs.confirm(t("Unsupported characters"), question, t("Save as UTF-8"))) return@launch
            format = format.toUtf8()
        }
        val backups = "${AppHost.output.label}/$BACKUPS"
        val question = t("This replaces {0} on the console. The app saves the original in the folder {1} on this device first.", path, backups)
        if (!AppHost.dialogs.confirm(t("Replace the file?"), question, t("Replace"))) return@launch
        val isDone = change(setOf(path)) { ftp, operation ->
            // The console can have changed the file in the meantime, so this is the version to keep.
            ftp.read(path, operation)?.let { keepOriginal(current, open.entry, it) }
            ftp.write(path, format.write(text), operation)
        }
        if (!isDone) return@launch
        open.format = format
        document.savedVersion = version
        keepDraft()
        AppHost.toast(t("{0} was saved.", open.entry.name))
    }

    /** Backups of the app belong to a PS5. The other consoles get the same folders without the list for restoring. */
    private fun keepOriginal(current: Session, entry: FtpEntry, data: ByteArray) {
        if (current.console == ConsoleId.PS5) {
            AppHost.backups.create(current.address.host, info.id, Texts.titled(info.name, entry.name)).add(entry.name, entry.path, data)
            return
        }
        val parent = AppHost.output.open().folder(BACKUPS).folder("${current.console.name} ${FileNames.clean(current.address.host, "console")}")
        parent.folder(parent.uniqueName(LocalDateTime.now().format(DateTimeFormatter.ofPattern("yyyy-MM-dd HH-mm-ss", Locale.ROOT)), isFolder = true)).write(FtpTransfers.nameOf(entry), data)
    }

    internal fun closeEditor() = launch {
        val open = editor ?: return@launch
        if (open.document.hasChanges && !mayDiscard(open.entry.name)) return@launch
        problem = null
        editor = null
        drafts.write(null)
    }

    private suspend fun mayDiscard(name: String): Boolean = AppHost.dialogs.confirm(t("Discard changes"), t("The changes to {0} are not saved.", name), t("Discard"), isDangerous = true)

    /** Writes the changes of the open text into the storage of the app. */
    internal fun keepDraft() {
        val open = editor ?: return
        val current = session ?: return
        if (!open.document.hasChanges) {
            drafts.write(null)
            return
        }
        val text = open.document.text
        launch {
            val kept = withContext(Dispatchers.Default) {
                // A character that the file cannot hold must not get lost here either.
                val format = if (open.format.missingIn(text) == null) open.format else open.format.toUtf8()
                Draft(Draft.encode(format.write(text)), name = open.entry.name, address = current.console.name, consolePath = open.entry.path)
            }
            if (editor === open && open.document.hasChanges) drafts.write(kept)
        }
    }

    private fun openDraft(kept: Draft) {
        draft = null
        val path = kept.consolePath ?: return
        val (text, format) = Draft.decode(kept.content)?.let(TextFormat::read) ?: return
        editor = OpenText(FtpEntry(path, kept.name, isFolder = false), format, TextDocument(text).also { it.version++ })
        AppHost.toast(t("The changes to {0} are not saved.", kept.name))
    }

    internal fun discardDraft() = launch { dropDraft() }

    /** Removes the changes from before the end of the app. False when the user wants to keep them. */
    private suspend fun dropDraft(): Boolean {
        if (!mayDiscard(draft?.name ?: return true)) return false
        draft = null
        drafts.write(null)
        return true
    }

    private companion object {
        const val LAST = "ftp.folder."
        const val COMMAND = "ftp.command"
        const val BACKUPS = "Backups"
        const val MOST_TEXT = 1 shl 20
        const val LARGE = 200L shl 20

        /** Files that are no text for sure. The page offers no editor for them. */
        val binary = setOf(
            ".pkg", ".png", ".jpg", ".jpeg", ".gif", ".webp", ".dds", ".jxr", ".mp4", ".webm", ".mp3", ".at3", ".at9", ".wav", ".pam", ".pamf", ".zip", ".7z", ".rar", ".tar", ".gz", ".elf", ".bin", ".self",
            ".sprx", ".prx", ".rpl", ".dat", ".db", ".sfo", ".sfb", ".edat", ".sdat", ".rap", ".rif", ".iso", ".cso", ".pup", ".ucp", ".trp", ".ttf", ".otf", ".exe", ".dll", ".jar", ".gnf", ".p3t",
        )
    }
}
