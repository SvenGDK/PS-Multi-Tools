package com.psmultitools.core.packages

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.DetailRow
import com.psmultitools.core.Details
import com.psmultitools.core.formats.FileKind
import com.psmultitools.core.formats.SfoFile
import com.psmultitools.core.formats.SfoKeys
import com.psmultitools.core.imaging.Pictures
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.FolderWriter
import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.copyTo
import com.psmultitools.core.io.hasAt
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.requireSpace
import com.psmultitools.core.io.u32be
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import java.io.Closeable
import java.io.EOFException
import java.time.DateTimeException
import java.time.LocalDate
import java.time.format.DateTimeFormatter

/** A file that belongs to a package. */
data class PackageFile(val name: String, val size: Long, val isFolder: Boolean = false, val isEncrypted: Boolean = false) {
    override fun toString(): String = name
}

/** Titles can have line breaks and more than one space. */
internal fun oneLine(text: String): String = text.split('\r', '\n', '\t', ' ').filter { it.isNotEmpty() }.joinToString(" ")

/** Text about one version of a game from changeinfo.xml. */
data class VersionNote(val version: String, val text: String)

/**
 * Everything that can be read from a package of any console, a folder with a game, a PBP file or a single PARAM.SFO.
 * Methods that read files can be used from several threads. The file stays open until [close].
 * All texts are translated already.
 * @property name Name of the file or folder.
 * @property location Its place in words for the user.
 */
abstract class PackageInfo internal constructor(val name: String, val location: String) : Closeable {
    private val rows = Details()
    private val byName = HashMap<String, PackageFile>()

    /** Null when the file does not tell its console. */
    var console: ConsoleId? = null
        protected set

    val consoleName: String get() = console?.label ?: t("Unknown")

    /** Title of the game, else its ID, else the file name. */
    var title: String = ""
        protected set

    var titleId: String = ""
        protected set

    var contentId: String = ""
        protected set

    /** "Game", "Update", "Add-on", "Theme", ... */
    var kind: String = ""
        protected set

    /** "Retail package", "Fake package", "Debug package", "Folder", ... */
    var format: String = ""
        protected set

    var region: String = ""
        protected set

    /** Size of the file, 0 for folders. */
    var size: Long = 0
        protected set

    var sfo: SfoFile? = null
        protected set

    /** Text of param.json, for the PS5. */
    var json: String? = null
        protected set

    val details: List<DetailRow> get() = rows.rows

    var files: List<PackageFile> = emptyList()
        private set

    /** Says why files are missing in the list, or null. */
    var filesProblem: String? = null
        protected set

    /** Something the user should know, for example that the download is incomplete. */
    var warning: String? = null
        protected set

    /** True when the files are inside of a package and saving them makes sense. */
    open val canSaveFiles: Boolean get() = true

    fun find(name: String): PackageFile? = byName[name.lowercase()]

    /** A small file, or null when it is missing, empty, encrypted, cut off or larger than [maxSize]. */
    fun readFile(name: String, maxSize: Int = 64 shl 20): ByteArray? {
        val file = find(name)?.takeIf { !it.isFolder && !it.isEncrypted && it.size in 1..maxSize } ?: return null
        return try {
            openFile(file).use { it.readAt(0, file.size.toInt()) }
        } catch (_: EOFException) {
            null
        }
    }

    /** The content of a file of [files]. Encrypted files are returned as they are stored. */
    abstract fun openFile(file: PackageFile): RandomSource

    /** Saves files with their folders. Existing files are replaced. */
    fun saveFiles(files: List<PackageFile>, target: StorageFolder, operation: Operation) {
        val total = files.sumOf { it.size }
        target.requireSpace(total)
        val writer = FolderWriter(target)
        var done = 0L
        for (file in files) {
            operation.throwIfCancelled()
            if (file.isFolder) {
                writer.folder(file.name)
                continue
            }
            openFile(file).use { source ->
                writer.writeInside(file.name) { source.copyTo(it, operation, 0, file.size, done, maxOf(1, total), t("Saving {0}", file.name)) }
            }
            done += file.size
        }
        operation.report(1, 1)
    }

    /** The icon as PNG, or null. */
    open fun readIcon(): ByteArray? = readPicture("ICON0.PNG", "icon0.dds")

    /** The large picture as PNG, or null. */
    open fun readBackground(): ByteArray? = readPicture("PIC1.PNG", "PIC0.PNG", "PIC2.PNG", "pic1.dds", "pic0.dds")

    /** Address of a cover for packages whose own pictures cannot be read. */
    open val coverUrl: String? get() = null

    /** The pictures that belong to the game. Textures are left out when the same picture is there as PNG. [readPicture] reads them. */
    fun pictures(): List<PackageFile> = files
        .filter { !it.isFolder && !it.isEncrypted && it.size > 0 && !it.name.startsWith("USRDIR/", ignoreCase = true) && FileNames.extension(it.name) in setOf(".png", ".jpg", ".dds") }
        .filter { FileNames.extension(it.name) != ".dds" || find(it.name.dropLast(4) + ".png") == null }
        .sortedWith(compareBy({ '/' in it.name }, { it.name.lowercase() }))

