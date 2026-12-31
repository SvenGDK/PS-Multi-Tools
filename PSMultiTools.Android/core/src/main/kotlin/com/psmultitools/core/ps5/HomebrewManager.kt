package com.psmultitools.core.ps5

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.quietly
import com.psmultitools.core.net.ConsoleFtp
import com.psmultitools.core.net.FtpAddress
import com.psmultitools.core.net.FtpEntry
import com.psmultitools.core.net.RemotePath
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import java.io.Closeable

/** A value of homebrew.js that can be edited. [isCode] is true for paths and JavaScript. */
enum class ScriptField(private val labelText: String, private val helpText: String = "", val isCode: Boolean = false) {
    Name(mark("Name")),
    Description(mark("Description")),
    Program(mark("Program"), mark("Path inside the homebrew folder."), true),
    Arguments(mark("Arguments"), mark("JavaScript strings with commas between them, for example '-fullscreen', '-joy'."), true),
    Environment(mark("Environment variables"), mark("JavaScript object, for example {HOME: '/data'}."), true),
    RomFolder(mark("ROM folder"), mark("Path inside the homebrew folder."), true),
    MediaFolder(mark("Media folder"), mark("Path inside the homebrew folder."), true);

    val label: String get() = t(labelText)

    /** Explanation, "" when none is needed. */
    val help: String get() = t(helpText)

    internal fun read(script: HomebrewScript): String? = when (this) {
        Name -> script.name
        Description -> script.description
        Program -> script.payload
        Arguments -> script.arguments
        Environment -> script.environment
        RomFolder -> script.romFolder
        MediaFolder -> script.mediaFolder
    }

    internal fun write(script: HomebrewScript, value: String) = when (this) {
        Name -> script.name = value
        Description -> script.description = value
        Program -> script.payload = value
        Arguments -> script.arguments = value
        Environment -> script.environment = value
        RomFolder -> script.romFolder = value
        MediaFolder -> script.mediaFolder = value
    }

    /** True for a path that has nothing in front of it in the script. */
    internal fun isComplete(script: HomebrewScript): Boolean = when (this) {
        Program -> script.isPayloadComplete
        RomFolder -> script.isRomFolderComplete
        MediaFolder -> script.isMediaFolderComplete
        else -> false
    }
}

/** The two kinds of files that a homebrew can have in an own folder. */
enum class HomebrewContent(internal val source: ScriptField) {
    Roms(ScriptField.RomFolder),
    Media(ScriptField.MediaFolder),
}

/** A homebrew in the list. The picture is a PNG file. */
class HomebrewEntry internal constructor(val item: HomebrewItem, internal val script: HomebrewScript?, val icon: ByteArray?) {
    val name: String = script?.name?.ifEmpty { null } ?: item.folderName

    /** The values that the script has as text. Others are calculated by the script and cannot be edited. Empty for a folder that only has an eboot.elf. */
    val values: Map<ScriptField, String> = if (script == null) emptyMap() else ScriptField.entries.mapNotNull { field -> field.read(script)?.let { field to it } }.toMap()

    /**
     * Explanation of a value, "" when none is needed. The one for paths only fits those in the folder of the homebrew.
     * @param text What the field has at the moment, also when it is not saved yet.
     */
    fun helpOf(field: ScriptField, text: String): String = if (script != null && Homebrew.isOwnPlace(text.trim(), field.isComplete(script))) "" else field.help

    /** File extension that pictures of ROMs need: ".png" or ".jpg". */
    val pictureExtension: String get() = script?.pictureExtension ?: ".jpg"

    /** Folder of the ROMs or media files on the console, null when the homebrew has none. */
    fun folderOf(content: HomebrewContent): String? =
        values[content.source]?.ifEmpty { null }?.let { Homebrew.contentFolder(item, it, script != null && content.source.isComplete(script)) }

    /** Starts the homebrew. Null when only the page of websrv can do that. */
    val command: HomebrewCommand? by lazy { HomebrewCommand.of(item, script?.toString()) }
}

