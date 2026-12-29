package com.psmultitools.core.files

import com.psmultitools.core.io.JsonText
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomTarget
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.at
import com.psmultitools.core.io.describe
import com.psmultitools.core.io.long
import com.psmultitools.core.io.readAll
import com.psmultitools.core.io.text
import com.psmultitools.core.io.write
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import java.io.Closeable
import java.util.Base64
import java.util.concurrent.CancellationException

/** What an undo has done. [text] says it to the user, [problems] name the entries that keep their new names. */
class UndoResult internal constructor(val undone: Int, val problems: List<String>, val isCancelled: Boolean) {
    val isWarning: Boolean get() = isCancelled || problems.isNotEmpty()

    val text: String
        get() = Texts.sentences(
            if (isCancelled) t("Canceled.") else null,
            t(undone, "{0} entry has its old name again.", "{0} entries have their old names again.", undone),
            if (problems.isEmpty()) null else t(problems.size, "{0} entry could not be changed. See the log.", "{0} entries could not be changed. See the log.", problems.size),
        )
}

/** One step of a run: a new name, or the old content of a CUE sheet that was changed. */
internal class HistoryStep(
    /** Number of the entry in the run. An entry can have several files. */
    val entry: Int,
    /** Present path below the chosen folder. */
    val to: String,
    /** Old path, null for a changed content. */
    val from: String?,
    /** Old content of the file. */
    val content: ByteArray?,
)

/**
 * Notes every rename of the last run in a file, so it can be undone, also after a restart of the app.
 * All paths begin in the folder that the user had chosen, because Android gives an app no other way to a file.
 * @param folder A folder of the app itself.
 */
class RenameHistory(private val folder: StorageFolder) {
    /** Number of renamed entries that can be undone. Reads the file. */
    val count: Int get() = readSteps().distinctBy { it.entry }.size

    /** What the app needs to open the folder of the last run again, for example its address. "" without a run. */
    val address: String get() = readLines().firstOrNull()?.let { JsonText.objectOf(it) }?.text(ADDRESS).orEmpty()

    /**
     * Gives everything its old name again. Entries that cannot be undone, for example because the old name is taken, stay in the history.
     * @param root The folder of the last run, see [address].
     */
    fun undo(root: StorageFolder, operation: Operation): UndoResult {
        // The last entry comes first, because it may have got a name that an earlier one gave up.
        val entries = readSteps().groupBy { it.entry }.values.reversed()
        val folders = HashMap<String, KnownFolder>()
        val problems = mutableListOf<String>()
        val kept = mutableListOf<List<HistoryStep>>()
        val oldAddress = address
        var next = 0
        try {
            while (next < entries.size) {
                val name = entries[next].last().to
                operation.report(next.toLong(), entries.size.toLong(), nameOf(name))
                try {
                    undoEntry(entries[next], operation) { path -> folders[path] ?: open(root, path).also { folders[path] = it } }
                } catch (error: CancellationException) {
                    throw error
                } catch (error: Exception) {
                    problems += Texts.titled(name, describe(error))
                    operation.log(problems.last())
                    kept += entries[next]
                }
                next++
            }
            operation.report(1, 1)
        } catch (_: CancellationException) {
            // The other entries can still be undone.
        } finally {
            kept += entries.drop(next)
            if (kept.isEmpty()) folder.find(FILE_NAME)?.delete() else folder.write(FILE_NAME, (listOf(headerOf(oldAddress)) + kept.reversed().flatten().map { lineOf(it) }).joinToString("").toByteArray())
        }
        return UndoResult(next - problems.size, problems, next < entries.size)
    }

    private fun undoEntry(steps: List<HistoryStep>, operation: Operation, folderAt: (String) -> KnownFolder) {
        val moves = steps.filter { it.from != null }.map { Move(folderAt(folderOf(it.to)), nameOf(it.to), nameOf(it.from.orEmpty())) }.reversed()
        val changed = steps.firstOrNull { it.content != null }
        RenameRun.moveAll(moves, operation) {
            val content = changed?.content ?: return@moveAll
            // The changed file has its old name when its old content is written.
            val place = folderAt(folderOf(changed.to))
            val name = nameOf(changed.to)
            val old = moves.firstOrNull { it.place === place && it.from == name }?.to ?: name
            (place.find(old) as? StorageFile ?: throw UserException(t("{0} does not exist.", old))).replace(content)
        }
        moves.forEach { operation.log("${it.place.pathOf(it.from)} -> ${it.to}") }
    }

    private fun open(root: StorageFolder, path: String): KnownFolder {
        val found = root.at(path) as? StorageFolder ?: throw UserException(t("The folder {0} does not exist.", path))
        return KnownFolder(found, path, found.list())
    }

    /** Starts a new history. The old one is replaced. */
    internal fun begin(address: String): Notes = Notes(folder.write(FILE_NAME, headerOf(address).toByteArray()).edit())

    /** The open history of a run. Every step is on the drive at once, so nothing is lost when the system ends the app in the middle of a run. */
    internal class Notes(private val file: RandomTarget) : Closeable {
        private var end = file.size

        fun add(step: HistoryStep) {
            val line = lineOf(step).toByteArray()
            file.write(end, line)
            end += line.size
        }

        override fun close() = file.close()
    }

    private fun readLines(): List<String> {
        val file = folder.find(FILE_NAME) as? StorageFile ?: return emptyList()
        return file.open().use { it.readAll() }.toString(Charsets.UTF_8).split('\n').filter { it.isNotEmpty() }
    }

    private fun readSteps(): List<HistoryStep> {
        val steps = mutableListOf<HistoryStep>()
        for (line in readLines().drop(1)) {
            // The last line is incomplete when the app was closed in the middle of a run.
            val values = JsonText.objectOf(line) ?: break
            val content = try {
                values[CONTENT]?.let { Base64.getDecoder().decode(values.text(CONTENT)) }
            } catch (_: IllegalArgumentException) {
                break
            }
            steps += HistoryStep(values.long(ENTRY)?.toInt() ?: break, values.text(TO).ifEmpty { null } ?: break, values.text(FROM).ifEmpty { null }, content)
        }
        return steps
    }

    companion object {
        private const val FILE_NAME = "rename-history.jsonl"
        private const val ADDRESS = "address"
        private const val ENTRY = "entry"
        private const val TO = "to"
        private const val FROM = "from"
        private const val CONTENT = "content"

        /** The button that undoes the last run. */
        fun buttonText(count: Int): String = if (count > 0) t("Undo last run ({0})", count) else t("Undo last run")

        private fun nameOf(path: String): String = path.substringAfterLast('/')

        private fun folderOf(path: String): String = path.substringBeforeLast('/', "")

        private fun headerOf(address: String): String = buildJsonObject { put(ADDRESS, JsonPrimitive(address)) }.toString() + "\n"

        private fun lineOf(step: HistoryStep): String = buildJsonObject {
            put(ENTRY, JsonPrimitive(step.entry))
            put(TO, JsonPrimitive(step.to))
            if (step.from != null) put(FROM, JsonPrimitive(step.from))
            if (step.content != null) put(CONTENT, JsonPrimitive(Base64.getEncoder().encodeToString(step.content)))
        }.toString() + "\n"
    }
}
