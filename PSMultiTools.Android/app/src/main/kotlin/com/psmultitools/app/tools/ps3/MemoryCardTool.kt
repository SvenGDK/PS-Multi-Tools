package com.psmultitools.app.tools.ps3

import android.content.ContentResolver
import android.net.Uri
import android.provider.DocumentsContract
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.net.toUri
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.JobKind
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.shell.DialogChoice
import com.psmultitools.app.shell.Existing
import com.psmultitools.app.shell.askToReplace
import com.psmultitools.app.shell.nameFor
import com.psmultitools.app.storage.Documents
import com.psmultitools.app.storage.FileActions
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.onlyFiles
import com.psmultitools.core.cards.CardEntry
import com.psmultitools.core.cards.CardFolder
import com.psmultitools.core.cards.CardJobs
import com.psmultitools.core.cards.CardKind
import com.psmultitools.core.cards.CardPath
import com.psmultitools.core.cards.ImageCard
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.uniqueName
import com.psmultitools.core.text.t
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import java.io.File

/** Opens, creates and changes images of PS2 memory cards. */
internal class MemoryCardTool(info: ToolInfo) : Tool(info) {
    /** An image that was open before. */
    @Serializable
    class Recent(val address: String, val name: String, val place: String)

    /** The inputs for a new image. */
    class NewImage {
        var kind by mutableStateOf(CardKind.Pcsx2)
        var megabytes by mutableIntStateOf(kind.sizes.first())
        var name by mutableStateOf(t("Memory card"))

        fun choose(value: CardKind) {
            kind = value
            if (megabytes !in value.sizes) megabytes = value.sizes.first()
        }
    }

    /** Keeps each change until it is complete in the image, also when the app ends in the middle. So this folder has to stay. */
    private val changes by lazy { DiskFolder(File(AppHost.context.filesDir, "cards").apply { mkdirs() }) }

    var card by mutableStateOf<ImageCard?>(null)
        private set

    /** The open folder of the card. */
    var folder by mutableStateOf<CardFolder?>(null)
        private set

    /** Paths of the selected entries. */
    var selection by mutableStateOf(emptySet<String>())
        private set
    var isReading by mutableStateOf(false)
        private set
    var recent by mutableStateOf(savedRecent())
        private set
    var draft by mutableStateOf<NewImage?>(null)
        private set

    val list = LazyListState()

    /** Where the user was in the folders above. */
    private val positions = HashMap<String, Pair<Int, Int>>()

    /** The selected entries that still exist. */
    private val selected: List<CardEntry> get() = folder?.entries.orEmpty().filter { it.path in selection }

    override fun open(files: List<StorageEntry>) {
        if (isFree()) files.onlyFiles().firstOrNull()?.let(::openImage)
    }

    fun chooseImage() = launch { AppHost.pickers.file()?.let(::openImage) }

    fun openRecent(entry: Recent) = launch {
        val file = load(t("Reading the memory card")) {
            try {
                Documents.file(AppHost.context, entry.address.toUri())
            } catch (error: IllegalArgumentException) {
                // The system storage reports a file that is missing in a chosen folder as a wrong address.
                throw UserException(t("{0} does not exist anymore.", entry.name), error)
            }
        } ?: return@launch
        openImage(file)
    }

    private fun openImage(file: StorageFile) = launch {
        val (card, content) = load(t("Reading the memory card")) { operation -> ImageCard.open(file, changes).let { it to CardJobs.read(it, "", operation) } } ?: return@launch
        show(card, content)
    }

    private fun show(card: ImageCard, content: CardFolder) {
        this.card = card
        folder = content
        selection = emptySet()
        positions.clear()
        list.requestScrollToItem(0)
        remember(card)
    }

    fun close() {
        card = null
        folder = null
        selection = emptySet()
        clearResult()
    }

    // The images that were open before

    private fun savedRecent(): List<Recent> = try {
        AppHost.settings.value(RECENT)?.let { Json.decodeFromString<List<Recent>>(it) }.orEmpty()
    } catch (_: SerializationException) {
        emptyList()
    }

    private fun save(entries: List<Recent>) {
        recent = entries
        AppHost.settings.setValue(RECENT, if (entries.isEmpty()) null else Json.encodeToString(entries))
    }

