package com.psmultitools.core.ps5

import com.psmultitools.core.Outcome
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.describe
import com.psmultitools.core.io.fileAt
import com.psmultitools.core.io.readAll
import com.psmultitools.core.packages.PackageMerger
import com.psmultitools.core.packages.Ps5Package
import com.psmultitools.core.packages.Ps5ParamInfo
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import java.io.IOException
import java.util.Locale
import java.util.concurrent.CancellationException

/** Where a package of the list is on its way to this device. */
enum class UpdateState(private val label: String) {
    Waiting(mark("Not downloaded")),
    Loading(mark("Downloading")),
    Loaded(mark("Downloaded")),
    Failed(mark("Failed"));

    val text: String get() = t(label)
}

/** The columns of the list with the packages. */
enum class UpdateColumn { File, Title, Size, State, Merge }

/** A package of the list: found on the site, or in the download folder already. */
class UpdateItem internal constructor(
    /** Stays the same while the item changes. */
    val id: Long,
    val fileName: String,
    val titleId: String,
    /** Null for files that were in the folder before. */
    val address: String?,
    /** The file as part of an update. Null when its name is not the one of an update. */
    internal val found: UpdateFile? = null,
    /** 0 while it is not known. */
    val size: Long = 0,
    val state: UpdateState = UpdateState.Waiting,
    /** True when all pieces are joined already. */
    val isMerged: Boolean = false,
    /** The file on this device. */
    val file: StorageFile? = found?.file,
) {
    val update: UpdatePackage? = UpdatePackage.parse(fileName)

    /** True for a file that has to be merged with others. Without a number in its name only the file itself tells that, so it is known after the download. */
    val isPiece: Boolean get() = found?.isPiece ?: !update?.part.isNullOrEmpty()

    val canLoad: Boolean get() = address != null && (state == UpdateState.Waiting || state == UpdateState.Failed)

    val sizeText: String get() = if (size > 0) ByteSize.format(size) else ""

    val mergeText: String get() = if (isMerged) t("Merged") else if (isPiece) t("Not merged") else ""

    /** True for the last part of an update. Its server is known for certificates that the system does not trust. */
    val mayHaveCertificateProblem: Boolean get() = update?.isSource == true

    internal fun with(
        found: UpdateFile? = this.found, size: Long = this.size, state: UpdateState = this.state, isMerged: Boolean = this.isMerged, file: StorageFile? = found?.file ?: this.file,
    ): UpdateItem = UpdateItem(id, fileName, titleId, address, found, size, state, isMerged, file)
}

/** What the page of the game updates shows. */
data class UpdatesState(
    /** Data of the title from the site. */
    val title: UpdateTitle? = null,
    /** The page for the web view. */
    val page: String? = null,
    val items: List<UpdateItem> = emptyList(),
    /** What happened last, shown below the site. */
    val message: String = t("Click a download button on the page. Its package appears in the Downloads list."),
    val column: UpdateColumn = UpdateColumn.File,
    val isDescending: Boolean = false,
) {
    /** Name of the tab with the list. */
    val downloadsLabel: String get() = items.count { it.canLoad }.let { if (it > 0) t(it, "Downloads ({0} new)", "Downloads ({0} new)", it) else t("Downloads") }
}

/** Finds official game updates on prosperopatches.com, keeps the list of their packages and prepares them for the merger. */
class GameUpdates {
    private val current = MutableStateFlow(UpdatesState())
    private var lastId = 0L

    val state: StateFlow<UpdatesState> = current.asStateFlow()

    /** Looks for the updates of a title. The found page is in [UpdatesState.page]. */
    fun search(text: String, operation: Operation): UpdateTitle {
        val id = text.trim().uppercase(Locale.ROOT)
        if (!UpdateBlocker.isTitleId(id)) throw UserException(t("Enter a title ID with four letters and five digits, for example PPSA01650."))
        current.update { it.copy(title = null) }
        val title = try {
            UpdateSite.find(id, operation)
        } catch (error: IOException) {
            operation.throwIfCancelled()
            throw UserException(t("The site does not answer. {0}", describe(error)), error)
        } ?: throw UserException(t("The site does not know {0}. Only PS5 titles are listed there.", id))
        current.update { it.copy(title = title, page = UpdateSite.pageOf(id)) }
        return title
    }

    /**
     * The title ID of a game folder or package on this device, for [search].
     * @param folder The folder of a package, when it is known. A split package needs its other parts.
     */
    fun titleIdOf(source: StorageEntry, folder: StorageFolder? = null): String {
        val id = try {
            when (source) {
                is StorageFolder -> source.fileAt("sce_sys/param.json")?.open()?.use { Ps5ParamInfo.parse(String(it.readAll(MAX_PARAM), Charsets.UTF_8)).titleId }
                is StorageFile -> Ps5Package.open(source, folder).use { it.titleId }
            }
        } catch (_: IOException) {
            null
        } catch (_: UserException) {
            null
        }
        return id?.takeIf { UpdateBlocker.isTitleId(it) } ?: throw UserException(t("{0} has no PS5 title ID.", source.name))
    }

