package com.psmultitools.core.ps5

import com.psmultitools.core.io.ExactJson
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.FolderWriter
import com.psmultitools.core.io.JsonText
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.fileAt
import com.psmultitools.core.io.list
import com.psmultitools.core.io.readAll
import com.psmultitools.core.io.text
import com.psmultitools.core.io.uniqueName
import com.psmultitools.core.io.write
import com.psmultitools.core.net.ConsoleFtp
import com.psmultitools.core.text.Dates
import com.psmultitools.core.text.t
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.io.File
import java.io.IOException
import java.time.DateTimeException
import java.time.LocalDateTime
import java.time.OffsetDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

/** One saved file of a console. [name] is the path below the folder of the backup with "/". Databases are checked and merged with their journal before they go back. */
data class BackupFile(val name: String, val remotePath: String, val isDatabase: Boolean = false)

/** Original files of a console, saved in a dated folder before a tool changes them. The folders are kept until the user deletes them. */
class ConsoleBackup internal constructor(
    val folder: StorageFolder,
    internal val cache: File,
    val host: String,
    /** The tool that made the backup, for example "ps5.notifications". */
    val tool: String,
    /** What the tool was about to do. */
    val reason: String,
    val date: LocalDateTime,
    saved: List<BackupFile> = emptyList(),
) {
    var files: List<BackupFile> = saved
        private set

    val title: String get() = "${Dates.dateTime(date)}, $reason"

    /** Name for a list with the backups of several consoles. */
    val label: String get() = "$title ($host)"

    /** The saved file, or null when it was deleted. */
    fun find(name: String): StorageFile? = folder.fileAt(FileNames.partsInside(name).joinToString("/"))

    /** Saves a small file, for example a param.json. */
    fun add(name: String, remotePath: String, data: ByteArray) {
        FolderWriter(folder).write(name, data)
        register(name, remotePath, isDatabase = false)
    }

    /** Notes a file that is in the folder already. */
    internal fun register(name: String, remotePath: String, isDatabase: Boolean) {
        files = files.filter { it.name != name } + BackupFile(name, remotePath, isDatabase)
        folder.write(LIST_NAME, ExactJson.write(toJson(), "  ").toByteArray())
    }

    /** Where a file of the backup is, for messages. */
    fun placeOf(name: String): String = "${folder.location}/$name"

    /** Writes all files back to the console. */
    fun restore(ftp: ConsoleFtp, operation: Operation) {
        files.firstOrNull { find(it.name) == null }?.let { throw UserException(t("The backup is incomplete: {0} is missing.", placeOf(it.name))) }
        for (file in files) {
            operation.throwIfCancelled()
            if (file.isDatabase) {
                ConsoleDatabase.fromBackup(this, file).use { it.upload(ftp, operation) }
                continue
            }
            operation.begin(t("Writing {0}", file.remotePath))
            ftp.write(file.remotePath, find(file.name)!!.open().use { it.readAll() }, operation)
            operation.log(t("{0} was restored.", file.remotePath))
        }
    }

    private fun toJson() = JsonObject(
        linkedMapOf(
            "host" to JsonPrimitive(host),
            "tool" to JsonPrimitive(tool),
            "reason" to JsonPrimitive(reason),
            "date" to JsonPrimitive(date.atZone(ZoneId.systemDefault()).format(DateTimeFormatter.ISO_OFFSET_DATE_TIME)),
            "files" to JsonArray(files.map { JsonObject(linkedMapOf("name" to JsonPrimitive(it.name), "remotePath" to JsonPrimitive(it.remotePath), "isDatabase" to JsonPrimitive(it.isDatabase))) }),
        ),
    )

    internal companion object {
        const val LIST_NAME = "backup.json"
        private const val MAX_LIST = 1 shl 20

        /** Reads the list of a folder. Null when it is not a backup or damaged. */
        fun read(folder: StorageFolder, cache: File): ConsoleBackup? {
            val data = folder.fileAt(LIST_NAME)?.takeIf { it.size <= MAX_LIST }?.open()?.use { it.readAll(MAX_LIST) } ?: return null
            val root = JsonText.objectOf(String(data, Charsets.UTF_8)) ?: return null
            val files = root.list("files").mapNotNull { entry ->
                (entry as? JsonObject)?.let { BackupFile(it.text("name"), it.text("remotePath"), it.text("isDatabase") == "true") }?.takeIf { it.name.isNotEmpty() && it.remotePath.isNotEmpty() }
            }
            return ConsoleBackup(folder, cache, root.text("host"), root.text("tool"), root.text("reason"), dateOf(root.text("date")) ?: return null, files)
        }

        private fun dateOf(text: String): LocalDateTime? = try {
            OffsetDateTime.parse(text).atZoneSameInstant(ZoneId.systemDefault()).toLocalDateTime()
        } catch (_: DateTimeException) {
            try {
                LocalDateTime.parse(text)
            } catch (_: DateTimeException) {
                null
            }
        }
    }
}

/**
 * All backups of the app. They have the same form as those of the desktop program: "PS5 192.168.1.20/2026-02-03 04-05-06/backup.json".
 * @property cache Folder for databases while they are changed.
 * @param root Gives the folder for the backups. It has to stay when the user clears the cache. With false a missing folder is not created, the answer is null then.
 */
class ConsoleBackups(val cache: File, private val root: (isNeeded: Boolean) -> StorageFolder?) {
    constructor(root: StorageFolder, cache: File) : this(cache, { root })

    /** Creates a new, empty backup. */
    fun create(host: String, tool: String, reason: String): ConsoleBackup {
        val now = LocalDateTime.now()
        val parent = root(true)!!.folder("PS5 " + FileNames.clean(host, "console"))
        val folder = parent.folder(parent.uniqueName(now.format(DateTimeFormatter.ofPattern("yyyy-MM-dd HH-mm-ss", Locale.ROOT))))
        return ConsoleBackup(folder, cache, host, tool, reason, now)
    }

    /** All backups of a tool, newest first. */
    fun list(tool: String): List<ConsoleBackup> = all().filter { it.tool == tool && it.files.isNotEmpty() }.sortedByDescending { it.date }

    private fun all(): List<ConsoleBackup> {
        val folder = try {
            root(false) ?: return emptyList()
        } catch (_: UserException) {
            return emptyList()
        }
        return foldersIn(folder).flatMap { foldersIn(it) }.mapNotNull {
            try {
                ConsoleBackup.read(it, cache)
            } catch (_: IOException) {
                null
            }
        }
    }

    private fun foldersIn(folder: StorageFolder): List<StorageFolder> = try {
        folder.list()
    } catch (_: IOException) {
        emptyList<StorageEntry>()
    }.filterIsInstance<StorageFolder>()

    companion object {
        /** Explanation below a list of backups. */
        fun helpFor(backups: List<ConsoleBackup>): String = if (backups.isEmpty()) t("There is no backup yet. One is made before every change.") else t("The original files from before the change.")
    }
}

/** What a change on the console has done, in words for the user, and the original files from before. */
class BackedUpChange(val message: String, val backup: ConsoleBackup)
