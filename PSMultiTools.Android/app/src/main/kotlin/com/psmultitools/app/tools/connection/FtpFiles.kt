package com.psmultitools.app.tools.connection

import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.ResultState
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.PendingFile
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.net.ConsoleFtp
import com.psmultitools.core.net.FtpEntry
import com.psmultitools.core.net.FtpFailure
import com.psmultitools.core.net.RemotePath
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json

/** A folder of a console that many people need. */
internal class FtpPlace(val path: String, private val text: String) {
    val name: String get() = t(text)
}

/** What has to run on a console before it shows its files, and the folders that most people look for. */
internal class FtpServer private constructor(private val program: String, val places: List<FtpPlace>) {
    val name: String get() = t(program)

    companion object {
        private val ps3 = FtpServer(
            mark("webMAN MOD, multiMAN or another FTP server"),
            listOf(
                FtpPlace("/dev_hdd0", mark("Internal drive")),
                FtpPlace("/dev_hdd0/game", mark("Installed games")),
                FtpPlace("/dev_hdd0/GAMES", mark("Game folders")),
                FtpPlace("/dev_hdd0/PS3ISO", mark("Disc images")),
                FtpPlace("/dev_hdd0/packages", mark("Packages")),
                FtpPlace("/dev_hdd0/home", mark("Users and save data")),
                FtpPlace("/dev_usb000", mark("USB drive")),
            ),
        )
        private val ps4 = FtpServer(
            mark("GoldHEN or an FTP payload"),
            listOf(
                FtpPlace("/data", mark("Data of homebrew")),
                FtpPlace("/data/GoldHEN", "GoldHEN"),
                FtpPlace("/data/pkg", mark("Packages")),
                FtpPlace("/user/app", mark("Installed games")),
                FtpPlace("/user/patch", mark("Installed updates")),
                FtpPlace("/user/addcont", mark("Installed add-ons")),
                FtpPlace("/user/home", mark("Users and save data")),
                FtpPlace("/mnt/usb0", mark("USB drive")),
            ),
        )
        private val ps5 = FtpServer(
            mark("etaHEN or an FTP payload"),
            listOf(
                FtpPlace("/data", mark("Data of homebrew")),
                FtpPlace("/data/homebrew", mark("Homebrew and games")),
                FtpPlace("/data/etaHEN", "etaHEN"),
                FtpPlace("/user/app", mark("Installed games")),
                FtpPlace("/user/appmeta", mark("Pictures of installed games")),
                FtpPlace("/mnt/usb0", mark("USB drive")),
                FtpPlace("/mnt/ext0", mark("Extended storage")),
                FtpPlace("/mnt/ext1", mark("M.2 drive")),
            ),
        )

        fun of(console: ConsoleId): FtpServer = when (console) {
            ConsoleId.PS3 -> ps3
            ConsoleId.PS4 -> ps4
            else -> ps5
        }
    }
}

/** The folders of a console that the user wants to find again. */
internal class FtpFavorites(private val console: ConsoleId) {
    private val key get() = "ftp.favorites.${console.name}"

    val paths: List<String>
        get() = try {
            AppHost.settings.value(key)?.let { Json.decodeFromString<List<String>>(it) }.orEmpty()
        } catch (_: SerializationException) {
            emptyList()
        }

    fun set(path: String, isFavorite: Boolean) {
        val next = if (isFavorite) (paths + path).distinct() else paths - path
        AppHost.settings.setValue(key, if (next.isEmpty()) null else Json.encodeToString(next))
    }
}

/** The order of a list. Folders always come first. */
internal enum class FtpOrder(private val text: String) {
    Name(mark("Name")),
    Size(mark("Size")),
    Modified(mark("Modified")),
    Type(mark("Type")),
    ;

    val label: String get() = t(text)
}

internal data class FtpSorting(val order: FtpOrder = FtpOrder.Name, val isDescending: Boolean = false) {
    fun sort(entries: List<FtpEntry>): List<FtpEntry> {
        val names = compareBy(String.CASE_INSENSITIVE_ORDER, FtpEntry::name)
        val values = when (order) {
            FtpOrder.Name -> names
            FtpOrder.Size -> compareBy(FtpEntry::size)
            FtpOrder.Modified -> compareBy(FtpEntry::modified)
            FtpOrder.Type -> compareBy { FileNames.extension(it.name) }
        }
        // Some servers list an entry twice.
        return entries.distinctBy(FtpEntry::path).sortedWith(compareByDescending(FtpEntry::isFolder).then(if (isDescending) values.reversed() else values).then(names))
    }

    /** The first tap shows the largest and the newest files on top, the second one turns the order around. */
    fun next(order: FtpOrder): FtpSorting = if (order == this.order) copy(isDescending = !isDescending) else FtpSorting(order, order == FtpOrder.Size || order == FtpOrder.Modified)

