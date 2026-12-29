package com.psmultitools.core.files

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.discs.CueSheet
import com.psmultitools.core.discs.DiscIds
import com.psmultitools.core.discs.DiscImage
import com.psmultitools.core.discs.Neighbours
import com.psmultitools.core.discs.openJoined
import com.psmultitools.core.formats.FileInspector
import com.psmultitools.core.formats.FileKind
import com.psmultitools.core.formats.SfoFile
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.u32le
import com.psmultitools.core.packages.NpPackage
import com.psmultitools.core.packages.NpPlatform
import com.psmultitools.core.packages.PbpContent
import com.psmultitools.core.packages.PbpFile
import com.psmultitools.core.packages.Ps4Package
import com.psmultitools.core.packages.Ps5DiscBackup
import com.psmultitools.core.packages.Ps5Package
import com.psmultitools.core.packages.ZipReader
import com.psmultitools.core.packages.closeOnError
import com.psmultitools.core.ps3.SplitFiles
import com.psmultitools.core.text.t
import java.io.EOFException

/** Reads packages of all consoles, PBP and VPK files, disc images and CUE sheets for [BackupFinder] and the library. */
object BackupFormats : BackupReader {
    private const val PSP_PROGRAM = "USRDIR/CONTENT/EBOOT.PBP"
    private const val PARAMETERS = "sce_sys/param.sfo"
    private const val ICON = "icon0.png"
    private const val MAX_PICTURE = 16 shl 20

    override fun kindOf(entry: StorageEntry, near: NearbyFiles?): FileKind = try {
        val parts = if (entry is StorageFile && near != null) partsOf(entry, near) else emptyList()
        val kind = FileInspector.identify(if (parts.size > 1) JoinedParts(parts) else entry)
        // The inspector does not know this old format for packed PSP discs, but the disc reader opens it.
        if (kind == FileKind.Unknown && entry is StorageFile && FileNames.extension(entry.name) == ".dax") FileKind.CompressedIso else kind
    } catch (_: UserException) {
        FileKind.Unknown
    }

    override fun readPackage(entry: StorageEntry, kind: FileKind, near: NearbyFiles?): BackupInfo = when (kind) {
        FileKind.Ps3Package, FileKind.PspPackage, FileKind.VitaPackage -> NpPackage.open(entry as StorageFile).use(::infoOf)
        FileKind.Ps4Package -> Ps4Package.open(entry as StorageFile).use { BackupInfo.ofPs4(it.readSfo(), it.contentId, it.titleId, it.kind.text, it.expectedSize - it.size) }
        FileKind.Ps5Package, FileKind.Ps5DiscBackup -> openPs5(entry, near).use(::infoOf)
        FileKind.Pbp -> PbpFile.open(entry as StorageFile).use { BackupInfo.ofPbp(it.readSfo(), it.discId, isPs1(it)) }
        FileKind.Archive -> BackupInfo.ofVpk(readFromVpk(entry as StorageFile, PARAMETERS)?.let(SfoFile::parse))
        else -> throw UserException(t("The file is damaged or is not a package."))
    }

    override fun readIcon(entry: StorageEntry, kind: FileKind, near: NearbyFiles?): ByteArray? = when (kind) {
        FileKind.Ps3Package, FileKind.PspPackage, FileKind.VitaPackage -> NpPackage.open(entry as StorageFile).use { content ->
            if (content.filesProblem != null) null
            else content.readFile(ICON, MAX_PICTURE) ?: content.readFile("sce_sys/$ICON", MAX_PICTURE) ?: readProgram(content) { it.read(ICON, MAX_PICTURE) }
        }
        FileKind.Ps4Package -> Ps4Package.open(entry as StorageFile).use { it.readFile(ICON, MAX_PICTURE) }
        FileKind.Ps5Package, FileKind.Ps5DiscBackup -> openPs5(entry, near).use { it.readIcon() }
        FileKind.Pbp -> PbpFile.open(entry as StorageFile).use { it.read(ICON, MAX_PICTURE) }
        FileKind.Archive -> readFromVpk(entry as StorageFile, "sce_sys/$ICON")
        else -> null
    }

    override fun openDisc(file: StorageFile, near: NearbyFiles?): DiscReader {
        val parts = partsOf(file, near)
        val image = if (parts.size > 1) parts.openJoined().closeOnError { DiscImage.open(it) } else DiscImage.open(file, neighboursOf(near))
        return ImageReader(image)
    }

    override fun readSheet(sheet: StorageFile, near: NearbyFiles): SheetFiles {
        val content = CueSheet.load(sheet, neighboursOf(near))
        val files = content.files.mapNotNull { file ->
            // The pause in front of a track can be in the file of the track before.
            content.tracks.firstOrNull { it.file == file || it.indexes.first().file == file }?.let { SheetFile(file, it.number) }
        }
        return SheetFiles(files, content.tracks.size, content.dataTrack != null)
    }