/** What the page of the homebrew shows. [entries] is null while no console is connected. */
data class HomebrewState(val text: String = "", val entries: List<HomebrewEntry>? = null) {
    val isConnected: Boolean get() = entries != null
}

/** Manages the homebrew of the payload websrv: list, settings, icons, ROMs and media files. The connection stays open until [close] is called. */
class HomebrewManager : Closeable {
    private val current = MutableStateFlow(HomebrewState())

    @Volatile
    private var connection: ConsoleFtp? = null

    val state: StateFlow<HomebrewState> = current.asStateFlow()

    /** Connects and reads the list. The entries appear at once, their names and icons one after the other. */
    fun connect(address: FtpAddress, operation: Operation) {
        close()
        current.value = HomebrewState(t("Connecting"))
        try {
            val ftp = ConsoleFtp.connectToAny(address, operation).also { connection = it }
            val items = Homebrew.list(ftp, operation)
            current.value = HomebrewState(t("Connected to {0}:{1}", ftp.host, ftp.port), items.map { HomebrewEntry(it, null, null) })
            for (item in items) {
                try {
                    val entry = read(ftp, item, operation)
                    current.update { state -> state.copy(entries = state.entries?.map { if (it.item == item) entry else it }) }
                } catch (error: UserException) {
                    // One unreadable file does not matter, a lost connection does.
                    if (!ftp.isAlive(operation)) throw error
                }
            }
        } catch (error: Exception) {
            if (!current.value.isConnected) current.value = HomebrewState()
            throw error
        }
    }

    /** Question before a homebrew is copied that the console has already. Null when it is new. */
    fun updateQuestion(folder: StorageFolder): String? {
        val path = RemotePath.combine(Homebrew.MAIN_FOLDER, folder.name)
        if (current.value.entries.orEmpty().none { it.item.path == path }) return null
        return t("{0} is already on the PS5. Its files are replaced. Other files in the folder are kept.", folder.name)
    }

    /** Copies a homebrew folder to the console and returns a message for the user. */
    fun install(folder: StorageFolder, operation: Operation): String {
        val isUpdate = updateQuestion(folder) != null
        val ftp = connected()
        val item = Homebrew.install(ftp, folder, operation)
        val entry = read(ftp, item, operation)
        current.update { state -> state.copy(entries = listOf(entry) + state.entries.orEmpty().filter { it.item.path != item.path }) }
        return if (isUpdate) t("{0} was updated.", folder.name) else t("{0} was installed.", folder.name)
    }

    fun deleteQuestion(entry: HomebrewEntry): String = t("{0} will be deleted from the PS5 with all its files, including ROMs and saved games.", entry.item.path)

    fun delete(entry: HomebrewEntry, operation: Operation): String {
        connected().deleteFolder(entry.item.path, operation)
        current.update { state -> state.copy(entries = state.entries?.filter { it.item.path != entry.item.path }) }
        return t("{0} was deleted.", entry.name)
    }

    /** Saves a file of the console in a new backup before it changes: as it is now, not as the list shows it. Nothing happens when the console has no such file. */
    fun keepOriginal(path: String, tool: String, reason: String, backups: ConsoleBackups, operation: Operation) {
        val ftp = connected()
        val original = ftp.read(path, operation) ?: return
        backups.create(ftp.host, tool, reason).add(RemotePath.nameOf(path), path, original)
    }

    /** Writes changed values into homebrew.js and returns a message for the user. */
    fun save(entry: HomebrewEntry, values: Map<ScriptField, String>, operation: Operation): String {
        val before = entry.script?.toBytes() ?: throw UserException(t("Not in this script"))
        val script = HomebrewScript.parse(before)
        for ((field, value) in values) if (field in entry.values) field.write(script, value.trim())
        if (script.toBytes().contentEquals(before)) return t("Nothing has changed.")
        connected().write(entry.item.scriptPath, script.toBytes(), operation)
        val fresh = HomebrewEntry(entry.item, script, entry.icon)
        replace(fresh)
        return t("{0}: homebrew.js was saved.", fresh.name)
    }

