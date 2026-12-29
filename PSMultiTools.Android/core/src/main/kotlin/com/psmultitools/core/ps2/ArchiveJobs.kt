package com.psmultitools.core.ps2

import com.psmultitools.core.discs.ExistingFiles
import com.psmultitools.core.discs.FolderIndex
import com.psmultitools.core.discs.JobOutcome
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.write
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t

private const val EXTRACTED = "_extracted"

/**
 * A file in the list of an archive.
 * @property path Path in the archive.
 * @property kind Letters that name the kind of the file, "" when the archive has none.
 * @property checksum Checksum as text.
 */
class ArchiveRow(val path: String, val kind: String, val size: Long, val checksum: String)

/** The jobs of the page for PAK archives, with suggested names and the results in words. */
object PakJobs {
    fun read(archive: StorageFile): List<ArchiveRow> = PakArchive.open(archive).use { pak -> pak.entries.map { ArchiveRow(it.path, it.ident, it.size, it.crc32Text) } }

    /** Suggested name of the folder for the files of an archive. */
    fun folderName(archive: String): String = FileNames.stem(archive) + EXTRACTED

    /** Suggested name for the manifest of an archive. */
    fun manifestName(archive: String): String = FileNames.stem(archive) + ".txt"

    /** Suggested name for the archive of a manifest. */
    fun archiveName(manifest: String): String = FileNames.stem(manifest) + ".pak"

    /**
     * Files in the folder that [extract] would replace, null when there are none.
     * @param selection Positions of the files to extract. Null means all.
     */
    fun existing(archive: StorageFile, folder: StorageFolder, selection: Set<Int>?, operation: Operation): ExistingFiles? =
        existing(PakArchive.open(archive).use { it.targets() }, folder, selection, operation)

    fun extract(archive: StorageFile, folder: StorageFolder, selection: Set<Int>?, operation: Operation): JobOutcome = PakArchive.open(archive).use { pak ->
        val errors = pak.extract(folder, operation, selection)
        val count = selection?.size ?: pak.entries.size
        // Names with ".." move the folder that the manifest refers to.
        val base = "${folder.location}/${pak.baseFolder}"
        if (pak.baseFolder.isNotEmpty()) operation.log(t("The names in the manifest start in {0}", base))
        val problem = if (errors == 0) {
            null
        } else {
            t(
                errors, "{0} of them has a wrong checksum. The archive is damaged. The log shows which one.",
                "{0} of them have a wrong checksum. The archive is damaged. The log shows which ones.", errors,
            )
        }
        JobOutcome(Texts.sentences(t(count, "{0} file was extracted.", "{0} files were extracted.", count), problem), listOf(folder), isWarning = errors > 0)
    }

    /** Saves the list that is needed to create the archive again. */
    fun saveManifest(archive: StorageFile, folder: StorageFolder, name: String): JobOutcome {
        val text = PakArchive.open(archive).use { it.createManifest() }
        val file = folder.write(name, PakArchive.encodeManifest(text))
        return JobOutcome(t("{0} was saved.", file.name), listOf(file))
    }

    /**
     * Creates an archive from a manifest.
     * @param source Folder with the files. The paths in the manifest start here.
     */
    fun create(manifest: StorageFile, source: StorageFolder, folder: StorageFolder, name: String, operation: Operation): JobOutcome {
        val sources = PakArchive.readManifest(manifest)
        val archive = PakArchive.create(sources, source, folder, name, operation)
        return JobOutcome(t(sources.size, "{0} with {1} file was created.", "{0} with {1} files was created.", archive.name, sources.size), listOf(archive))
    }

    internal fun existing(targets: List<String>, folder: StorageFolder, selection: Set<Int>?, operation: Operation): ExistingFiles? {
        operation.begin(t("Reading the file list"))
        val found = FolderIndex(folder, operation).existing(targets.filterIndexed { i, _ -> selection == null || i in selection })
        if (found.isEmpty()) return null
        val question = if (found.size == 1) {
            t("{0} is already in the output folder.", found[0].substringAfterLast('/'))
        } else {
            t(found.size, "{0} of these files is already in {1}.", "{0} of these files are already in {1}.", found.size, folder.location)
        }
        return ExistingFiles(found, question)
    }
}

/** The jobs of the page for STAR packages, with suggested names and the results in words. */
object StarJobs {
    fun read(archive: StorageFile): List<ArchiveRow> = StarArchive.read(archive).map { ArchiveRow(it.path, "", it.size, it.sha1) }

    /** Suggested name of the folder for the files of a package. */
    fun folderName(archive: String): String = PakJobs.folderName(archive)

    /** Suggested name for the package of a folder: "Update_extracted" becomes "Update.star". */
    fun archiveName(folder: String): String = (if (folder.endsWith(EXTRACTED, ignoreCase = true)) folder.dropLast(EXTRACTED.length) else folder).ifEmpty { folder } + ".star"

    /** Files in the folder that [extract] would replace, null when there are none. */
    fun existing(archive: StorageFile, folder: StorageFolder, selection: Set<Int>?, operation: Operation): ExistingFiles? =
        PakJobs.existing(StarArchive.targets(StarArchive.read(archive)), folder, selection, operation)

    fun extract(archive: StorageFile, folder: StorageFolder, selection: Set<Int>?, operation: Operation): JobOutcome {
        val count = StarArchive.extract(archive, folder, operation, selection)
        return JobOutcome(t(count, "{0} file was extracted and checked.", "{0} files were extracted and checked.", count), listOf(folder))
    }

    /** Writes a folder into a package. metadata.xml and install.txt belong directly in this folder. */
    fun create(source: StorageFolder, folder: StorageFolder, name: String, operation: Operation): JobOutcome {
        val (archive, count) = StarArchive.create(source, folder, name, operation)
        return JobOutcome(t(count, "{0} with {1} file was created.", "{0} with {1} files was created.", archive.name, count), listOf(archive))
    }
}