    /** The first of the pictures that can be read, as PNG or JPG. Textures become PNG. */
    fun readPicture(vararg names: String): ByteArray? {
        for (name in names) {
            val data = readFile(name) ?: continue
            try {
                return Pictures.toDisplayable(data)
            } catch (_: UserException) {
                // The next one may be readable.
            }
        }
        return null
    }

    /** The music of the game (AT3 or AT9), or null. */
    fun sound(): PackageFile? = find("SND0.AT3") ?: find("snd0.at9")

    fun readTrophies(): List<TrophySet> {
        // The pictures of all sets stay in memory.
        var left = MOST_FOR_TROPHIES
        return files.asSequence()
            .filter { !it.isFolder && FileNames.extension(it.name) in setOf(".trp", ".ucp") && !it.name.contains("uds", ignoreCase = true) }.take(MOST_TROPHY_FILES)
            .mapNotNull { file -> readFile(file.name, left)?.also { left -= it.size } }
            .mapNotNull { TrophySet.tryRead(it) }.toList()
    }

    /** What is new in each version, newest first. English when there are several languages. */
    fun readChanges(): List<VersionNote> {
        val data = readFile("changeinfo/changeinfo_01.xml") ?: readFile("changeinfo/changeinfo.xml") ?: return emptyList()
        val notes = mutableListOf<VersionNote>()
        try {
            XmlText.read(
                String(data, Charsets.UTF_8).trim('\uFEFF', '\u0000'), { "" },
                start = { if (it.name == "changes") it.keepsText = true },
                end = { if (it.name == "changes") notes += VersionNote(it.attribute("app_ver"), it.text.trim().toString()) },
            )
        } catch (_: FormatException) {
            return emptyList()
        }
        return notes.filter { it.text.isNotEmpty() }.sortedByDescending { it.version }
    }

    /** True for formats that contain a checksum of the complete file. */
    open val canVerify: Boolean get() = false

    /** Compares the package with the checksum it contains. Null when it has none. */
    open fun verify(operation: Operation): Boolean? = null

    protected fun setFiles(files: List<PackageFile>) {
        this.files = files
        byName.clear()
        for (file in files) file.name.lowercase().let { if (it !in byName) byName[it] = file }
    }

    protected fun add(label: String, value: String?) = rows.add(label, value)

    /** Fills title, ids and the rows that all consoles share. Called after the console is known. */
    protected fun describe(sfo: SfoFile?) {
        this.sfo = sfo
        if (sfo != null) {
            title = oneLine(sfo.text("TITLE"))
            if (titleId.isEmpty()) titleId = sfo.text("TITLE_ID").ifEmpty { sfo.text("DISC_ID") }
            if (contentId.isEmpty()) contentId = sfo.text("CONTENT_ID")
            if (kind.isEmpty()) kind = SfoKeys.categoryName(sfo.text("CATEGORY"), console)
        }
        if (region.isEmpty()) region = t(PackageRegions.of(contentId, titleId))
        val shown = title
        if (title.isEmpty()) title = titleId.ifEmpty { FileNames.stem(name) }

        add(t("Title"), shown)
        add(t("Title ID"), titleId)
        add(t("Content ID"), contentId)
        add(t("Console"), consoleName)
        add(t("Type"), kind)
        add(t("Format"), format)
        add(t("Region"), region)
    }

    /** Rows with values of the PARAM.SFO. */
    protected fun describeValues(firmware: String = "") {
        val sfo = sfo
        if (sfo == null) {
            add(t("Required firmware"), firmware)
            return
        }
        val category = sfo.text("CATEGORY")
        if (category.isNotEmpty()) add(t("Category"), SfoKeys.categoryName(category, console).let { if (it != category) "$it ($category)" else category })
        add(t("Version"), sfo.text("VERSION").ifEmpty { sfo.text("DISC_VERSION") })
        add(t("App version"), sfo.text("APP_VER"))
        add(t("Required firmware"), SfoKeys.firmware(sfo).ifEmpty { firmware })
        for (key in shownKeys) {
            val entry = sfo.find(key) ?: continue
            val info = SfoKeys.find(key, console) ?: continue
            add(if (key == "REGION") t("Allowed regions") else info.label, SfoKeys.describe(entry, sfo))
        }

        val tool = publishingInfo(sfo.text("PUBTOOLINFO"))
        add(t("Build date"), tool["c_date"]?.let { dateText(it) })
        add(t("SDK version"), tool["sdk_ver"]?.let { SfoKeys.parseVersion(it) }?.let { SfoKeys.versionText(it) })
        add(t("Storage type"), tool["st_type"])
        add(t("Languages"), Texts.listOf(sfo.entries.filter { it.key.startsWith("TITLE_") }.mapNotNull { SfoKeys.languageOf(it.key) }))
    }

