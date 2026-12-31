package com.psmultitools.core.packages

import com.psmultitools.core.imaging.Pictures
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.FolderWriter
import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.requireSpace
import com.psmultitools.core.io.slice
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import java.io.Closeable
import java.io.EOFException

/** What a PS5 package file is. */
enum class Ps5PackageType {
    /** Metadata only (CNT), for example the last part "_sc.pkg" of a split package. */
    Metadata,

    /** Complete image for consoles in debug mode (FIH). */
    Debug,

    /** Complete image of the store (FIH). Its files are encrypted. */
    Retail,
}

/**
 * One file in the metadata container of a package.
 * @property name For example "param.json", "icon0.png" or "trophy2/trophy00.ucp". Tables of the format have names that start with a dot.
 * @property offset Position in the file that holds the metadata.
 */
class Ps5Entry internal constructor(val name: String, val offset: Long, internal val row: Ps5ContainerEntry) {
    val id: Long get() = row.id
    val size: Long get() = row.dataSize
    val isEncrypted: Boolean get() = row.isEncrypted

    override fun toString(): String = name
}

/**
 * PS5 package (CNT metadata package or FIH image). Reads the metadata, never the encrypted game files.
 * All methods can be used from several threads. The source is closed with this object.
 * @property name Name of the opened file.
 * @property metadataName Name of the file with the metadata. For the first part of a split package this is the part "_sc.pkg".
 */