    /** Page for the web browser: the one of the title that the user has typed, or the start page. */
    fun browserPage(text: String): String = text.trim().uppercase(Locale.ROOT).let { if (UpdateBlocker.isTitleId(it)) UpdateSite.pageOf(it) else UpdateSite.ADDRESS }

    /** Takes over a package address from the web view, the clipboard or another app. Returns its item, or null when the address leads to no package. */
    fun addAddress(address: String): UpdateItem? {
        val name = UpdateSite.packageName(address) ?: return null
        current.value.items.firstOrNull { it.fileName.equals(name, ignoreCase = true) }?.let { known ->
            current.update { it.copy(message = t("{0} is already in the list.", name)) }
            return known
        }
        val titleId = UpdatePackage.parse(name)?.titleId ?: current.value.title?.titleId.orEmpty()
        val item = UpdateItem(nextId(), name, titleId, address.trim())
        current.update { insert(it, item).copy(message = t("{0} is in the Downloads list now.", name)) }
        return item
    }

    /** Adds all package addresses of a text. Fails with a message for the user when it has none. */
    fun addText(text: String): List<UpdateItem> =
        webAddress.findAll(text).mapNotNull { addAddress(it.value.trimEnd('.', ',', ';', ':', ')', ']')) }.toList().ifEmpty { throw UserException(t("The text contains no address of a .pkg file.")) }

    /** The packages that a button for all downloads has to load: the chosen ones, or all new ones when nothing is chosen. */
    fun toLoad(chosen: Collection<Long>): List<UpdateItem> {
        val items = current.value.items.filter { (chosen.isEmpty() || it.id in chosen) && it.canLoad }
        return items.ifEmpty { throw UserException(t("The selected packages are already downloaded.")) }
    }

    /** Question before a package is loaded from a server with an unknown certificate. */
    fun certificateQuestion(item: UpdateItem, server: String): String = t(
        "{0} comes from {1}. The system cannot check who runs this server, so the file could be changed on its way. This is a known problem of the server for the last part of an update.",
        item.fileName, server,
    )

    /**
     * Loads a package and keeps track of its state.
     * @param folder The download folder.
     * @param download Loads the file of an address into the folder.
     */
    fun load(id: Long, folder: StorageFolder, download: (address: String, name: String) -> StorageFile): StorageFile {
        val item = find(id)?.takeIf { it.canLoad } ?: throw UserException(t("The selected packages are already downloaded."))
        change(id) { it.with(state = UpdateState.Loading) }
        try {
            val file = download(item.address!!, item.fileName)
            val found = item.update?.let { UpdateFile(it, file, folder) }
            change(id) { it.with(found = found, size = file.size, state = UpdateState.Loaded, file = file) }
            return file
        } catch (error: CancellationException) {
            change(id) { it.with(state = UpdateState.Waiting) }
            throw error
        } catch (error: Exception) {
            change(id) { it.with(state = UpdateState.Failed) }
            throw error
        }
    }

    /** Notes the size that the server tells, so it is known before the download. */
    fun setSize(id: Long, size: Long) = change(id) { if (it.size == 0L) it.with(size = size) else it }

    /** Lists the update packages of the download folder and looks which updates are merged. */
    fun scan(folder: StorageFolder, operation: Operation) {
        val files = UpdatePackage.find(folder, operation)
        val merged = files.filter { it.update.isMerged }.mapTo(HashSet()) { it.update.set.lowercase() }
        val locations = files.associateBy { it.file.location }
        current.update { before ->
            // Files that were deleted with another app leave the list, new ones come in.
            var state = before.copy(items = before.items.filter { item -> item.state != UpdateState.Loaded || item.found == null || item.found.file.location in locations })
            for (file in files) {
                if (state.items.any { it.file?.location == file.file.location }) continue
                val listed = state.items.firstOrNull { it.file == null && it.state != UpdateState.Loading && it.fileName.equals(file.file.name, ignoreCase = true) }
                state = if (listed == null) insert(state, UpdateItem(nextId(), file.file.name, file.update.titleId, null, file, file.file.size, UpdateState.Loaded))
                else state.copy(items = state.items.map { if (it.id == listed.id) it.with(found = file, size = file.file.size, state = UpdateState.Loaded) else it })
            }
            state.copy(items = state.items.map { item -> item.with(isMerged = item.update?.set?.lowercase() in merged) })
        }
    }