    override fun toString(): String = if (isDescending) "-${order.name}" else order.name

    companion object {
        fun parse(text: String?): FtpSorting = FtpOrder.entries.firstOrNull { it.name == text?.removePrefix("-") }?.let { FtpSorting(it, text!!.startsWith('-')) } ?: FtpSorting()
    }
}

/** The open folder of the console: its entries, their order, and what the user has selected. */
internal class FtpFolder {
    private val positions = HashMap<String, Pair<Int, Int>>()
    private var sorted by mutableStateOf(emptyList<FtpEntry>())
    private var chosen by mutableStateOf(emptySet<String>())

    var path by mutableStateOf("/")
        private set
    var sorting by mutableStateOf(FtpSorting.parse(AppHost.settings.value(SORTING)))
        private set

    /** Null while the field for the filter is closed. */
    var filter by mutableStateOf<String?>(null)

    /** New, renamed and uploaded entries stand out until the user goes on. */
    var changed by mutableStateOf(emptySet<String>())
        private set

    val scroll = LazyListState()

    /** The entries that the filter leaves over. */
    val shown: List<FtpEntry> by derivedStateOf {
        val text = filter?.trim().orEmpty()
        if (text.isEmpty()) sorted else sorted.filter { it.name.contains(text, ignoreCase = true) }
    }

    /** The selected entries. The ones that the filter hides do not count, so nothing happens to files that the user does not see. */
    val selected: List<FtpEntry> by derivedStateOf { if (chosen.isEmpty()) emptyList() else shown.filter { it.path in chosen } }

    val isEmpty: Boolean get() = sorted.isEmpty()

    fun has(name: String): Boolean = sorted.any { it.name == name }

    fun isSelected(entry: FtpEntry): Boolean = entry.path in chosen

    fun toggle(entry: FtpEntry) {
        chosen = if (entry.path in chosen) chosen - entry.path else chosen + entry.path
    }

    fun selectAll() {
        chosen = shown.mapTo(HashSet()) { it.path }
    }

    fun selectNone() {
        chosen = emptySet()
    }

    /** Shows the entries of a folder. On the way up the list is where the user has left it. */
    fun show(path: String, entries: List<FtpEntry>, changed: Set<String>) {
        val old = this.path
        if (path != old) {
            positions[old] = scroll.firstVisibleItemIndex to scroll.firstVisibleItemScrollOffset
            filter = null
        }
        this.path = path
        sorted = entries
        this.changed = changed
        chosen = emptySet()
        val first = if (changed.isEmpty()) -1 else shown.indexOfFirst { it.path in changed }
        val top = scroll.firstVisibleItemIndex
        when {
            // By itself, the list would stay at the row that was the first one, and a new row above it would be out of sight.
            first >= 0 && path == old && first in top + 1 until top + scroll.layoutInfo.visibleItemsInfo.size - 2 -> scroll.requestScrollToItem(top, scroll.firstVisibleItemScrollOffset)
            first >= 0 -> scroll.requestScrollToItem(maxOf(0, first - 2))
            path == old -> Unit
            old.startsWith(if (path == "/") "/" else "$path/") -> positions[path]?.let { scroll.requestScrollToItem(it.first, it.second) } ?: scroll.requestScrollToItem(0)
            else -> scroll.requestScrollToItem(0)
        }
    }

    fun sort(order: FtpOrder) {
        sorting = sorting.next(order)
        sorted = sorting.sort(sorted)
        AppHost.settings.setValue(SORTING, sorting.toString())
        scroll.requestScrollToItem(0)
    }

    private companion object {
        const val SORTING = "ftp.sorting"
    }
}

/** Files and folders from the system picker as the content of one folder, so one upload with one progress takes all of them. */
private class PickedEntries(override val name: String, private val entries: List<StorageEntry>) : StorageFolder {
    override val modified: Long get() = 0
    override val location: String get() = name
    override val free: Long? get() = null

    override fun list(): List<StorageEntry> = entries

    override fun folder(name: String): StorageFolder = throw UnsupportedOperationException()

    override fun create(name: String): PendingFile = throw UnsupportedOperationException()

    override fun rename(name: String): StorageEntry = throw UnsupportedOperationException()

    override fun delete(): Unit = throw UnsupportedOperationException()
}