class Ps5Package private constructor(
    internal val source: RandomSource,
    internal val container: Ps5Container,
    private val header: Ps5ContainerHeader,
    internal val opened: Ps5Container,
    val name: String,
    val metadataName: String,
) : Closeable {
    /** Size of the opened file. */
    val size: Long get() = opened.length

    val type: Ps5PackageType get() = opened.type

    /** True when kstuff accepts the package: its image is not encrypted and has the mark of fake-signed packages. */
    val isFakeSigned: Boolean get() = opened.hasPlainImage

    val entries: List<Ps5Entry> = container.entries.map { Ps5Entry(nameOf(it), container.offset + it.dataOffset, it) }

    /** Text of param.json, null when it cannot be read. */
    val paramJson: String? = readFile("param.json", 4 shl 20)?.let { String(it, Charsets.UTF_8).trim('\uFEFF', '\u0000') }

    /** The parsed param.json, null when it is missing or damaged. */
    val param: Ps5ParamInfo?

    /** Why param.json could not be read, or null. */
    val paramError: String?

    init {
        var problem: String? = null
        param = try {
            paramJson?.let { Ps5ParamInfo.parse(it) }
        } catch (error: UserException) {
            problem = error.message
            null
        }
        paramError = problem
    }

    /** What the package is made for, for example "Store". English and good for t(variable). */
    val madeFor: String
        get() = when (type) {
            Ps5PackageType.Debug -> if (isFakeSigned) mark("kstuff (fake-signed)") else mark("Debug mode")
            Ps5PackageType.Retail -> mark("Store")
            Ps5PackageType.Metadata -> mark("Metadata only")
        }

    /** True for a complete image (FIH), false for metadata only (CNT). */
    val isImage: Boolean get() = type != Ps5PackageType.Metadata

    /** False for the first part of a split package and for a file that is cut off. */
    val isComplete: Boolean get() = metadataName == name && container.isComplete

    val isAddOn: Boolean get() = contentType == ADD_ON || contentType == ADD_ON_KEY

    val isUpdate: Boolean get() = !isAddOn && container.patchKind != Ps5PatchKind.None

    val contentId: String get() = header.contentId

    val titleId: String get() = Ps5ParamInfo.titleIdOf(contentId).ifEmpty { param?.titleId.orEmpty() }

    /** Title of param.json, else the title ID. */
    val title: String get() = param?.title.orEmpty().ifEmpty { titleId }

    /** Content version such as "01.000.000", "" when unknown. */
    val version: String get() = param?.run { contentVersion.ifEmpty { masterVersion } }.orEmpty()

    /** For example "09.00", "" when the package has no limit. */
    val requiredFirmware: String get() = param?.requiredFirmware.orEmpty()

    /** "America", "Europe", "Japan", ... English and good for t(variable). */
    val region: String get() = Ps5ParamInfo.regionOf(contentId)

    /** "Game", "Update", "Add-on", "Media app", ... English and good for t(variable). */
    val kind: String get() = if (isAddOn) mark("Add-on") else if (isUpdate) mark("Update") else param?.categoryText.orEmpty().ifEmpty { mark("Game") }

    /** What an update changes. */
    val patchKind: Ps5PatchKind get() = container.patchKind

    val drmType: Long get() = header.drmType

    val contentType: Long get() = header.contentType

    /** The name that the installation services use for the content type: GD, AC, AL or "". */
    val contentTypeName: String
        get() = when (contentType) {
            GAME -> "GD"
            ADD_ON -> "AC"
            ADD_ON_KEY -> "AL"
            else -> ""
        }

    val contentFlags: Long get() = header.contentFlags

    /** Size up to the end of the metadata, as the header states it. Packages for debug mode have installation data behind it. */
    val packageSize: Long get() = header.packageSize.takeIf { it > 0 } ?: container.end

    /** Position of the metadata container. In a split package this is the total size of the numbered parts. */
    val containerOffset: Long get() = opened.first?.containerOffset ?: 0

    /** Position of the encrypted file system, 0 for metadata only. */
    val imageOffset: Long get() = opened.first?.imageOffset ?: 0

    /** Size of the encrypted file system, 0 for metadata only. */
    val imageSize: Long get() = opened.first?.imageSize ?: 0

    /** The icon as PNG, null when there is none. */
    fun readIcon(): ByteArray? = readPicture("icon0.png", "icon0.dds")

    /** The background as PNG, null when there is none. */
    fun readBackground(): ByteArray? = readPicture("pic0.png", "pic1.png", "pic2.png", "pic0.dds", "pic1.dds", "pic2.dds")

    /** Finds an entry by name. "sce_sys/" in front of the name is allowed, the case does not matter. */
    fun find(name: String): Ps5Entry? {
        var wanted = name.replace('\\', '/').trimStart('/')
        if (wanted.startsWith("sce_sys/", ignoreCase = true)) wanted = wanted.substring("sce_sys/".length)
        return entries.firstOrNull { it.name.equals(wanted, ignoreCase = true) }
    }

    /** Content of an entry. Null when it is missing, encrypted, larger than [maxSize] or cut off. */
    fun readFile(name: String, maxSize: Int = 32 shl 20): ByteArray? {
        val entry = find(name)?.takeIf { !it.isEncrypted && it.size <= maxSize && it.offset + it.size <= source.size } ?: return null
        return source.part(entry.offset, entry.size)
    }

    /** The stored bytes of an entry of any size. Closing the result leaves the package open. */
    fun openFile(entry: Ps5Entry): RandomSource = source.slice(entry.offset, entry.size)

    /**
     * Content of an encrypted entry, for example nptitle.dat. Null when the passcode is wrong. The passcodes of store packages are not known.
     * @param passcode 32 characters. Packages of homebrew tools have 32 zeros.
     */
    fun decrypt(entry: Ps5Entry, passcode: String): ByteArray? = container.read(source, entry.row, passcode)

    /** A file of the installation data behind the metadata, for example "common/etc/pfsimage.xml". Only packages for debug mode have it in a readable form. */
    fun readSupplement(name: String, maxSize: Int = 32 shl 20): ByteArray? {
        val archive = supplement() ?: return null
        val item = archive.items.firstOrNull { it.name == name }?.takeIf { it.size <= maxSize } ?: return null
        return archive.read(item)
    }

    /** Saves the installation data of a package for debug mode and returns the number of files. Packages of the store have it encrypted. */
    fun extractSupplement(target: StorageFolder, operation: Operation): Int {
        val archive = supplement() ?: return 0
        val files = archive.items.filter { !it.isFolder }
        val total = files.sumOf { it.size }
        target.requireSpace(total)
        val writer = FolderWriter(target)
        val buffer = ByteArray(1 shl 18)
        var done = 0L
        for (item in files) {
            operation.report(done, maxOf(1, total), t("Extracting {0}", item.name))
            archive.open(item).use { content ->
                writer.writeInside(item.name) { output ->
                    while (true) {
                        val count = content.read(buffer)
                        if (count < 0) break
                        output.write(buffer, 0, count)
                        done += count
                        operation.report(done, maxOf(1, total))
                    }
                }
            }
        }
        operation.report(1, 1)
        return files.size
    }

    override fun close() = source.close()

    /** The ZIP archive behind the metadata, or null when there is none. */
    private fun supplement(): ZipReader? {
        if (container.first == null || type != Ps5PackageType.Debug || container.end !in 1..source.size - ZipReader.SMALLEST) return null
        return try {
            ZipReader(source.slice(container.end, source.size - container.end))
        } catch (_: FormatException) {
            null
        }
    }

    private fun readPicture(vararg names: String): ByteArray? {
        for (name in names) {
            val picture = readFile(name, 64 shl 20)?.takeIf { it.isNotEmpty() } ?: continue
            try {
                return Pictures.toDisplayable(picture)
            } catch (_: UserException) {
                // The next one may be readable.
            }
        }
        return null
    }

    companion object {
        private const val GAME = 0x20L
        private const val ADD_ON = 0x21L

        /** An add-on without files. It only unlocks something in its game. */
        private const val ADD_ON_KEY = 0x22L

        private val splitPart = Regex("""^(.+)_[0-9]+\.pkg$""", RegexOption.IGNORE_CASE)

        /**
         * Opens a package. The first part of a split package takes its details from the part "_sc.pkg" in the same folder.
         * @param folder The folder of the file, null when the app only knows the file itself.
         */
        fun open(file: StorageFile, folder: StorageFolder? = null): Ps5Package =
            open(file.open(), file.name, if (folder == null) null else ({ (folder.find(it) as? StorageFile)?.open() }))

        /**
         * Opens a package from any source, for example a web server. Only the small parts with the details are read. The source is also closed when this fails.
         * @param neighbor Opens another file next to this one, or gives null when it does not exist.
         */
        fun open(source: RandomSource, name: String, neighbor: ((String) -> RandomSource?)? = null): Ps5Package = source.closeOnError { opened ->
            try {
                openParts(ReadAheadSource.of(opened), name, neighbor)
            } catch (error: FormatException) {
                throw FormatException(Texts.sentences(t("{0} is damaged or incomplete.", name), error.message), error)
            } catch (error: EOFException) {
                throw FormatException(t("{0} is damaged or incomplete.", name), error)
            }
        }

        /** Middle parts have no header. This tells which file to open instead, or null when the name is no part. */
        internal fun middlePartProblem(name: String): String? = splitPart.matchEntire(name)?.let { t("{0} is a middle part of a split package. Open {1}_sc.pkg.", name, it.groupValues[1]) }

        private fun openParts(source: RandomSource, name: String, neighbor: ((String) -> RandomSource?)?): Ps5Package {
            val part = splitPart.matchEntire(name)?.groupValues?.get(1)
            if (Ps5Container.detectType(source) == null) {
                throw UserException(middlePartProblem(name) ?: t("{0} is not a PS5 package.", name))
            }
            val container = Ps5Container.read(source)
            container.header?.let { return create(source, container, it, container, name, name) }

            // The end of the package is another file. When it has only two, the first one has no number in its name.
            val last = "${part ?: FileNames.stem(name)}_sc.pkg"
            val metadata = neighbor?.invoke(last) ?: throw UserException(
                if (part == null) t("{0} is incomplete. Its details are in the missing end of the file.", name)
                else if (neighbor == null) t("{0} is incomplete. Its details are in {1}. Open that file.", name, last)
                else t("{0} is incomplete. Its details are in {1}, which is not in the same folder.", name, last),
            )
            return metadata.closeOnError {
                val end = ReadAheadSource.of(metadata)
                val details = Ps5Container.read(end)
                val header = details.header ?: throw UserException(t("{0} contains no package details.", last))
                create(end, details, header, container, name, last)
            }.also { source.close() }
        }

        private fun create(source: RandomSource, container: Ps5Container, header: Ps5ContainerHeader, opened: Ps5Container, name: String, metadataName: String): Ps5Package {
            if (container.find(EntryNames.PARAM_JSON) == null && container.find(EntryNames.PARAM_SFO) != null) throw UserException(t("{0} is a PS4 package.", name))
            return Ps5Package(source, container, header, opened, name, metadataName)
        }

        private fun nameOf(entry: Ps5ContainerEntry): String =
            entry.name?.ifEmpty { null }?.replace('\\', '/') ?: EntryNames.ofPs5(entry.id) ?: ".entry_${entry.id.toString(16).padStart(4, '0')}"
    }
}
