package com.psmultitools.core.ps5

import com.psmultitools.core.io.ExactJson
import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.SqlDatabase
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.asInputStream
import com.psmultitools.core.io.asText
import com.psmultitools.core.io.readAll
import com.psmultitools.core.io.uniqueName
import com.psmultitools.core.io.write
import com.psmultitools.core.net.ConsoleFtp
import com.psmultitools.core.net.FtpAddress
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.io.File
import java.time.LocalDateTime
import java.time.format.DateTimeFormatter
import java.util.Locale

/** Which files the update blocker changes. */
enum class BlockedFile(val fileName: String) {
    AppInfo("appinfo.db"),
    App("app.db"),
    Param("param.json"),
}

/**
 * Stops the PS5 from asking for updates of an app: the console gets a very high version number and an address that leads nowhere.
 * The values are in appinfo.db, app.db and the param.json of the app.
 */
object UpdateBlocker {
    /** Backups are stored under the name of the tool. */
    const val TOOL_ID = "ps5.app-database"

    const val VERSION = "99.999.999"
    const val ADDRESS = "http://127.0.0.2"
    const val YOUTUBE_ID = "PPSA01650"
    const val APP_INFO_PATH = "/system_data/priv/mms/appinfo.db"
    const val APP_PATH = "/system_data/priv/mms/app.db"
    private const val VERSION_KEY = "CONTENT_VERSION"
    private const val ADDRESS_KEY = "VERSION_FILE_URI"
    private const val BLOCK_SIZE = 1 shl 18
    private val newValues = listOf(VERSION_KEY to VERSION, ADDRESS_KEY to ADDRESS)
    private val titleId = Regex("^[A-Z]{4}[0-9]{5}$")

    /** Title IDs have four letters and five digits. */
    fun isTitleId(text: String): Boolean = titleId.matches(text)

    /** What is wrong with a title ID that the user has typed, null when it is fine. */
    fun checkTitleId(text: String): String? = if (isTitleId(text.trim().uppercase(Locale.ROOT))) null else t("A title ID has four letters and five digits, for example PPSA01650.")

    /** The two places of the param.json of an app on the console. */
    fun paramPaths(titleId: String): List<String> = listOf("/user/appmeta/$titleId/param.json", "/system_data/priv/appmeta/$titleId/param.json")

    /** What the user has to know before the databases of the console are changed. */
    val warning: String
        get() = Texts.sentences(
            t("Back up your saved games on the PS5 first: if a database is damaged, the console can delete installed packages and saved games."),
            t("Then close the app, wait until running installations are finished, open the Settings and stay there until the PS5 is restarted."),
        )

    /** Question before the change. */
    fun blockQuestion(titleId: String, host: String): String = Texts.sentences(t("Updates for {0} will be blocked on the PS5 at {1}.", titleId, host), settingsQuestion)

    /** Question before the originals go back. */
    fun restoreQuestion(backup: ConsoleBackup, host: String): String = Texts.sentences(
        t("The files from the backup \"{0}\" will be written to the PS5 at {1}. Changes that the console has made since then will be lost.", backup.title, host), settingsQuestion,
    )

    internal val settingsQuestion: String get() = t("Are the Settings open on the PS5 now?")

    internal val restartText: String get() = t("Restart the PS5 now: press the PS button, choose Power and Restart PS5.")

    /** Blocks the updates of a title on the console. */
    fun block(address: FtpAddress, titleId: String, files: Set<BlockedFile>, backups: ConsoleBackups, operation: Operation): BackedUpChange {
        if (files.isEmpty()) throw UserException(t("Choose at least one file to change."))
        val backup = ConsoleFtp.connect(address, operation).use { blockOnConsole(it, address.host, titleId, files, backups, operation) }
        return BackedUpChange(Texts.sentences(t("Updates for {0} are blocked.", titleId), restartText), backup)
    }

    /** Writes the original files of a backup to the console and returns a message for the user. */
    fun restore(address: FtpAddress, backup: ConsoleBackup, operation: Operation): String {
        ConsoleFtp.connect(address, operation).use { backup.restore(it, operation) }
        return Texts.sentences(t("The original files are back on the PS5."), restartText)
    }