    private fun remember(card: ImageCard) {
        val address = Documents.addressOf(card.file)?.takeIf(::staysOpen) ?: return
        save((listOf(Recent(address.toString(), card.name, card.file.location)) + recent.filter { it.address != address.toString() }).take(MOST_RECENT))
    }

    fun forget(entry: Recent) = save(recent - entry)

    /** Files that another app has shared can only be opened once. */
    private fun staysOpen(address: Uri): Boolean {
        if (address.scheme != ContentResolver.SCHEME_CONTENT) return true
        val tree = if (DocumentsContract.isTreeUri(address)) DocumentsContract.buildTreeDocumentUri(address.authority, DocumentsContract.getTreeDocumentId(address)) else null
        return AppHost.context.contentResolver.persistedUriPermissions.any { it.isReadPermission && (it.uri == address || it.uri == tree) }
    }

    // Folders and selection

    fun openFolder(path: String) = launch {
        val card = card ?: return@launch
        val old = folder?.path ?: return@launch
        if (isBusy || isReading) return@launch
        positions[old] = list.firstVisibleItemIndex to list.firstVisibleItemScrollOffset
        val content = read(card, path) ?: return@launch
        folder = content
        selection = emptySet()
        // On the way back the list stands where it was. In a folder that was just opened it starts at the top.
        val (index, offset) = positions.remove(content.path).takeIf { old.startsWith(content.path) } ?: (0 to 0)
        list.requestScrollToItem(index, offset)
    }

    fun openParent() {
        folder?.let { openFolder(CardPath.parent(it.path)) }
    }

    fun readAgain() = launch {
        if (isBusy || isReading) return@launch
        clearResult()
        reload()
    }

    private suspend fun reload() {
        val card = card ?: return
        val content = read(card, folder?.path.orEmpty()) ?: return
        folder = content
        selection = selection.filterTo(HashSet()) { path -> content.entries.any { it.path == path } }
    }

    private suspend fun read(card: ImageCard, path: String): CardFolder? {
        isReading = true
        try {
            return withContext(Dispatchers.IO) { CardJobs.read(card, path) }
        } catch (error: CancellationException) {
            throw error
        } catch (error: Exception) {
            // The reason why a job has failed is more useful than the errors that follow from it.
            if (result == null) showError(error)
            return null
        } finally {
            isReading = false
        }
    }

    fun toggle(entry: CardEntry) {
        selection = if (entry.path in selection) selection - entry.path else selection + entry.path
    }

    fun selectAll() {
        val all = folder?.entries.orEmpty().mapTo(HashSet()) { it.path }
        selection = if (selection.containsAll(all)) emptySet() else all
    }

    fun selectNone() {
        selection = emptySet()
    }

    // Jobs

    /** Runs a job with the open card. The page shows the new content afterwards, also when the job has failed in the middle. */
    private suspend fun run(title: String, kind: JobKind, work: (ImageCard, Operation) -> ToolResult?) {
        val card = card ?: return
        if (isBusy || isReading) return
        // A result without a message comes from a question that the user has canceled. Then the selection stays.
        if (perform(title, kind) { work(card, it) }?.isEmpty == false) selection = emptySet()
        reload()
    }

    fun add(sources: List<StorageEntry>) = launch {
        val content = folder ?: return@launch
        if (sources.isEmpty() || !isFree()) return@launch
        val names = content.find(sources.map { it.name })
        if (names.isNotEmpty() && !AppHost.dialogs.confirm(t("Replace files on the memory card?"), CardJobs.replaceQuestion(names, null), t("Replace"))) return@launch
        run(t("Adding files"), JobKind.Work) { card, operation -> CardJobs.add(card, sources, content.path, operation).toResult() }
    }

    fun addFolder() = launch { AppHost.pickers.folder()?.let { add(listOf(it)) } }

    fun extract(entries: List<CardEntry> = selected) = launch {
        run(t("Extracting files"), JobKind.Work) { card, operation ->
            val images = images()
            val name = folderFor(entries, images, FileNames.clean(FileNames.stem(card.name)), operation) ?: return@run null
            images.fill(name) { CardJobs.extract(card, entries, it, operation).toResult() }
        }
    }