/** Copies files between this device and a console, and says what has happened. */
internal object FtpTransfers {
    /**
     * Uploads files and folders. It replaces existing files and adds to existing folders.
     * @param removed Entries of the console that have to go first.
     */
    fun upload(ftp: ConsoleFtp, items: List<StorageEntry>, folder: String, removed: List<FtpEntry>, operation: Operation): ToolResult {
        removed.forEach { delete(ftp, it, operation) }
        val single = items.singleOrNull() as? StorageFile
        if (single != null) {
            single.open().use { ftp.uploadFile(it, RemotePath.combine(folder, single.name), operation) }
            return summary(t(1, "{0} file was uploaded.", "{0} files were uploaded.", 1), 1, 0, emptyList())
        }
        val result = ftp.uploadFolder(PickedEntries(items.first().name, items), folder, operation, keepGoing = true)
        return summary(t(result.files, "{0} file was uploaded.", "{0} files were uploaded.", result.files), result.files, 0, result.failures)
    }

    /**
     * Downloads entries of one folder.
     * @param skipsComplete Keeps files of the same size.
     * @param other Another name for a single entry, null when it keeps its own.
     */
    fun download(ftp: ConsoleFtp, entries: List<FtpEntry>, target: StorageFolder, skipsComplete: Boolean, operation: Operation, other: String? = null): ToolResult {
        var files = 0
        var skipped = 0
        val failures = mutableListOf<FtpFailure>()

        fun nameFor(entry: FtpEntry): String = other ?: nameOf(entry)

        fun downloadFolder(path: String, to: StorageFolder, filter: (FtpEntry) -> Boolean = { true }) {
            val result = ftp.downloadFolder(path, to, operation, keepGoing = true, skipComplete = skipsComplete, filter = filter)
            files += result.files
            skipped += result.skipped
            failures += result.failures
        }

        fun downloadFile(entry: FtpEntry) {
            val name = nameFor(entry)
            if (skipsComplete && (target.find(name) as? StorageFile)?.size == entry.size) {
                skipped++
                return
            }
            ftp.downloadFile(entry.path, target, name, operation)
            files++
        }

        val (links, others) = entries.partition { it.isLink }
        val single = others.singleOrNull()
        when {
            others.isEmpty() -> Unit
            single != null && !single.isFolder -> downloadFile(single)
            single != null -> downloadFolder(single.path, target.folder(nameFor(single)))
            // One run for all of them, so progress and remaining time belong to the whole selection.
            else -> {
                val folder = RemotePath.folderOf(others[0].path)
                val chosen = others.mapTo(HashSet()) { it.path }
                downloadFolder(folder, target) { RemotePath.folderOf(it.path) != folder || it.path in chosen }
            }
        }
        // The copy of a folder leaves links out. This follows the ones that the user has selected.
        for (link in links) {
            try {
                if (isFolder(ftp, link, operation)) downloadFolder(link.path, target.folder(nameFor(link))) else downloadFile(link)
            } catch (error: UserException) {
                if (entries.size == 1 || !ftp.isAlive(operation)) throw error
                failures += FtpFailure(link.path, error.message.orEmpty())
                operation.log(Texts.titled(link.path, error.message.orEmpty()))
            }
        }
        val saved = entries.mapNotNull { target.find(nameFor(it)) }
        return summary(t(files, "{0} file was downloaded.", "{0} files were downloaded.", files), files, skipped, failures, saved)
    }

    /** Deletes a file or a folder with everything in it. Files behind a link stay. */
    fun delete(ftp: ConsoleFtp, entry: FtpEntry, operation: Operation) {
        operation.begin(t("Deleting {0}", entry.name))
        if (entry.isFolder && !entry.isLink) ftp.deleteFolder(entry.path, operation) else ftp.deleteFile(entry.path, operation)
    }

    /** The name that an entry gets on this device. */
    fun nameOf(entry: FtpEntry): String = FileNames.clean(entry.name, "_")

    /** Tells whether a link leads to a folder. The list of the server does not say it. */
    fun isFolder(ftp: ConsoleFtp, link: FtpEntry, operation: Operation): Boolean = try {
        ftp.list(link.path, operation)
        true
    } catch (error: UserException) {
        if (!ftp.isAlive(operation)) throw error
        false
    }

    private fun summary(done: String, files: Int, skipped: Int, failures: List<FtpFailure>, saved: List<StorageEntry> = emptyList()): ToolResult {
        val left = if (skipped == 0) null else t(skipped, "{0} complete file was skipped.", "{0} complete files were skipped.", skipped)
        val names = Texts.firstOf(failures.map { RemotePath.nameOf(it.path) })
        val failed = if (failures.isEmpty()) null else t(failures.size, "{0} file failed: {1}. The log shows the reasons.", "{0} files failed: {1}. The log shows the reasons.", failures.size, names)
        val state = if (failures.isEmpty()) ResultState.Good else if (files > 0 || skipped > 0) ResultState.Warning else ResultState.Bad
        return ToolResult(Texts.sentences(if (files == 0 && left != null) null else done, left, failed), state, saved)
    }
}
