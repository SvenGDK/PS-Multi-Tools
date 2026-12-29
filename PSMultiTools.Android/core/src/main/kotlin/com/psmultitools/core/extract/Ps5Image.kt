// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GPL-3.0
package com.psmultitools.core.extract

import com.psmultitools.core.io.FolderWriter
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.PendingFile
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.quietly
import com.psmultitools.core.io.readFully
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.requireSpace
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import java.io.Closeable
import java.io.EOFException

/** The game files of a PS5 package. Fake-signed packages can be opened without their passcode, all others for debug mode need the one of their creator. */
class Ps5Image internal constructor(private val opened: Ps5Files, private val source: RandomSource?) : Closeable {
    private val packedFiles = opened.tree.files.sortedBy { it.path }

    /** All files, sorted by path. */
    val files: List<PackedFile> = packedFiles.map { PackedFile(it.path, it.contentSize) }

    /** Folders without any content. */
    val emptyFolders: List<String> = opened.tree.emptyFolders.sorted()

    /** Bytes that all files need. */
    val totalSize: Long = files.sumOf { it.size }

    init {
        if ((1 until files.size).any { files[it].path == files[it - 1].path }) {
            throw DamagedImageException(t(mark("LibProsperoPkg", "The file system of the package is damaged. It has two files with the same name.")))
        }
    }

    /**
     * Writes files and returns how many there are. Existing files are replaced.
     * @param selection Paths of [files], null for all of them and the empty folders.
     */
    fun extract(folder: StorageFolder, operation: Operation, selection: Collection<String>? = null): Int {
        val wanted = selection?.toHashSet()
        val chosen = packedFiles.filter { wanted == null || it.path in wanted }
        val total = chosen.sumOf { it.contentSize }
        folder.requireSpace(total)
        val writer = FolderWriter(folder)
        if (wanted == null) emptyFolders.forEach { writer.folder(it) }
        val extraction = run(chosen, maxOf(1, total), operation) { writer.create(it.path) }
        operation.report(1, 1)
        if (extraction.unreadable.isEmpty()) return extraction.written
        // All other files are there. The user still has to know that some are missing.
        throw UserException(t(
            mark(
                "LibProsperoPkg",
                "{0} of {1} files cannot be read. The package was built with an old version of LibProsperoPkg that did not store how they are packed. " +
                    "All other files were extracted. Missing: {2}",
            ),
            extraction.unreadable.size, chosen.size, extraction.unreadable.joinToString(", "),
        ))
    }

    /** Writes one file with another name. */
    fun extractFile(path: String, folder: StorageFolder, name: String, operation: Operation): StorageFile {
        val file = find(path)
        folder.requireSpace(file.contentSize)
        val extraction = run(listOf(file), maxOf(1, file.contentSize), operation) { folder.create(name) }
        return extraction.lastFile ?: throw unreadable(path)
    }

    /** The first bytes of a file, less when it is smaller. Reads and decompresses only this part. */
    fun readStart(path: String, count: Int): ByteArray {
        val file = find(path)
        return try {
            val content = opened.open(file)
            try {
                content.readUpTo(0, count)
            } finally {
                quietly { content.close() }
            }
        } catch (_: UnreadableFileException) {
            throw unreadable(path)
        } catch (error: EOFException) {
            throw UserException(t(mark("LibProsperoPkg", "{0} is not completely in the package."), path), error)
        }
    }

    /** The complete content of a file, for example of a picture. */
    fun readFile(path: String, operation: Operation, maxSize: Int = 64 shl 20): ByteArray {
        val file = find(path)
        val content = try {
            opened.open(file)
        } catch (_: UnreadableFileException) {
            throw unreadable(path)
        }
        try {
            if (content.size > maxSize) throw UserException(t("The file is too large."))
            val data = ByteArray(content.size.toInt())
            for (position in data.indices step READ_SIZE) {
                operation.report(position.toLong(), content.size, t("Extracting {0}", path))
                content.readFully(position.toLong(), data, position, minOf(READ_SIZE, data.size - position))
            }
            return data
        } catch (_: UnreadableFileException) {
            throw unreadable(path)
        } catch (error: EOFException) {
            throw UserException(t(mark("LibProsperoPkg", "{0} is not completely in the package."), path), error)
        } finally {
            quietly { content.close() }
        }
    }

    override fun close() {
        opened.close()
        source?.close()
    }

    private fun run(files: List<PfsFile>, total: Long, operation: Operation, create: (PackedSource) -> PendingFile): ParallelExtraction {
        val extraction = ParallelExtraction(operation, total, create)
        // Files that are compressed on their own tell their size at their start.
        extraction.run(files.map { file -> PackedSource(file.path, file.size.takeIf { !file.isCompressed }, file.start) { opened.open(file) } })
        return extraction
    }

    private fun find(path: String): PfsFile {
        val number = packedFiles.binarySearchBy(path) { it.path }
        return packedFiles.getOrNull(number) ?: throw UserException(t(mark("LibProsperoPkg", "The package has no file '{0}'."), path))
    }

    private fun unreadable(path: String) =
        UserException(t(mark("LibProsperoPkg", "{0} cannot be read. The package was built with an old version of LibProsperoPkg that did not store how its data is packed."), path))

    companion object {
        private const val READ_SIZE = 1 shl 20

        /**
         * Opens the image of a package. Fails with a clear message when its files cannot be read.
         * @param neighbours The folder of the package. The first part of a split package takes its details from the part "_sc.pkg" there.
         */
        fun open(file: StorageFile, passcode: String, operation: Operation, neighbours: StorageFolder? = null): Ps5Image {
            val source = file.open()
            try {
                return operation.watch(source) {
                    Ps5Container.open(source, file.name, neighbours).use { container -> open(source, container, passcode, operation, isOwner = true) }
                }
            } catch (error: Exception) {
                quietly { source.close() }
                throw error
            }
        }

        /** @param isOwner True when closing the image closes the package, too. */
        internal fun open(source: RandomSource, container: Ps5Container, passcode: String, operation: Operation, isOwner: Boolean): Ps5Image {
            if (passcode.length != PackageKeys.PASSCODE_LENGTH) throw UserException(t("The passcode needs 32 characters."))
            if (container.type == Ps5Type.Metadata) throw UserException(t("This package contains only metadata, no game files."))
            if (container.type == Ps5Type.Retail) throw UserException(t("The game files of store packages are encrypted with a key that only a console has. They cannot be extracted."))
            operation.begin(t("Opening the image"))
            val opened = try {
                Ps5ImageOpener(source, container, passcode, operation).open()
            } catch (error: RuntimeException) {
                throw if (isDamage(error)) DamagedImageException(t(mark("LibProsperoPkg", "The file system of the package is damaged.")), error) else error
            }
            try {
                return Ps5Image(opened, source.takeIf { isOwner })
            } catch (error: Exception) {
                opened.close()
                throw error
            }
        }
    }
}
