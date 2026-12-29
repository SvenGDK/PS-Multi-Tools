// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GPL-3.0
package com.psmultitools.core.extract

import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.Counts
import com.psmultitools.core.io.FolderWriter
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.quietly
import com.psmultitools.core.io.requireSpace
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import java.io.Closeable

/**
 * What is taken out of a PS5 package.
 * @property passcode The 32 characters of the creator. Needed for the game files and for licenses and network files.
 * @property withGameFiles The files of the app. Only possible for packages for debug mode. Null takes them when it is possible.
 * @property withInstallationData Tables for the installer (sce_suppl), as the publishing tools extract them.
 */
class Ps5ExtractOptions(val passcode: String = "0".repeat(PackageKeys.PASSCODE_LENGTH), val withGameFiles: Boolean? = null, val withInstallationData: Boolean = false)

/**
 * @property files Number of written files.
 * @property encrypted Names of entries that cannot be read with the passcode. They are saved as they are stored.
 */
class Ps5ExtractResult(val files: Int, val encrypted: List<String>)

/** Extracts PS5 packages into the folder layout of an app: game files, sce_sys with param.json and pictures, sce_suppl. */
class Ps5PackageExtractor private constructor(private val source: RandomSource, name: String, private val options: Ps5ExtractOptions, neighbours: StorageFolder?, operation: Operation) : Closeable {
    private val container = Ps5Container.open(source, name, neighbours)
    private val image: Ps5Image?
    private val isPasscode: Boolean
    private val installation: InstallationData?

    /** The metadata files. */
    private val entries = container.entries.filter { !it.isTable }

    init {
        var opened: Ps5Image? = null
        try {
            operation.log(Texts.listOf(listOf(container.title, container.contentId)))
            if (options.withGameFiles ?: (container.type == Ps5Type.Debug)) opened = Ps5Image.open(source, container, options.passcode, operation, isOwner = false)
            isPasscode = container.isPasscode(options.passcode)
            // Packages of the store have the installation data in encrypted form.
            val hasInstallation = options.withInstallationData && container.type == Ps5Type.Debug && !container.isNeighbour
            installation = if (hasInstallation) InstallationData.read(source, container.end) else null
        } catch (error: Exception) {
            opened?.close()
            quietly { container.close() }
            throw error
        }
        image = opened
    }

    val contentId: String get() = container.contentId

    /** The title in param.json, else the title ID. */
    val title: String get() = container.title

    /** False when the game files are left out, because only a console can read them or because the package has none. */
    val hasGameFiles: Boolean get() = image != null

    /** All files that can be written: the game files, the metadata in "sce_sys" and the installation data in "sce_suppl". Entries that only a console can read are in "encrypted". */
    val files: List<PackedFile> =
        (image?.files.orEmpty() + entries.map { PackedFile(pathOf(it), it.size) } + installation?.files.orEmpty().map { PackedFile(pathOf(it), it.size) }).distinctBy { it.path }

    /** Bytes that all files need. */
    val totalSize: Long = files.sumOf { it.size }

    /**
     * Writes the files. Existing files are replaced.
     * @param selection Paths of [files], null for all of them and the empty folders.
     */
    fun extract(folder: StorageFolder, operation: Operation, selection: Collection<String>? = null): Ps5ExtractResult {
        val wanted = selection?.toHashSet()
        val chosen = files.filter { wanted == null || it.path in wanted }
        folder.requireSpace(chosen.sumOf { it.size })
        val gameFiles = image?.files.orEmpty().filter { wanted == null || it.path in wanted }
        if (gameFiles.isNotEmpty()) operation.log(Texts.listOf(listOf(Counts.files(gameFiles.size), ByteSize.format(gameFiles.sumOf { it.size }))))

        val writer = FolderWriter(folder)
        val encrypted = ArrayList<String>()
        var count = 0
        val metadata = if (gameFiles.isEmpty()) operation else operation.part(0.0, 0.02)
        val chosenEntries = entries.filter { wanted == null || pathOf(it) in wanted }
        val total = maxOf(1, chosenEntries.sumOf { it.size })
        var done = 0L
        for (entry in chosenEntries) {
            metadata.report(done, total, t("Extracting {0}", entry.name))
            val path = pathOf(entry)
            if (isLocked(entry)) {
                encrypted.add(entry.name)
                operation.log(t("{0} is encrypted for the console. It is saved as it is: {1}/{2}", entry.name, ENCRYPTED_FOLDER, path.substringAfter('/')))
            }
            writer.create(path).use { file ->
                entry.copyTo(file.target, container.file, if (entry.isEncrypted && isPasscode) container.keyOf(entry, options.passcode) else null, PackageKeys.SHA3, operation)
                file.commit()
            }
            done += entry.size
            count++
        }
        for (member in installation?.files.orEmpty()) {
            val path = pathOf(member)
            if (wanted != null && path !in wanted) continue
            metadata.report(done, total, t("Extracting {0}", path))
            writer.create(path).use { file ->
                installation!!.copyTo(file.target, member, operation)
                file.commit()
            }
            count++
        }
        // The game files are the last ones, because some of them cannot be read in packages of old versions of LibProsperoPkg.
        if (image != null) count += image.extract(folder, operation.part(0.02, 1.0), selection)
        operation.report(1, 1)
        return Ps5ExtractResult(count, encrypted)
    }

    override fun close() {
        image?.close()
        container.close()
        source.close()
    }

    /** The passcodes of store packages are not known. */
    private fun isLocked(entry: PackageEntry): Boolean = entry.isEncrypted && !isPasscode

    private fun pathOf(entry: PackageEntry): String = if (isLocked(entry)) "$ENCRYPTED_FOLDER/${container.fileName}_${entry.id.toString(16).uppercase()}" else "sce_sys/${entry.name}"

    private fun pathOf(member: InstallationData.Member): String = "sce_suppl/${member.path}"

    companion object {
        /** Entries that only a console can read are saved here. */
        private const val ENCRYPTED_FOLDER = "encrypted"

        /**
         * Opens a package. The passcode is checked, so nothing is written with a wrong one.
         * @param neighbours The folder of the package. The first part of a split package takes its details from the part "_sc.pkg" there.
         */
        fun open(file: StorageFile, options: Ps5ExtractOptions, operation: Operation, neighbours: StorageFolder? = null): Ps5PackageExtractor {
            val source = file.open()
            try {
                return operation.watch(source) { Ps5PackageExtractor(source, file.name, options, neighbours, operation) }
            } catch (error: Exception) {
                quietly { source.close() }
                throw error
            }
        }
    }
}