    /** Replaces the icon and returns a message for the user. The picture has to be a PNG file. */
    fun replaceIcon(entry: HomebrewEntry, png: ByteArray, operation: Operation): String {
        connected().write(entry.item.iconPath, png, operation)
        replace(HomebrewEntry(entry.item, entry.script, png))
        return t("The icon of {0} was replaced.", entry.name)
    }

    /** The ROMs or media files of a homebrew. */
    fun files(entry: HomebrewEntry, content: HomebrewContent, operation: Operation): List<FtpEntry> =
        entry.folderOf(content)?.let { Homebrew.listContent(connected(), it, content == HomebrewContent.Roms, operation) }.orEmpty()

    /** Question before files are copied that the console has already. Null when all are new. */
    fun replaceQuestion(entry: HomebrewEntry, content: HomebrewContent, existing: List<FtpEntry>, files: List<StorageFile>): String? {
        val folder = entry.folderOf(content) ?: return null
        val paths = existing.mapTo(HashSet()) { it.path }
        val names = files.map { it.name }.filter { RemotePath.combine(folder, it) in paths }
        return if (names.isEmpty()) null else t("Already on the console: {0}. Files with the same name are replaced.", Texts.firstOf(names, 6))
    }

    /** Copies ROMs or media files to the console and returns a message for the user. */
    fun upload(entry: HomebrewEntry, content: HomebrewContent, files: List<StorageFile>, operation: Operation): String {
        val ftp = connected()
        val folder = entry.folderOf(content) ?: throw UserException(t("Not in this script"))
        files.forEachIndexed { i, file ->
            file.open().use { ftp.uploadFile(it, RemotePath.combine(folder, file.name), operation.part(i.toDouble() / files.size, (i + 1.0) / files.size)) }
        }
        return if (files.size == 1) t("{0} was uploaded to the console.", files[0].name) else t(files.size, "{0} file was uploaded to the console.", "{0} files were uploaded to the console.", files.size)
    }

    fun deleteQuestion(file: FtpEntry, content: HomebrewContent): String =
        if (content == HomebrewContent.Roms) t("{0} will be deleted from the PS5 together with its picture.", file.path) else t("{0} will be deleted from the PS5.", file.path)

    fun delete(file: FtpEntry, content: HomebrewContent, operation: Operation) {
        if (content == HomebrewContent.Roms) Homebrew.deleteRom(connected(), file.path, operation) else connected().deleteFile(file.path, operation)
    }

    /** The picture of a ROM, null when it has none. */
    fun picture(entry: HomebrewEntry, rom: FtpEntry, operation: Operation): ByteArray? = Homebrew.readPicture(connected(), rom.path, entry.pictureExtension, operation)

    /** Replaces the picture of a ROM. The data needs the format of [HomebrewEntry.pictureExtension]. */
    fun replacePicture(entry: HomebrewEntry, rom: FtpEntry, picture: ByteArray, operation: Operation) =
        connected().write(Homebrew.picturePath(rom.path, entry.pictureExtension), picture, operation)

    override fun close() {
        val old = connection
        connection = null
        current.value = HomebrewState()
        quietly { old?.close() }
    }

    private fun connected(): ConsoleFtp = connection ?: throw UserException(t("Connect to the PS5 first."))

    private fun replace(entry: HomebrewEntry) = current.update { state -> state.copy(entries = state.entries?.map { if (it.item.path == entry.item.path) entry else it }) }

    /** Loads the values and the icon of a homebrew. */
    private fun read(ftp: ConsoleFtp, item: HomebrewItem, operation: Operation): HomebrewEntry {
        val script = if (item.hasScript) ftp.read(item.scriptPath, operation, 4 shl 20)?.let { HomebrewScript.parse(it) } else null
        return HomebrewEntry(item, script, ftp.read(item.iconPath, operation, 16 shl 20))
    }
}