    /**
     * Changes the files on the console. All files are downloaded and changed on this device first, so nothing is uploaded when one of them cannot be changed.
     * @return The original files.
     */
    internal fun blockOnConsole(ftp: ConsoleFtp, host: String, titleId: String, files: Set<BlockedFile>, backups: ConsoleBackups, operation: Operation): ConsoleBackup {
        val backup = backups.create(host, TOOL_ID, t("updates of {0} blocked", titleId))
        var appInfo: ConsoleDatabase? = null
        var app: ConsoleDatabase? = null
        try {
            if (BlockedFile.AppInfo in files) {
                appInfo = ConsoleDatabase.download(ftp, APP_INFO_PATH, backup, operation.part(0.0, 0.2))
                appInfo.change { changeAppInfo(it, titleId, operation::log) }
            }
            if (BlockedFile.App in files) {
                app = ConsoleDatabase.download(ftp, APP_PATH, backup, operation.part(0.2, 0.4))
                app.change { changeApp(it, titleId, operation::log) }
            }
            val texts = ArrayList<Pair<String, ByteArray>>()
            if (BlockedFile.Param in files) {
                for (path in paramPaths(titleId)) {
                    val original = ftp.read(path, operation)
                    if (original == null) {
                        operation.log(t("{0} does not exist and is left out.", path))
                        continue
                    }
                    backup.add(if (path.startsWith("/user/")) "user/param.json" else "system_data/param.json", path, original)
                    texts += path to changeParam(original)
                }
                if (texts.isEmpty()) throw UserException(t("The console has no param.json for {0}. Check the title ID.", titleId))
            }

            operation.begin(t("Writing the files to the console"))
            for ((path, data) in texts) {
                ftp.write(path, data, operation)
                operation.log(t("{0} was changed.", path))
            }
            appInfo?.upload(ftp, operation)
            app?.upload(ftp, operation)
            return backup
        } finally {
            appInfo?.close()
            app?.close()
        }
    }

    /**
     * Changes the files in a folder of this device. Missing files are left out. The originals are copied into a dated folder first.
     * @param cache Folder for the databases while they are changed.
     * @return A message for the user.
     */
    fun blockInFolder(folder: StorageFolder, titleId: String, files: Set<BlockedFile>, cache: File, operation: Operation): String {
        if (files.isEmpty()) throw UserException(t("Choose at least one file to change."))
        val entries = folder.list().filterIsInstance<StorageFile>().associateBy { it.name.lowercase(Locale.ROOT) }
        val found = files.sorted().mapNotNull { kind ->
            entries[kind.fileName]?.let { kind to it } ?: null.also { operation.log(t("{0} is not in the folder and is left out.", kind.fileName)) }
        }
        if (found.isEmpty()) throw UserException(t("There is no appinfo.db, app.db or param.json in {0}.", folder.location))

        val backup = folder.folder(folder.uniqueName("Backup " + LocalDateTime.now().format(DateTimeFormatter.ofPattern("yyyy-MM-dd HH-mm-ss", Locale.ROOT))))
        for ((kind, file) in found) for (original in listOfNotNull(file, entries[kind.fileName + JOURNAL])) {
            backup.write(original.name) { output -> original.open().use { source -> source.asInputStream().use { it.copyTo(output, BLOCK_SIZE) } } }
        }
        operation.log(t("The original files are in {0}.", backup.location))

        for ((kind, file) in found) {
            operation.begin(t("Changing {0}", file.name))
            if (kind == BlockedFile.Param) {
                file.replace(changeParam(file.open().use { it.readAll(MAX_PARAM) }))
                operation.log(t("param.json was changed."))
            } else changeCopy(folder, file, entries, cache) { if (kind == BlockedFile.App) changeApp(it, titleId, operation::log) else changeAppInfo(it, titleId, operation::log) }
        }
        return t("Updates for {0} are blocked in the files. The originals are in {1}.", titleId, backup.name)
    }

    private const val JOURNAL = "-wal"
    private const val MAX_PARAM = 32 shl 20

    /** Changes a database in the cache and writes it back. The journal is part of the new file, so the old one goes away. */
    private fun changeCopy(folder: StorageFolder, file: StorageFile, entries: Map<String, StorageFile>, cache: File, change: (SqlDatabase) -> Unit) {
        val work = ConsoleDatabase.newFolder(cache)
        try {
            val copy = File(work, file.name)
            val name = file.name.lowercase(Locale.ROOT)
            val journal = entries[name + JOURNAL]
            for ((source, target) in listOfNotNull(file to copy, journal?.let { it to File(copy.path + JOURNAL) })) {
                source.open().use { data -> data.asInputStream().use { input -> target.outputStream().use { input.copyTo(it, BLOCK_SIZE) } } }
            }
            ConsoleDatabase.merge(copy)
            ConsoleDatabase.change(copy, change)
            folder.write(file.name) { output -> copy.inputStream().use { it.copyTo(output, BLOCK_SIZE) } }
            journal?.delete()
            entries["$name-shm"]?.delete()
        } finally {
            work.deleteRecursively()
        }
    }

