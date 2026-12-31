package com.psmultitools.core.io

import com.psmultitools.core.text.t
import java.io.Closeable
import java.io.File
import java.io.FileNotFoundException
import java.io.IOException
import java.text.Normalizer

/** A file or folder of the device, a USB drive or another app. */
sealed interface StorageEntry {
    val name: String

    /** Time of the last change in milliseconds since 1970, 0 when it is not known. */
    val modified: Long

    /** The place in words for the user. */
    val location: String

    /** Gives the entry another name and returns it. */
    fun rename(name: String): StorageEntry

    fun delete()
}

interface StorageFile : StorageEntry {
    val size: Long

    /** True when another app owns the file, so this app can neither change nor replace it. */
    val isLocked: Boolean get() = false

    fun open(): RandomSource

    /** Opens the file for changes in place. */
    fun edit(): RandomTarget

    /** Replaces the complete content. */
    fun replace(data: ByteArray)

    /** Sets the time of the last change, in milliseconds since 1970. Folders of other apps do not offer that. */
    fun setModified(time: Long) = Unit
}

interface StorageFolder : StorageEntry {
    fun list(): List<StorageEntry>

    /** The entry with a name in upper or lower case, null when there is none. */
    fun find(name: String): StorageEntry? = list().let { entries -> entries.firstOrNull { it.name == name } ?: entries.firstOrNull { it.name.equals(name, ignoreCase = true) } }

    /** The folder with this name. It is created when it is missing. */
    fun folder(name: String): StorageFolder

    /** A new file that gets its final name when it is complete. An existing file is only replaced at the end. */
    fun create(name: String): PendingFile

    /** Free bytes, null when the system cannot tell. */
    val free: Long?
}

/** A file in work. Without [commit] nothing is left of it. */
interface PendingFile : Closeable {
    val target: RandomTarget

    fun commit(): StorageFile
}

/** Everything below a folder, with the path from there. Folders come before their content. */
fun StorageFolder.walk(operation: Operation? = null, prefix: String = ""): Sequence<Pair<String, StorageEntry>> = sequence {
    operation?.throwIfCancelled()
    for (entry in list().sortedBy { it.name.lowercase() }) {
        val path = prefix + entry.name
        yield(path to entry)
        if (entry is StorageFolder) yieldAll(entry.walk(operation, "$path/"))
    }
}

/** The file or folder at a path such as "sce_sys/param.json", null when it does not exist. */
fun StorageFolder.at(path: String): StorageEntry? {
    var entry: StorageEntry = this
    for (part in path.split('/').filter { it.isNotEmpty() }) entry = (entry as? StorageFolder)?.find(part) ?: return null
    return entry
}

fun StorageFolder.fileAt(path: String): StorageFile? = at(path) as? StorageFile

/** A name that no entry of the folder has: "name (2).ext" when it is taken, or "Game 1.0 (2)" for a folder. */
fun StorageFolder.uniqueName(name: String, isFolder: Boolean = false): String {
    val taken = list().mapTo(HashSet()) { it.name.lowercase() }
    val (stem, extension) = if (isFolder) name to "" else FileNames.split(name)
    // Android leaves files of other apps out of the list, but finds them by their name.
    return generateSequence(1) { it + 1 }.map { if (it == 1) name else "$stem ($it)$extension" }.first { it.lowercase() !in taken && find(it) == null }
}

/** True when a file with this name belongs to another app. */
fun StorageFolder.isLocked(name: String): Boolean = (find(name) as? StorageFile)?.isLocked == true

/** Stops with a clear message when the app cannot write a file with this name. Long jobs ask at their start, not at the end. */
fun StorageFolder.requireUnlocked(name: String) {
    if (isLocked(name)) throw lockedError(name)
}

private fun lockedError(name: String) =
    UserException(t("{0} belongs to another app or to an earlier installation of this one, so the app cannot replace it. Use another name, or delete the file first.", name))

/** Writes a small file in one step. */
fun StorageFolder.write(name: String, data: ByteArray): StorageFile = create(name).use { file ->
    file.target.write(0, data)
    file.commit()
}