    override fun findDiscId(file: StorageFile, near: NearbyFiles?, wholeFile: Boolean, operation: Operation?): String? = DiscIds.find(file, neighboursOf(near), wholeFile, operation)

    private class ImageReader(private val image: DiscImage) : DiscReader {
        override val titleId: String? get() = DiscIds.read(image)

        override val isPs2: Boolean get() = DiscIds.isPs2(image)

        override val missingBytes: Long
            get() {
                // The first descriptor of the file system has the number of all sectors.
                val sectors = image.data.readUpTo(16L * DiscImage.SECTOR_SIZE + 80, 4)
                return if (sectors.size < 4) 0 else maxOf(0, sectors.u32le(0) * DiscImage.SECTOR_SIZE - image.data.size)
            }

        override fun hasFile(path: String): Boolean = image.fileExists(path)

        override fun readFile(path: String, maxSize: Int): ByteArray? = image.find(path)?.takeIf { !it.isFolder && it.size <= maxSize }?.let { image.readFile(path, maxSize) }

        override fun close() = image.close()
    }

    /** The parts of a split image as one file. The list of its folders can be in any of them. */
    private class JoinedParts(private val parts: List<StorageFile>) : StorageFile by parts[0] {
        override val size: Long get() = parts.sumOf { it.size }

        override fun open(): RandomSource = parts.openJoined()
    }

    private fun partsOf(file: StorageFile, near: NearbyFiles?): List<StorageFile> = if (SplitFiles.isPart(file.name)) SplitFiles.partsOf(file, neighboursOf(near)) else listOf(file)

    private fun neighboursOf(near: NearbyFiles?): Neighbours = if (near == null) Neighbours.None else Neighbours(near.folder, near.files)

    /** A package, or the package in the copy of a disc. */
    private fun openPs5(entry: StorageEntry, near: NearbyFiles?): Ps5Package = when (entry) {
        is StorageFile -> Ps5Package.open(entry, near?.folder)
        is StorageFolder -> {
            val list = Ps5DiscBackup.find(entry).firstOrNull() ?: throw UserException(t("There is no app.json with the parts of a package in this folder."))
            Ps5Package.open(Ps5DiscBackup.open(list).openPackage(), entry.name)
        }
    }

    private fun infoOf(content: Ps5Package): BackupInfo {
        if (content.param == null) throw BackupInfo.unreadablePs5(content.paramError)
        return BackupInfo.ofPs5(content.title, content.titleId, content.contentId, content.version, content.kind, content.requiredFirmware)
    }

    private fun infoOf(content: NpPackage): BackupInfo {
        val console = when (content.platform) {
            NpPlatform.Psp -> ConsoleId.PSP
            NpPlatform.Vita -> ConsoleId.Vita
            else -> ConsoleId.PS3
        }
        val missing = content.expectedSize - content.size
        val sfo = content.readSfo()
        if (console != ConsoleId.PSP) {
            return BackupInfo.ofNpPackage(console, content.titleId, content.contentId, content.isUpdate, content.systemVersion, sfo, content.filesProblem, missing, content.contentType)
        }
        // The parameters of the package are for the PS3. The ones of the program tell what kind of game it is and what the PSP needs for it.
        val program = readProgram(content) { it.readSfo() to isPs1(it) }
        val own = program?.first
        val info = BackupInfo.ofNpPackage(console, content.titleId, content.contentId, content.isUpdate, content.systemVersion, sfo ?: own, content.filesProblem, missing)
        val category = own?.text("CATEGORY") ?: info.category
        return info.copy(
            version = info.version.ifEmpty { own?.text("DISC_VERSION").orEmpty() }, firmware = info.firmware.ifEmpty { own?.text("PSP_SYSTEM_VER").orEmpty() },
            category = category, group = BackupGroups.ofPsp(category, program?.second == true, isPackage = true),
        )
    }

    /** Reads the program of a PSP game or PS1 classic in its package. Null when there is none or when the file is cut off. */
    private fun <T> readProgram(content: NpPackage, read: (PbpFile) -> T): T? = try {
        if (content.filesProblem == null) content.openFile(PSP_PROGRAM)?.let { PbpFile.open(it, "EBOOT.PBP") }?.use(read) else null
    } catch (_: UserException) {
        null
    } catch (_: EOFException) {
        null
    }

    private fun isPs1(file: PbpFile): Boolean = file.content == PbpContent.Ps1Disc || file.content == PbpContent.Ps1Discs

    /** A small file of a VPK file, which is a ZIP archive. */
    private fun readFromVpk(file: StorageFile, name: String): ByteArray? = file.open().use { source ->
        val archive = ZipReader(source)
        archive.items.firstOrNull { it.name == name && it.size in 1..MAX_PICTURE }?.let(archive::read)
    }
}