    /** Name of the folder for entries: the name of the card, or a new one when some of them were extracted before and the user keeps both. Null when the user cancels. */
    private fun folderFor(entries: List<CardEntry>, images: StorageFolder, name: String, operation: Operation): String? {
        val folder = images.find(name) as? StorageFolder ?: return name
        val existing = CardJobs.existing(entries, folder)
        if (existing.isEmpty()) return name
        val count = existing.size
        val text = if (count == 1) t("{0} is already in {1}.", existing[0], folder.location) else t(count, "{0} of these names is already in {1}.", "{0} of these names are already in {1}.", count, folder.location)
        val other = images.uniqueName(name, isFolder = true)
        return when (AppHost.dialogs.ask(operation) { askToReplace(t("Replace files?"), text, other) }) {
            Existing.Replace -> name
            Existing.KeepBoth -> other
            null -> null
        }
    }

    fun delete(entries: List<CardEntry> = selected) = launch {
        if (!AppHost.dialogs.confirm(t("Delete from the memory card?"), CardJobs.deleteQuestion(entries), t("Delete"), isDangerous = true)) return@launch
        run(t("Deleting"), JobKind.Short) { card, operation -> CardJobs.delete(card, entries, operation).toResult() }
    }

    fun createFolder() = launch {
        val content = folder ?: return@launch
        val name = AppHost.dialogs.prompt(t("New folder"), t("Name"), "", t("Create folder"), t("Name of the folder. Saved games use names such as BASLUS-20062.")) { content.problem(it.trim()) }?.trim() ?: return@launch
        run(t("Creating the folder"), JobKind.Short) { card, operation -> CardJobs.createFolder(card, content.path, name, operation).toResult() }
    }

    fun format() = launch {
        val card = card ?: return@launch
        if (!AppHost.dialogs.confirm(t("Format the memory card?"), CardJobs.formatQuestion(card), t("Format card"), isDangerous = true)) return@launch
        run(t("Formatting the memory card"), JobKind.Short) { _, operation -> CardJobs.format(card, operation).toResult() }
    }

    /** Saves a copy for one of the programs. The PS3 only takes 8 MB. */
    fun saveImage() = launch {
        val megabytes = ((folder ?: return@launch).info.size shr 20).toInt()
        val kinds = CardKind.entries.filter { megabytes in it.sizes }.ifEmpty { listOf(CardKind.Pcsx2, CardKind.OpenPs2Loader) }
        val kind = AppHost.dialogs.choose(t("Save card as image"), kinds.map { DialogChoice(it, it.label) }) ?: return@launch
        run(t("Saving the memory card"), JobKind.Work) { card, operation ->
            val folder = images()
            val name = FileNames.stem(card.name) + kind.extension
            // The open card must not replace itself.
            val free = if (name == card.name) folder.uniqueName(name) else AppHost.dialogs.ask(operation) { nameFor(folder, name) }
            if (free == null) null else CardJobs.saveImage(card, folder, free, operation).toResult()
        }
    }

    fun share() {
        card?.let { FileActions.share(listOf(it.file)) }
    }

    fun showDetails() = launch {
        val card = card ?: return@launch
        AppHost.dialogs.message(card.name, (listOf(card.file.location) + folder?.facts.orEmpty()).joinToString("\n"))
    }

    // New images

    fun startDraft() {
        draft = NewImage()
    }

    fun endDraft() {
        draft = null
    }

    fun create(image: NewImage) = launch {
        val kind = image.kind
        val megabytes = image.megabytes
        val name = FileNames.clean(image.name, t("Memory card")).removeSuffix(kind.extension) + kind.extension
        draft = null
        var new: Pair<ImageCard, CardFolder>? = null
        perform(t("Creating {0}", name), JobKind.Short) { operation ->
            val folder = images()
            val free = AppHost.dialogs.ask(operation) { nameFor(folder, name) } ?: return@perform null
            val card = ImageCard.create(folder, free, megabytes, changes, operation)
            new = card to CardJobs.read(card, "", operation)
            ToolResult(t("{0} was saved.", card.name), files = listOf(card.file))
        } ?: return@launch
        new?.let { (card, content) -> show(card, content) }
    }

    private fun images(): StorageFolder = AppHost.output.open().folder(FOLDER)

    @Composable
    override fun Page() = MemoryCardPage(this)

    private companion object {
        const val RECENT = "cards.recent"
        const val MOST_RECENT = 6
        const val FOLDER = "Memory cards"
    }
}