/** Writes a file with a stream and removes the partial file on errors. */
fun StorageFolder.write(name: String, block: (TargetStream) -> Unit): StorageFile = create(name).use { file ->
    TargetStream(file.target).use(block)
    file.commit()
}

/** Stops with a clear message when the folder has not enough space. */
fun StorageFolder.requireSpace(bytes: Long) {
    val free = free ?: return
    if (free < bytes) throw UserException(t("Not enough space in {0}. Needed: {1}, free: {2}.", location, ByteSize.format(bytes), ByteSize.format(free)))
}

/** File name rules that work on every system, also on the drives of the consoles. */
object FileNames {
    private const val FORBIDDEN = "<>:\"/\\|?*"

    /** Removes everything that is not allowed in a file name. */
    fun clean(name: String, fallback: String = "file"): String {
        val text = StringBuilder(name.length)
        for (c in Normalizer.normalize(name, Normalizer.Form.NFC)) {
            // Marks for the reading direction come from Arabic and Persian texts. They are invisible and must not get into a name.
            if (c < ' ' || c in '\u2066'..'\u2069' || c == '\u200E' || c == '\u200F') continue
            text.append(if (c in FORBIDDEN) (if (c in ":/\\") '-' else '_') else c)
        }
        val clean = text.toString().trim().trimEnd('.', ' ')
        if (clean.isEmpty()) return fallback
        if (clean.length <= 200) return clean
        val (stem, extension) = split(clean)
        return stem.take(180) + extension.take(20)
    }

    /** "game.pkg" becomes "game" and ".pkg". */
    fun split(name: String): Pair<String, String> {
        val dot = name.lastIndexOf('.')
        return if (dot <= 0) name to "" else name.substring(0, dot) to name.substring(dot)
    }

    fun stem(name: String): String = split(name).first

    /** Extension with point in lower case, "" when there is none. */
    fun extension(name: String): String = split(name).second.lowercase()

    /** The parts of a path that comes from a package, archive or server. Paths that would leave the target folder are refused. */
    fun partsInside(relative: String): List<String> {
        val parts = relative.replace('\\', '/').split('/').filter { it.isNotEmpty() }
        if (parts.any { it == "." || it == ".." }) throw UserException(t("The entry \"{0}\" points outside of the target folder.", relative))
        return parts.map { clean(it, "_") }
    }

    /**
     * The paths in the same order, each of them only once. Two files of a console can get the same name on this device, for example "a" and "a ".
     * Then the second one becomes "a (2)".
     */
    fun distinct(paths: List<String>): List<String> {
        val used = HashSet<String>()
        return paths.map { path ->
            val (stem, extension) = split(path.substringAfterLast('/'))
            val folder = path.substring(0, path.lastIndexOf('/') + 1)
            generateSequence(1) { it + 1 }.map { if (it == 1) path else "$folder$stem ($it)$extension" }.first { used.add(it.lowercase()) }
        }
    }
}

/** Creates files at relative paths below a folder. It remembers the folders, because looking them up again and again is slow on Android. */
class FolderWriter(private val root: StorageFolder) {
    private val folders = HashMap<String, StorageFolder>()

    fun folder(path: String): StorageFolder {
        var folder = root
        var key = ""
        for (part in FileNames.partsInside(path)) {
            key += "/$part"
            val parent = folder
            folder = folders.getOrPut(key) { parent.folder(part) }
        }
        return folder
    }

    fun create(path: String): PendingFile {
        val parts = FileNames.partsInside(path).ifEmpty { throw UserException(t("The entry \"{0}\" points outside of the target folder.", path)) }
        return folder(parts.dropLast(1).joinToString("/")).create(parts.last())
    }

    fun write(path: String, data: ByteArray): StorageFile = create(path).use { file ->
        file.target.write(0, data)
        file.commit()
    }

    fun write(path: String, block: (TargetStream) -> Unit): StorageFile = create(path).use { file ->
        TargetStream(file.target).use(block)
        file.commit()
    }
}

/** How the user sees paths. The app leaves out the long beginning that all paths of the internal storage have. */
@Volatile
var shownPath: (File) -> String = { it.path }

/** A file on a drive with a normal path. */
class DiskFile(val file: File) : StorageFile {
    override val name: String get() = file.name
    override val size: Long get() = file.length()
    override val isLocked: Boolean get() = file.exists() && !file.canWrite()
    override val modified: Long get() = file.lastModified()
    override val location: String get() = shownPath(file)

