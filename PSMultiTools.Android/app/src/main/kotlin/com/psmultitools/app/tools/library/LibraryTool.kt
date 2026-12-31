package com.psmultitools.app.tools.library

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.net.toUri
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.JobKind
import com.psmultitools.app.jobs.ResultState
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.settings.LibraryFolder
import com.psmultitools.app.storage.Documents
import com.psmultitools.app.storage.FileActions
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.tools.ToolGroup
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.describe
import com.psmultitools.core.library.CoverCache
import com.psmultitools.core.library.FoundIds
import com.psmultitools.core.library.LibraryCovers
import com.psmultitools.core.library.LibraryEntry
import com.psmultitools.core.library.LibraryFilter
import com.psmultitools.core.library.LibraryList
import com.psmultitools.core.library.LibraryOrder
import com.psmultitools.core.library.LibraryScanner
import com.psmultitools.core.library.PsxDataCenter
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.util.concurrent.CancellationException
import java.util.concurrent.ConcurrentLinkedQueue

const val LIBRARY = "library"
private const val ORDER = "library.order"

internal fun libraryTools(): List<ToolInfo> = listOf(
    ToolInfo(
        LIBRARY,
        mark("Library"),
        mark("Shows the games, packages and disc images in your folders with covers and details."),
        { AppIcons.LayoutGrid },
        ToolGroup.Files,
        listOf(ConsoleId.PS1, ConsoleId.PS2, ConsoleId.PS3, ConsoleId.PS4, ConsoleId.PS5, ConsoleId.PSP, ConsoleId.Vita),
        "games backups covers collection iso pkg folders",
        create = ::LibraryTool,
    ),
)

/** The backups of all consoles in the folders that the user has chosen. */
class LibraryTool(info: ToolInfo) : Tool(info) {
    /** Something that was found, and the folders of the list that contain it. A folder can be a part of another one. */
    private class Item<T>(val folders: Set<String>, val value: T)

    /** What the page says about a file or folder that cannot be read. */
    internal class Skipped(val path: String, val reason: String)

    /** What the page shows. */
    internal class Shown(val consoles: List<Pair<ConsoleId, Int>>, val total: Int, val filters: List<LibraryFilter>, val entries: List<LibraryEntry>)

    private val scanner = LibraryScanner(FoundIds(DiskFolder(File(AppHost.context.filesDir, "library").apply { mkdirs() })))
    internal val covers = CoverLoader(LibraryCovers(scanner, CoverCache(cacheOf("covers"))) { AppHost.settings.current.loadsCovers })
    private val dataCenter = PsxDataCenter(cacheOf("games"))

    internal val folders: List<LibraryFolder> get() = AppHost.settings.current.libraryFolders

    private var items = LinkedHashMap<String, Item<LibraryEntry>>()
    private val problems = LinkedHashMap<String, Item<Skipped>>()

    internal var shown by mutableStateOf(Shown(emptyList(), 0, emptyList(), emptyList()))
        private set
    internal var skipped by mutableStateOf<List<Skipped>>(emptyList())
        private set
    internal var console by mutableStateOf<ConsoleId?>(null)
        private set
    internal var filter by mutableStateOf(LibraryList.ALL)
        private set
    internal var search by mutableStateOf("")
        private set
    internal var order by mutableStateOf(LibraryOrder.entries.firstOrNull { it.name == AppHost.settings.value(ORDER) } ?: LibraryOrder.Title)
        private set
    internal var selected by mutableStateOf<LibraryEntry?>(null)
        private set

    /** Only the newest calculation is shown. */
    private var calculation = 0
    private var hasRead = false

    /** Another tool may have changed files of the library. */
    private var isOld = false
    private var details: Operation? = null

    override fun onShown() {
        if (isBusy || (hasRead && !isOld)) return
        if (folders.isNotEmpty()) readAgain()
    }

    /** Shows the backups of one console. */
    fun show(console: ConsoleId?) {
        this.console = console
        filter = LibraryList.ALL
        refresh()
    }

    internal fun choose(filter: String) {
        this.filter = filter
        refresh()
    }

    internal fun find(text: String) {
        search = text
        refresh()
    }

    internal fun sort(order: LibraryOrder) {
        this.order = order
        AppHost.settings.setValue(ORDER, order.name)
        refresh()
    }

    // Folders

    internal fun addFolder() = launch {
        val folder = AppHost.pickers.folder() ?: return@launch
        val address = Documents.addressOf(folder)?.toString() ?: return@launch
        if (isBusy || folders.any { it.address == address }) return@launch
        val added = LibraryFolder(address, folder.location)
        AppHost.settings.update { it.copy(libraryFolders = it.libraryFolders + added) }
        hasRead = true
        read(listOf(added), replaces = false)
    }

    internal fun removeFolder(folder: LibraryFolder) {
        AppHost.settings.update { it.copy(libraryFolders = it.libraryFolders - folder) }
        items.leave(folder.address)
        problems.leave(folder.address)
        if (selected?.let { Documents.keyOf(it.entry) in items } == false) select(null)
        refresh()
    }

    private fun <T> MutableMap<String, Item<T>>.add(key: String, folders: Set<String>, value: T) {
        this[key] = Item(this[key]?.folders.orEmpty() + folders, value)
    }

    private fun <T> MutableMap<String, Item<T>>.leave(folder: String) {
        values.removeAll { it.folders == setOf(folder) }
        entries.forEach { if (folder in it.value.folders) it.setValue(Item(it.value.folders - folder, it.value.value)) }
    }

    internal fun readAgain() {
        hasRead = true
        isOld = false
        covers.reset()
        launch { read(folders, replaces = true) }
    }

