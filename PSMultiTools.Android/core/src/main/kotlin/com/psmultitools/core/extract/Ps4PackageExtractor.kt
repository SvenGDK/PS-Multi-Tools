// Ported from LibOrbisPkg, Copyright (c) 2018-2020 Maxton. License: LGPL-3.0
package com.psmultitools.core.extract

import com.psmultitools.core.formats.SfoFile
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.FolderWriter
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.quietly
import com.psmultitools.core.io.requireSpace
import com.psmultitools.core.text.t
import java.io.Closeable

/** How the extracted files are arranged. */
enum class Ps4ExtractLayout {
    /** One folder as the console uses it, with the metadata in sce_sys. Emulators and the library read it. */
    Application,

    /** Two folders as the PS4 publishing tools create them: Image0 with the files, Sc0 with the metadata. */
    ImageAndSystem,
}

/** Extracts fake packages, homebrew and packages whose passcode is known. */
class Ps4PackageExtractor private constructor(private val source: RandomSource, name: String, passcode: String?, operation: Operation) : Closeable {
    private val container = Ps4Container.read(source, name)
    private val keys: Ps4Keys
    private val image: ZlibImage?
    private val packedFiles: List<PfsFile>
    private val folders: List<String>
    private val systemEntries = container.entries.filter { it.id >= FIRST_FILE }

    /** The name in the param.sfo, or the content ID when there is none. */
    val title: String

    init {
        if (source.size < container.size) {
            throw UserException(t("The package is incomplete: {0} of {1}. Merge the parts of a split package first.", ByteSize.format(source.size), ByteSize.format(container.size)))
        }
        keys = Ps4Keys(source, container, passcode)
        val sfo = container.find(PackageEntry.PARAM_SFO)?.takeIf { !it.isEncrypted && it.size <= MOST_SFO_BYTES && it.fitsInto(source) }?.let { SfoFile.tryParse(it.read(source)) }
        title = sfo?.text("TITLE").orEmpty().ifEmpty { container.contentId }
        image = if (container.imageSize == 0L) null else openImage(operation)
        val tree = try {
            image?.let { PfsImage.read(it, PfsSuperblock.read(it, 0, PfsSuperblock.PS4), operation) }
        } catch (error: Exception) {
            image?.close()
            throw error
        }
        packedFiles = tree?.files.orEmpty().sortedBy { it.path }
        folders = tree?.folders.orEmpty()
    }

    val contentId: String get() = container.contentId

    /** True for packages that were not finished by Sony: fake packages and homebrew. */
    val isFake: Boolean get() = container.isFake

    /** The files in the image, without the metadata, sorted by path. */
    val imageFiles: List<PackedFile> = packedFiles.map { PackedFile(it.path, it.size) }

    /** The metadata files. Their paths start with "sce_sys/", also when the files are extracted in another layout. */
    val systemFiles: List<PackedFile> = systemEntries.map { PackedFile(pathOf(it), it.size) }

    /** All files of the package. */
    val files: List<PackedFile> = (imageFiles + systemFiles).distinctBy { it.path }

    /** Bytes that all files need. */
    val totalSize: Long = files.sumOf { it.size }

    /**
     * Writes the files and returns how many there are. Existing files are replaced.
     * @param selection Paths of [files], null for all of them and the empty folders.
     */
    fun extract(folder: StorageFolder, layout: Ps4ExtractLayout, operation: Operation, selection: Collection<String>? = null): Int {
        val wanted = selection?.toHashSet()
        val imageFiles = packedFiles.filter { wanted == null || it.path in wanted }
        val entries = systemEntries.filter { wanted == null || pathOf(it) in wanted }
        val total = maxOf(1, imageFiles.sumOf { it.size } + entries.sumOf { it.size })
        folder.requireSpace(total)

        val writer = FolderWriter(folder)
        val imageFolder = if (layout == Ps4ExtractLayout.Application) "" else "Image0/"
        val systemFolder = if (layout == Ps4ExtractLayout.Application) "$SYSTEM_FOLDER/" else "Sc0/"
        if (wanted == null) {
            for (path in folders) {
                operation.throwIfCancelled()
                writer.folder(imageFolder + path)
            }
        }
        val extraction = ParallelExtraction(operation, total) { writer.create(imageFolder + it.path) }
        image?.let { image -> extraction.run(imageFiles.map { file -> PackedSource(file.path, file.size, file.start) { file.open(image) } }) }

        var done = extraction.done
        var count = extraction.written
        for (entry in entries) {
            operation.report(done, total, t("Extracting {0}", entry.name))
            val key = if (entry.isEncrypted) keys.of(entry) else null
            if (entry.isEncrypted && key == null) {
                operation.log(t("{0} is left out: it is encrypted and only the passcode opens it.", entry.name))
            } else {
                writer.create(systemFolder + entry.name).use { file ->
                    entry.copyTo(file.target, source, key, PackageKeys.SHA256, operation)
                    file.commit()
                }
                count++
            }
            done += entry.size
        }
        operation.report(1, 1)
        return count
    }

    override fun close() {
        image?.close()
        source.close()
    }

    private fun openImage(operation: Operation): ZlibImage {
        val stored = ImageRange(source, container.imageOffset, container.imageSize)
        val superblock = PfsSuperblock.read(stored, 0, PfsSuperblock.PS4)
        val outer = if (superblock.isEncrypted) {
            val (dataKey, tweakKey) = PackageKeys.ofImage(keys.image, superblock.seed, container.hasNewKeys)
            EncryptedImage(stored, dataKey, tweakKey, superblock.blockSize / EncryptedImage.SECTOR_SIZE)
        } else {
            stored
        }
        val packed = PfsImage.read(outer, superblock, operation).file("pfs_image.dat") ?: throw UserException(t("The package contains no file system image."))
        return ZlibImage.openPs4(packed.open(outer))
    }

    companion object {
        const val PASSCODE_LENGTH = PackageKeys.PASSCODE_LENGTH
        private const val SYSTEM_FOLDER = "sce_sys"

        /** Entries with smaller numbers are tables and keys of the container. */
        private const val FIRST_FILE = 0x400L
        private const val MOST_SFO_BYTES = 4L shl 20

        /**
         * Opens a package. Fails with a clear message when it needs a passcode or when the passcode is wrong.
         * @param passcode 32 characters, or empty for fake packages.
         */
        fun open(file: StorageFile, passcode: String? = null, operation: Operation = Operation()): Ps4PackageExtractor {
            val source = file.open()
            try {
                return operation.watch(source) { Ps4PackageExtractor(it, file.name, passcode, operation) }
            } catch (error: Exception) {
                quietly { source.close() }
                throw if (isDamage(error)) UserException(t("{0} is damaged or has an unknown format.", file.name), error) else error
            }
        }

        private fun pathOf(entry: PackageEntry) = "$SYSTEM_FOLDER/${entry.name}"
    }
}