    override fun open(): RandomSource {
        if (!file.isFile) throw FileNotFoundException(file.path)
        return FileTarget(file)
    }

    override fun edit(): RandomTarget = FileTarget(file, writable = true)

    override fun replace(data: ByteArray) {
        DiskFolder(file.absoluteFile.parentFile!!).write(file.name, data)
    }

    override fun setModified(time: Long) {
        file.setLastModified(time)
    }

    override fun rename(name: String): StorageFile = DiskFile(renamed(file, name))

    override fun delete() {
        if (!file.delete() && file.exists()) throw IOException(t("{0} could not be deleted.", file.name))
    }

    override fun equals(other: Any?): Boolean = other is DiskFile && other.file == file

    override fun hashCode(): Int = file.hashCode()
}

/** A folder on a drive with a normal path. */
class DiskFolder(val file: File) : StorageFolder {
    override val name: String get() = file.name
    override val modified: Long get() = file.lastModified()
    override val location: String get() = shownPath(file)
    override val free: Long? get() = generateSequence(file.absoluteFile) { it.parentFile }.firstOrNull { it.exists() }?.usableSpace?.takeIf { it > 0 }

    override fun list(): List<StorageEntry> = file.listFiles().orEmpty().map { if (it.isDirectory) DiskFolder(it) else DiskFile(it) }

    override fun find(name: String): StorageEntry? {
        val exact = File(file, name)
        return if (exact.isDirectory) DiskFolder(exact) else if (exact.isFile) DiskFile(exact) else super.find(name)
    }

    override fun folder(name: String): StorageFolder {
        val folder = File(file, name)
        if (!folder.isDirectory && !folder.mkdirs() && !folder.isDirectory) throw UserException(t("The folder {0} could not be created.", shownPath(folder)))
        return DiskFolder(folder)
    }

    override fun create(name: String): PendingFile {
        if (!file.isDirectory && !file.mkdirs() && !file.isDirectory) throw UserException(t("The folder {0} could not be created.", shownPath(file)))
        val target = File(file, name)
        val exists = target.exists()
        // A long job would only notice it at its end.
        if (exists && !target.canWrite()) throw lockedError(name)
        return DiskPendingFile(target, exists)
    }

    override fun rename(name: String): StorageFolder = DiskFolder(renamed(file, name))

    override fun delete() {
        if (!file.deleteRecursively()) throw IOException(t("{0} could not be deleted.", file.name))
    }

    override fun equals(other: Any?): Boolean = other is DiskFolder && other.file == file

    override fun hashCode(): Int = file.hashCode()
}

private fun renamed(file: File, name: String): File {
    val target = File(file.absoluteFile.parentFile, name)
    // Drives of consoles do not tell upper and lower case apart, so a change of the case needs a step in between.
    if (target.exists() && !file.name.equals(name, ignoreCase = true)) throw UserException(t("{0} already exists.", name))
    if (!file.renameTo(target)) throw UserException(t("{0} could not be renamed.", file.name))
    return target
}

/** @param replaces The folder already has a file with this name. It stays as it is until the new one is complete. */
private class DiskPendingFile(private val final: File, private val replaces: Boolean) : PendingFile {
    // Android shows files with a leading point only to file managers that ask for them.
    private val temporary = File(final.absoluteFile.parentFile, ".${final.name}.${System.nanoTime().toString(36)}.part")
    private var isDone = false

    override val target = SmallFirstTarget(temporary)

    override fun commit(): StorageFile {
        if (replaces || !saveAtOnce()) {
            target.saveToFile()
            target.close()
            if (!temporary.renameTo(final)) {
                final.delete()
                if (!temporary.renameTo(final)) throw UserException(t("The app could not save {0}.", final.name))
            }
        }
        isDone = true
        return DiskFile(final)
    }

    private fun saveAtOnce(): Boolean = try {
        target.saveTo(final)
    } catch (error: IOException) {
        final.delete()
        throw error
    }

    override fun close() {
        if (isDone) return
        isDone = true
        quietly { target.close() }
        temporary.delete()
    }
}
