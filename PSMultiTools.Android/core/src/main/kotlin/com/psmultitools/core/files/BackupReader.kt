package com.psmultitools.core.files

import com.psmultitools.core.formats.FileKind
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import java.io.Closeable

/** The files next to a file. They are listed already, because asking the drive again and again takes long on Android. */
class NearbyFiles(val folder: StorageFolder, val files: List<StorageFile>)

/** A file of a CUE sheet and the number of its first track. */
class SheetFile(val file: StorageFile, val track: Int)

/**
 * The files of a CUE sheet in their order, and the number of tracks of the disc.
 * @property hasData False for audio CDs.
 */
class SheetFiles(val files: List<SheetFile>, val trackCount: Int, val hasData: Boolean = true)

/** An open disc image. */
interface DiscReader : Closeable {
    /** Title ID of a PS1 or PS2 disc such as SLES-01234, null when the disc has none. */
    val titleId: String?

    /** True when the disc starts a PS2 program. */
    val isPs2: Boolean

    /** How many bytes are missing at the end of the image, for example after an interrupted copy. */
    val missingBytes: Long get() = 0

    /** True when the disc has a file with this path. */
    fun hasFile(path: String): Boolean

    /** The content of a small file by its path, null when the disc does not have it. */
    fun readFile(path: String, maxSize: Int): ByteArray?
}

/**
 * Opens packages and disc images for [BackupFinder] and the library. Extracted games are read without it.
 * All functions are called from several threads at the same time. For files that cannot be read they throw a UserException or an IOException, only [kindOf] never does.
 */
interface BackupReader {
    /**
     * What a file or folder is.
     * @param near The other parts of a split image are here.
     */
    fun kindOf(entry: StorageEntry, near: NearbyFiles?): FileKind

    /**
     * The details of a package of any console, of a PBP or VPK file, or of the folder with the copy of a PS5 disc. The functions of [BackupInfo] make them.
     * @param near The other parts of a split package are here. Null when the folder of the entry is not known.
     */
    fun readPackage(entry: StorageEntry, kind: FileKind, near: NearbyFiles?): BackupInfo

    /** The icon of a package as PNG, JPG or DDS, null when there is none. */
    fun readIcon(entry: StorageEntry, kind: FileKind, near: NearbyFiles?): ByteArray?

    /** Opens a disc image or a CUE sheet, whose files are in [near]. */
    fun openDisc(file: StorageFile, near: NearbyFiles?): DiscReader

    /** Reads which files belong to a CUE sheet. */
    fun readSheet(sheet: StorageFile, near: NearbyFiles): SheetFiles

    /** Searches a damaged or unusual disc image for the line with the title ID. With [wholeFile] the complete image is read, which takes a while. */
    fun findDiscId(file: StorageFile, near: NearbyFiles?, wholeFile: Boolean, operation: Operation?): String?
}