    /** appinfo.db: one row per value. The title must be there already, otherwise the title ID is wrong. */
    internal fun changeAppInfo(database: SqlDatabase, titleId: String, log: (String) -> Unit) {
        for ((key, value) in newValues) {
            val (rows, old) = database.query("SELECT COUNT(*), CAST(MAX(val) AS TEXT) FROM tbl_appinfo WHERE titleId = ? AND key = ?", titleId, key) { (it.long(0) ?: 0) to it.text(1) }.first()
            if (rows == 0L) throw UserException(t("appinfo.db has no {0} for {1}. Check the title ID and that the app is installed.", key, titleId))
            log(if (old == null) t("appinfo.db: {0} had no value.", key) else t("appinfo.db: {0} was {1}.", key, old))
            val changed = database.execute("UPDATE tbl_appinfo SET val = ? WHERE titleId = ? AND key = ?", value, titleId, key)
            if (changed.toLong() != rows) throw UserException(t("appinfo.db: {0} instead of {1} rows would change. Nothing was written.", changed, rows))
            log(t(changed, "appinfo.db: {0} is now {1} ({2} row).", "appinfo.db: {0} is now {1} ({2} rows).", key, value, changed))
        }
    }

    /** app.db: the values are inside of a JSON text in one row. */
    internal fun changeApp(database: SqlDatabase, titleId: String, log: (String) -> Unit) {
        val rows = database.query("SELECT rowid, typeof(AppInfoJson), CAST(AppInfoJson AS TEXT) FROM tbl_contentinfo WHERE titleId = ?", titleId) { Triple(it.long(0), it.text(1) == "blob", it.text(2)) }
            .filter { it.third != null }
        if (rows.isEmpty()) throw UserException(t("app.db has no app information for {0}. Check the title ID and that the app is installed.", titleId))
        for ((id, isBlob, json) in rows) {
            val changed = changeAppInfoJson(json!!)
            if (database.execute("UPDATE tbl_contentinfo SET AppInfoJson = ? WHERE rowid = ?", if (isBlob) changed.toByteArray() else changed, id) != 1) {
                throw UserException(t("app.db could not be changed. Nothing was written."))
            }
        }
        log(t(rows.size, "app.db: version {0} and address {1} were set ({2} row).", "app.db: version {0} and address {1} were set ({2} rows).", VERSION, ADDRESS, rows.size))
    }

    /** Two layouts exist: a flat object with the keys, or a "field_list" with one object per value, sorted by key, where "size" is the length of the text. */
    internal fun changeAppInfoJson(json: String): String {
        val root = ExactJson.parse(json, "app.db") as? JsonObject ?: throw unknownFormat()
        val list = root["field_list"] as? JsonArray ?: return ExactJson.write(root.with(newValues.map { (key, value) -> key to JsonPrimitive(value) }))
        val fields = list.toMutableList()
        for ((key, value) in newValues) {
            val values = listOf("data" to JsonPrimitive(value), "key" to JsonPrimitive(key), "size" to JsonPrimitive(value.length), "type" to JsonPrimitive(2))
            val known = fields.indexOfFirst { keyOf(it) == key }
            if (known >= 0) fields[known] = (fields[known] as JsonObject).with(values)
            else fields.add(fields.indexOfFirst { (keyOf(it) ?: "") >= key }.let { if (it < 0) fields.size else it }, JsonObject(linkedMapOf(*values.toTypedArray())))
        }
        return ExactJson.write(root.with(listOf("field_list" to JsonArray(fields))))
    }

    private fun keyOf(field: JsonElement): String? = (field as? JsonObject ?: throw unknownFormat())["key"].asText()

    private fun unknownFormat() = FormatException(t("The app information in app.db has an unknown format."))

    /** Changes values at their place and adds the new ones at the end. */
    private fun JsonObject.with(values: List<Pair<String, JsonElement>>) = JsonObject(LinkedHashMap(this).apply { putAll(values) })

    /** param.json: only the two values change, everything else stays, also fields this app does not know. */
    internal fun changeParam(data: ByteArray): ByteArray {
        val text = String(data, Charsets.UTF_8).removePrefix("\uFEFF").trimEnd('\u0000')
        val root = ExactJson.parse(text, "param.json") as? JsonObject ?: throw FormatException(t("param.json has an unknown format."))
        val changed = root.with(listOf("contentVersion" to JsonPrimitive(VERSION), "versionFileUri" to JsonPrimitive(ADDRESS)))
        val lineEnd = text.indexOf('\n')
        if (lineEnd < 0) return ExactJson.write(changed).toByteArray()
        // The indentation of the first member shows the style of the file.
        var indent = 0
        while (lineEnd + 1 + indent < text.length && (text[lineEnd + 1 + indent] == ' ' || text[lineEnd + 1 + indent] == '\t')) indent++
        val character = if (indent > 0 && text[lineEnd + 1] == '\t') "\t" else " "
        val newLine = if (lineEnd > 0 && text[lineEnd - 1] == '\r') "\r\n" else "\n"
        return (ExactJson.write(changed, character.repeat(indent.coerceIn(1, 8)), newLine) + if (text.endsWith('\n')) newLine else "").toByteArray()
    }
}