    /** Sorts the list. The same column a second time turns the order around. */
    fun sort(column: UpdateColumn) = current.update { state ->
        val sorted = state.copy(column = column, isDescending = column == state.column && !state.isDescending)
        sorted.copy(items = sorted.items.sortedWith(orderOf(sorted)))
    }

    /** Question before an update is merged a second time, null when it was not merged yet. */
    fun mergeQuestion(id: Long): String? = find(id)?.takeIf { it.isMerged }?.update?.let { t("{0} already exists.", it.mergedName) }

    /** All pieces of the update that a file belongs to, in the order and with the names that the merger expects. */
    fun pieces(id: Long): List<StorageFile> {
        val item = find(id)
        val file = item?.found
        if (file == null || !file.isPiece) {
            throw UserException(if (item?.isMerged == true) t("{0} is already merged.", item.fileName) else t("Choose a downloaded part of the update, for example the last one with _sc.pkg."))
        }
        if (current.value.items.any { it.state == UpdateState.Loading && it.update?.set == file.update.set }) throw UserException(t("Wait until all parts of this update are downloaded."))
        return file.pieces()
    }

    /** Joins all pieces of an update to one package in a folder. Ask [mergeQuestion] first. */
    fun merge(id: Long, target: StorageFolder, operation: Operation): Outcome {
        val set = PackageMerger.find(pieces(id)).sets.single()
        set.problem?.let { throw UserException(t("{0} cannot be merged. {1}", set.name, it)) }
        val file = PackageMerger.merge(set, target, operation)
        current.update { state -> state.copy(items = state.items.map { if (it.update?.set.equals(set.name, ignoreCase = true)) it.with(isMerged = true) else it }) }
        return Outcome(t(set.parts.size, "{0} part was merged into {1}.", "{0} parts were merged into {1}.", set.parts.size, set.outputName), files = listOf(file))
    }

    /** Question before [delete], null when none of the items has a file on this device. */
    fun deleteQuestion(ids: Collection<Long>): String? {
        val files = current.value.items.filter { it.id in ids }.mapNotNull { it.file }
        return when (files.size) {
            0 -> null
            1 -> t("This deletes {0} from this device.", files[0].location)
            else -> t(files.size, "This deletes {0} file from this device.", "This deletes {0} files from this device.", files.size)
        }
    }

    /** Takes items out of the list and deletes their files. Returns the problems in words, empty when all went well. */
    fun delete(ids: Collection<Long>): List<String> {
        val problems = ArrayList<String>()
        for (item in current.value.items.filter { it.id in ids }) {
            if (item.state == UpdateState.Loading) {
                problems += t("{0} is being downloaded. Cancel it on the Activity page first.", item.fileName)
                continue
            }
            try {
                item.file?.delete()
                current.update { state -> state.copy(items = state.items.filter { it.id != item.id }) }
            } catch (error: IOException) {
                problems += t("{0} could not be deleted. {1}", item.fileName, describe(error))
            } catch (error: UserException) {
                problems += t("{0} could not be deleted. {1}", item.fileName, describe(error))
            }
        }
        return problems
    }

    private fun find(id: Long): UpdateItem? = current.value.items.firstOrNull { it.id == id }

    private fun change(id: Long, block: (UpdateItem) -> UpdateItem) = current.update { state -> state.copy(items = state.items.map { if (it.id == id) block(it) else it }) }

    /** Puts an item to its place. The others stay where they are, also when their state has changed since they were sorted. */
    private fun insert(state: UpdatesState, item: UpdateItem): UpdatesState {
        val index = (state.items + item).sortedWith(orderOf(state)).indexOf(item)
        return state.copy(items = state.items.toMutableList().also { it.add(index, item) })
    }

    private fun orderOf(state: UpdatesState): Comparator<UpdateItem> {
        val order: Comparator<UpdateItem> = when (state.column) {
            UpdateColumn.File -> compareBy(String.CASE_INSENSITIVE_ORDER) { it.fileName }
            UpdateColumn.Title -> compareBy { it.titleId }
            UpdateColumn.Size -> compareBy { it.size }
            UpdateColumn.State -> compareBy { it.state }
            UpdateColumn.Merge -> compareBy { it.mergeText }
        }
        return (if (state.isDescending) order.reversed() else order).then(compareBy(String.CASE_INSENSITIVE_ORDER) { it.fileName })
    }

    @Synchronized
    private fun nextId(): Long = ++lastId

    private companion object {
        const val MAX_PARAM = 32 shl 20
        val webAddress = Regex("https?://[^\\s\"'<>]+", RegexOption.IGNORE_CASE)
    }
}
