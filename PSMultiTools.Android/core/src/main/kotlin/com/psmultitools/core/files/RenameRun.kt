package com.psmultitools.core.files

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.describe
import com.psmultitools.core.io.readAll
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.util.concurrent.CancellationException

/** A file or folder that gets another name in the same folder. */
internal class Move(val place: KnownFolder, val from: String, val to: String)

/** The rename list as it is at one moment. */
data class RenameList(
    val rows: List<RenameRow> = emptyList(),
    /** What is wrong with the pattern, or null. The rows show the names of the last pattern without mistakes then. */
    val patternError: String? = null,
) {
    /** Number of entries that a run would rename. */
    val readyCount: Int = if (patternError != null) 0 else rows.count { it.state == RenameState.Ready }

    /** The button that starts the run. */
    val buttonText: String get() = if (readyCount == 0) t("Rename") else t(readyCount, "Rename {0} entry", "Rename {0} entries", readyCount)

    fun count(filter: RenameFilter): Int = rows.count { filter.shows(it) }

    fun rowsOf(filter: RenameFilter): List<RenameRow> = rows.filter { filter.shows(it) }
}

/** What a run has done. [text] says it to the user. */
class RenameResult internal constructor(val renamed: Int, val failed: Int, val isCancelled: Boolean) {
    val isWarning: Boolean get() = isCancelled || failed > 0

    val text: String
        get() = Texts.sentences(
            if (isCancelled) t("Canceled.") else null,
            t(renamed, "{0} entry was renamed.", "{0} entries were renamed.", renamed),
            if (failed == 0) null else t(failed, "{0} entry could not be renamed. See the list.", "{0} entries could not be renamed. See the list.", failed),
        )
}

/**
 * Gives backups new names by a pattern: calculates the names, marks conflicts and renames.
 * All functions belong on a worker thread. They can be called from several threads, one works at a time.
 * @param found What [BackupFinder] has found.
 * @param titles The table with the Redump names, null without one.
 */
class RenameRun(found: List<FoundBackup>, private val titles: RedumpTitles? = RedumpTitles.current) {
    private val items = found.mapIndexed { i, backup -> RenameItem(i, backup) }
    private val list = MutableStateFlow(RenameList(items.map { it.toRow() }))
    private var pattern: String? = null
    private var isWithCompanions = true

    /** The list for the page. */
    val state: StateFlow<RenameList> = list.asStateFlow()

    /**
     * Sets the new name and the state of all entries. Nothing is renamed. Existing files are never replaced: such entries are conflicts.
     * @param withCompanions Covers and other files with the same name move along.
     */
    @Synchronized
    fun prepare(pattern: String, withCompanions: Boolean = true) {
        val problem = NamePattern.check(pattern, titles != null)
        if (problem != null) {
            this.pattern = null
            list.value = list.value.copy(patternError = problem)
            return
        }
        this.pattern = pattern
        isWithCompanions = withCompanions
        calculate()
    }

    /** Takes an entry out of the run or into it again. */
    @Synchronized
    fun choose(row: RenameRow, isIncluded: Boolean) {
        items[row.index].isIncluded = isIncluded
        calculate()
    }

    /** Chooses all entries, or none when all are chosen. */
    @Synchronized
    fun chooseAllOrNone() {
        val choosable = list.value.rows.filter { it.canChoose }.map { items[it.index] }
        val isIncluded = choosable.any { !it.isIncluded }
        choosable.forEach { it.isIncluded = isIncluded }
        calculate()
    }

    private fun calculate() {
        val pattern = pattern ?: return
        val claimed = HashMap<String, RenameItem>()
        items.forEach { calculate(it, pattern, claimed) }
        list.value = RenameList(items.map { it.toRow() })
    }

    private fun calculate(item: RenameItem, pattern: String, claimed: HashMap<String, RenameItem>) {
        item.newName = ""
        item.note = item.problem.orEmpty()
        item.state = RenameState.Skipped
        val info = item.info
        val place = item.place
        if (info == null || place == null || item.problem != null) return
        val result = NamePattern.apply(pattern, info, item.stem) { if (info.console == ConsoleId.PS3) titles?.find(info.id, item.size, info.version) else null }
        if (result.name == null) {
            item.note = result.problem.orEmpty()
            return
        }
        item.newName = result.name + item.ending
        fun keyOf(name: String) = place.pathOf(name).lowercase()
        val moves = movesOf(item, place)
        if (moves.all { it.from == it.to }) {
            item.state = RenameState.Unchanged
            claimed.putIfAbsent(keyOf(item.name), item)
            return
        }
        if (!item.isIncluded) {
            item.state = RenameState.Excluded
            return
        }
        item.state = RenameState.Ready
        for (move in moves.filter { it.from != it.to }) {
            val other = claimed[keyOf(move.to)]
            val note = when {
                other != null -> t("Same name as {0}. Fields such as {{Version}} or {{Name}} tell them apart.", other.name)
                // Only another case of the letters is the same file.
                place.find(move.to) != null && !move.from.equals(move.to, ignoreCase = true) -> t("Already exists: {0}", move.to)
                else -> continue
            }
            item.state = RenameState.Conflict
            item.note = note
        }
        if (item.state == RenameState.Ready) moves.forEach { claimed.putIfAbsent(keyOf(it.to), item) }
    }