    protected fun describeSize(expected: Long) {
        add(t("Size"), t("{0} ({1} bytes)", ByteSize.format(size), Texts.number(size)))
        if (expected <= size) return
        add(t("Complete size"), t("{0} ({1} bytes)", ByteSize.format(expected), Texts.number(expected)))
        warning = t("The file is incomplete: {0} is missing at the end. Download or copy it again.", ByteSize.format(expected - size))
    }

    companion object {
        private const val MOST_TROPHY_FILES = 50
        private const val MOST_FOR_TROPHIES = 128 shl 20
        private val shownKeys = listOf("PARENTAL_LEVEL", "APP_TYPE", "RESOLUTION", "SOUND_FORMAT", "ATTRIBUTE", "BOOTABLE", "REGION", "NP_COMMUNICATION_ID", "DOWNLOAD_DATA_SIZE")

        /**
         * Opens a package, a folder with a game, a PBP file or a PARAM.SFO.
         * @param kind What [entry] is.
         * @param folder The folder of a file, null when the app only knows the file itself. Split PS5 packages and single parameter files have more details there.
         */
        fun open(entry: StorageEntry, kind: FileKind, folder: StorageFolder? = null): PackageInfo = when (entry) {
            is StorageFolder -> if (kind in gameFolders) FolderInfo(entry) else throw notPackage(entry.name)
            is StorageFile -> when (kind) {
                FileKind.ParamSfo, FileKind.ParamJson -> FolderInfo(entry, folder)
                else -> open(entry.open(), entry.name, kind, entry.location, if (folder == null) null else ({ (folder.find(it) as? StorageFile)?.open() }))
            }
        }

        /**
         * Opens a package from any source, for example a web server. Only the parts with the details are read. The source is also closed when this fails.
         * @param kind What the source has, or null to find it out.
         * @param neighbor Opens another file next to this one, or gives null when it does not exist. Only split PS5 packages need it.
         */
        fun open(source: RandomSource, name: String, kind: FileKind? = null, location: String = name, neighbor: ((String) -> RandomSource?)? = null): PackageInfo = source.closeOnError { opened ->
            val file = ReadAheadSource.of(opened)
            when (val found = kind ?: kindOf(file)) {
                FileKind.Ps3Package, FileKind.PspPackage, FileKind.VitaPackage -> NpPackage.open(file, name).closeOnError { NpPackageInfo(it, location) }
                FileKind.Ps4Package -> Ps4Package.open(file, name).closeOnError { Ps4PackageInfo(it, location) }
                FileKind.Ps5Package -> Ps5Package.open(file, name, neighbor).closeOnError { Ps5PackageInfo(it, location) }
                FileKind.Pbp -> PbpInfo(file, name, location)
                // The middle parts of split PS5 packages have no header. Their reader says which file to open instead.
                else -> if (found == FileKind.Unknown && FileNames.extension(name) == ".pkg") Ps5PackageInfo(Ps5Package.open(file, name, neighbor), location) else throw notPackage(name)
            }
        }

        private val gameFolders = setOf(FileKind.Ps3Folder, FileKind.PspFolder, FileKind.Ps4Folder, FileKind.Ps5Folder, FileKind.VitaFolder)

        private fun notPackage(name: String) = UserException(t("{0} is not a package. Open a PKG or PBP file, a PARAM.SFO or the folder of a game.", name))

        /** The kind of a package by its first bytes. All packages of PS3, PSP and PS Vita are [FileKind.Ps3Package], because one class reads them. */
        internal fun kindOf(source: RandomSource): FileKind {
            val head = source.readUpTo(0, 0x78)
            return when {
                head.hasAt(0, "\u007FPKG") -> FileKind.Ps3Package
                // PS4 and PS5 have the same container with other content types.
                head.hasAt(0, "\u007FCNT") -> if (head.size == 0x78 && head.u32be(0x74) >= 0x20) FileKind.Ps5Package else FileKind.Ps4Package
                head.hasAt(0, "\u007FFIH") -> FileKind.Ps5Package
                head.hasAt(0, "\u0000PBP") -> FileKind.Pbp
                else -> FileKind.Unknown
            }
        }

        /** "c_date=20200101,sdk_ver=07508000" as pairs. */
        internal fun publishingInfo(text: String): Map<String, String> {
            val pairs = LinkedHashMap<String, String>()
            for (part in text.split(',').map { it.trim() }) {
                val key = part.substringBefore('=')
                if ('=' in part && key !in pairs) pairs[key] = part.substringAfter('=')
            }
            return pairs
        }

        /** 20200131 becomes 2020-01-31. */
        internal fun dateText(digits: String): String = try {
            LocalDate.parse(digits, DateTimeFormatter.BASIC_ISO_DATE).toString()
        } catch (_: DateTimeException) {
            digits
        }
    }
}