    /**
     * Reads folders.
     * @param replaces What was found before stays visible until everything is read again. New entries are added at once.
     */
    private suspend fun read(chosen: List<LibraryFolder>, replaces: Boolean) {
        AppHost.dataFiles.awaitLoaded()
        if (isBusy) return
        val found = ConcurrentLinkedQueue<Item<LibraryEntry>>()
        val unreadable = ConcurrentLinkedQueue<Pair<String, Item<Skipped>>>()
        val isLive = !replaces || items.isEmpty()
        val next = if (isLive) items else LinkedHashMap()
        if (replaces) {
            problems.clear()
            skipped = emptyList()
        }

        fun take() {
            if (unreadable.isNotEmpty()) {
                while (true) unreadable.poll()?.let { (key, item) -> problems.add(key, item.folders, item.value) } ?: break
                skipped = problems.values.map { it.value }
            }
            if (found.isEmpty()) return
            while (true) found.poll()?.let { next.add(Documents.keyOf(it.value.entry), it.folders, it.value) } ?: break
            if (isLive) refresh()
        }

        val isComplete = coroutineScope {
            val collector = this@coroutineScope.launch {
                while (true) {
                    delay(300)
                    take()
                }
            }
            val end = load(t("Reading folders")) { operation ->
                chosen.forEachIndexed { i, place ->
                    val part = operation.part(i.toDouble() / chosen.size, (i + 1.0) / chosen.size)
                    val origin = setOf(place.address)
                    try {
                        val folder = Documents.folder(AppHost.context, place.address.toUri())
                        scanner.scan(folder, ConsoleId.entries.toSet(), part, { found += Item(origin, it) }) { unreadable += Documents.keyOf(it.entry) to Item(origin, Skipped(it.path, it.reason)) }
                    } catch (error: CancellationException) {
                        throw error
                    } catch (error: Exception) {
                        // One folder that is gone must not stop the others.
                        unreadable += place.address to Item(origin, Skipped(place.name, describe(error)))
                    }
                }
                true
            }
            collector.cancel()
            end != null
        }
        take()
        // Stopping is no news for the user. An error is.
        if (!isComplete && job?.operation?.isCancelled == true) result = null
        if (!isLive && isComplete) {
            items = next
            // The open details follow the backup, or close when it is gone.
            selected?.let { select(items[Documents.keyOf(it.entry)]?.value) }
        }
        refresh()
    }

    /** Calculates what the page shows. Sorting a large library takes too long for the main thread. */
    private fun refresh() {
        skipped = problems.values.map { it.value }
        val number = ++calculation
        val all = items.values.map { it.value }
        val console = console
        val filter = filter
        val search = search
        val order = order
        launch {
            val next = withContext(Dispatchers.Default) {
                val consoles = all.groupingBy { it.console }.eachCount().toList().sortedBy { it.first }
                val list = LibraryList(if (console == null) all else all.filter { it.console == console })
                Shown(consoles, all.size, list.filters, list.find(filter, search, order))
            }
            if (number == calculation) shown = next
        }
    }

    // One backup

    internal fun select(entry: LibraryEntry?) {
        details?.cancel()
        selected = entry
        if (entry == null) return
        val operation = Operation()
        details = operation
        launch { complete(entry, operation) }
    }

    /** Finds out what takes too long for the list: the size of a folder and what the internet knows about a game. */
    private suspend fun complete(entry: LibraryEntry, operation: Operation) {
        val asksInternet = AppHost.settings.current.loadsCovers && entry.id.isNotEmpty() && entry.data == null && (entry.console == ConsoleId.PS1 || entry.console == ConsoleId.PS2)
        if (!asksInternet && !(entry.isFolder && entry.size == 0L)) return
        val next = withContext(Dispatchers.IO) {
            try {
                if (asksInternet) dataCenter.describe(entry, operation) else scanner.measure(entry, operation)
            } catch (_: Exception) {
                // The details without this value are still right. A cancelled search ends here, too.
                null
            }
        }
        if (next != null && next !== entry && !operation.isCancelled) replace(entry, next)
    }

    private fun replace(entry: LibraryEntry, next: LibraryEntry) {
        val key = Documents.keyOf(entry.entry)
        val item = items[key] ?: return
        items[key] = Item(item.folders, next)
        if (selected === entry) selected = next
        refresh()
    }

    /** The other tools that can do something with a backup. */
    internal fun toolsFor(entry: LibraryEntry): List<ToolInfo> = AppHost.tools.accepting(entry.kind)

    internal fun open(tool: ToolInfo, entry: LibraryEntry) {
        select(null)
        isOld = true
        AppHost.openTool(tool.id, entry.files.ifEmpty { listOf(entry.entry) })
    }

    /** Reads the complete image, because some discs have no ID at the usual place. */
    internal fun searchId(entry: LibraryEntry) {
        select(null)
        launch {
            val next = load(t("Search for the ID of {0}", entry.title), JobKind.Work) { scanner.searchId(entry, it) } ?: return@launch
            replace(entry, next)
            result = ToolResult(t("{0} has the ID {1}.", entry.entry.name, next.id), ResultState.Good)
        }
    }

    internal fun showWebPage(entry: LibraryEntry) = launch {
        val page = withContext(Dispatchers.IO) {
            try {
                dataCenter.findPage(entry.console, entry.id, entry.title)
            } catch (_: Exception) {
                null
            }
        }
        if (page == null) AppHost.toast(t("psxdatacenter.com has no page for {0}.", entry.id)) else FileActions.browse(page)
    }

    @Composable
    override fun Page() = LibraryPage(this)

    private fun cacheOf(name: String) = DiskFolder(File(AppHost.context.cacheDir, name).apply { mkdirs() })
}