    /**
     * Renames the entries that are ready. An error with one entry does not stop the others.
     * @param history Notes what was done. The history of the run before is only given up when something was renamed.
     * @param address What the app needs to open the searched folder again, see [RenameHistory.address].
     */
    @Synchronized
    fun run(history: RenameHistory, address: String, operation: Operation): RenameResult {
        val ready = if (list.value.patternError != null) emptyList() else items.filter { it.state == RenameState.Ready }
        for (item in items) if (item.state == RenameState.Conflict || item.state == RenameState.Skipped) operation.log(t("Not renamed: {0}: {1}", item.path, item.note))
        var renamed = 0
        var failed = 0
        var isCancelled = false
        var notes: RenameHistory.Notes? = null
        try {
            ready.forEachIndexed { i, item ->
                operation.report(i.toLong(), ready.size.toLong(), item.name)
                val before = item.path
                try {
                    val steps = rename(item, i, operation)
                    val open = notes ?: history.begin(address).also { notes = it }
                    steps.forEach { open.add(it) }
                    renamed++
                    item.state = RenameState.Done
                    operation.log("$before -> ${item.name}")
                } catch (error: CancellationException) {
                    throw error
                } catch (error: Exception) {
                    failed++
                    item.state = RenameState.Failed
                    item.note = describe(error)
                    operation.log(Texts.titled(before, item.note))
                }
            }
            operation.report(1, 1)
        } catch (_: CancellationException) {
            isCancelled = true
        } finally {
            notes?.close()
            list.value = RenameList(items.map { it.toRow() })
        }
        return RenameResult(renamed, failed, isCancelled)
    }

    /** Renames the files of one entry and returns what has to be noted for undo. */
    private fun rename(item: RenameItem, number: Int, operation: Operation): List<HistoryStep> {
        val place = item.place ?: return emptyList()
        val moves = movesOf(item, place).filter { it.from != it.to }
        val sheet = item.sheet
        var old: ByteArray? = null
        moveAll(moves, operation) {
            if (sheet == null) return@moveAll
            val file = place.find(item.newName) as? StorageFile ?: throw UserException(t("{0} does not exist.", item.newName))
            val data = file.open().use { it.readAll() }
            file.replace(RenameFiles.replaceNames(data, sheet, RenameFiles.trackNames(sheet, item.newStem)))
            old = data
        }
        item.use(moves)
        return moves.map { HistoryStep(number, place.pathOf(it.to), place.pathOf(it.from), null) } + listOfNotNull(old?.let { HistoryStep(number, place.pathOf(item.name), null, it) })
    }

    /** Everything that gets a new name together with the entry. The entry itself is the last one. */
    private fun movesOf(item: RenameItem, place: KnownFolder): List<Move> {
        val stem = item.newStem
        val moves = mutableListOf<Move>()
        fun add(name: String) = moves.add(Move(place, name, RenameFiles.newNameFor(name, item.stem, stem)))
        item.sheet?.let { sheet ->
            sheet.files.zip(RenameFiles.trackNames(sheet, stem)).forEach { (file, name) -> if (name != null) moves += Move(place, file.name, name) }
        }
        item.parts.forEach { add(it) }
        if (isWithCompanions) item.companions.forEach { add(it) }
        moves += Move(place, item.name, item.newName)
        return moves
    }

    internal companion object {
        /** Renames the files of one entry and runs a last step. When anything fails, all of them get their old names again. */
        fun moveAll(moves: List<Move>, operation: Operation, last: () -> Unit) {
            var done = 0
            try {
                for (move in moves) {
                    move.place.rename(move.from, move.to)
                    done++
                }
                last()
            } catch (error: Exception) {
                while (--done >= 0) {
                    try {
                        moves[done].place.rename(moves[done].to, moves[done].from)
                    } catch (second: Exception) {
                        operation.log(describe(second))
                    }
                }
                throw error
            }
        }
    }
}
