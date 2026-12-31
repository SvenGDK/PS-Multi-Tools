package com.psmultitools.core.formats

import com.psmultitools.core.Outcome
import com.psmultitools.core.OutcomeState
import com.psmultitools.core.imaging.DdsImage
import com.psmultitools.core.imaging.Picture
import com.psmultitools.core.imaging.Pictures
import com.psmultitools.core.imaging.smaller
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.Counts
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.FolderWriter
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.at
import com.psmultitools.core.io.describe
import com.psmultitools.core.io.walk
import com.psmultitools.core.net.ConsoleFtp
import com.psmultitools.core.net.FtpAddress
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import java.io.IOException

/** A resource file. [path] starts at the opened folder. */
class ResourceFile(val file: StorageFile, val path: String) {
    /** Folder for the extracted files below the output folder. */
    internal val target: String get() = FileNames.partsInside(path).let { parts -> (parts.dropLast(1) + FileNames.stem(parts.last())).joinToString("/") }
}

/**
 * What a page shows of an entry.
 * @property pictureFile A PNG or JPG file, which Android decodes itself.
 * @property picture A decoded texture.
 * @property text Text of a string table, XML, JSON or SVG file.
 * @property note Size of the picture or why there is no preview.
 * @property canPlay True for sounds that PcmReader can open.
 */
class ResourcePreview(val pictureFile: ByteArray? = null, val picture: Picture? = null, val text: String = "", val note: String = "", val canPlay: Boolean = false)

/** Finds, downloads, shows and extracts resource files (.rco) of PS Vita, PS4 and PS5. */
object ResourceFiles {
    /** Extracted files go to this folder below the output folder. */
    const val OUTPUT_FOLDER = "Converted"

    /** The resource files of the PS5 home screen. */
    const val CONSOLE_FOLDER = "/system_ex/vsh_asset"

    private const val EXTENSION = ".rco"
    private const val MAX_TEXT = 200_000
    private const val MAX_SIDE = 2048

    /** All resource files below a folder, sorted by path. */
    fun find(folder: StorageFolder, operation: Operation): List<ResourceFile> {
        val found = folder.walk(operation).mapNotNull { (path, entry) -> (entry as? StorageFile)?.takeIf { FileNames.extension(path) == EXTENSION }?.let { ResourceFile(it, path) } }
            .sortedBy { it.path.uppercase() }.toList()
        if (found.isEmpty()) throw UserException(t("There are no resource files (*.rco) in this folder."))
        return found
    }

    /** Files that were chosen one by one. Files with the same name get a number, because they come from different folders. */
    fun of(files: List<StorageFile>): List<ResourceFile> {
        val used = HashSet<String>()
        return files.sortedBy { it.name.uppercase() }.map { file ->
            val (stem, extension) = FileNames.split(file.name)
            ResourceFile(file, generateSequence(1) { it + 1 }.map { if (it == 1) file.name else "$stem ($it)$extension" }.first { used.add(it.lowercase()) })
        }
    }

    /** Downloads the resource files of the PS5 home screen over FTP. */
    fun download(address: FtpAddress, folder: StorageFolder, operation: Operation): Outcome {
        operation.begin(t("Connecting to the PS5"))
        return ConsoleFtp.connect(address, operation).use { console ->
            val files = console.list(CONSOLE_FOLDER, operation).filter { !it.isFolder && FileNames.extension(it.name) == EXTENSION }
            if (files.isEmpty()) throw UserException(t("There are no resource files in {0} on the console.", CONSOLE_FOLDER))
            val total = maxOf(1, files.sumOf { it.size }).toDouble()
            var done = 0L
            val saved = files.map { file ->
                operation.log(Texts.listOf(listOf(file.name, ByteSize.format(file.size))))
                val part = operation.part(done / total, minOf(1.0, (done + file.size) / total))
                done += file.size
                console.downloadFile(file.path, folder, FileNames.clean(file.name), part)
            }
            Outcome(t(files.size, "{0} resource file was downloaded.", "{0} resource files were downloaded.", files.size), files = saved)
        }
    }

    /** True when the output folder has extracted files of these resource files already. They would be replaced. */
    fun isExtracted(files: List<ResourceFile>, output: StorageFolder): Boolean = files.any { output.at("$OUTPUT_FOLDER/${it.target}") is StorageFolder }

    /** Names the damaged entries of an open file, or null when all are fine. */
    fun damageOf(file: RcoFile): String? = damageText(file.entries.filter { it.isDamaged }.map { it.path })

    private fun damageText(names: List<String>): String? =
        if (names.isEmpty()) null else t(names.size, "{0} part could not be read: {1}.", "{0} parts could not be read: {1}.", names.size, Texts.firstOf(names))

    /** Extracts some entries of an open file into a folder. */
    fun extract(file: RcoFile, entries: List<RcoEntry>, folder: StorageFolder, options: RcoOptions, operation: Operation): Outcome {
        val count = file.extract(folder, entries, options, operation)
        val damage = damageText(entries.filter { it.isDamaged }.map { it.path })
        return Outcome(Texts.sentences(t(count, "{0} file was extracted.", "{0} files were extracted.", count), damage), if (damage == null) OutcomeState.Good else OutcomeState.Warning, listOf(folder))
    }

    /** Extracts everything into a folder for each resource file. A damaged one does not stop the others. */
    fun extract(files: List<ResourceFile>, output: StorageFolder, options: RcoOptions, operation: Operation): Outcome {
        val folder = output.folder(OUTPUT_FOLDER)
        val writer = FolderWriter(folder)
        val damaged = ArrayList<String>()
        var count = 0
        var failed = 0
        files.forEachIndexed { index, item ->
            val part = operation.part(index.toDouble() / files.size, (index + 1.0) / files.size)
            try {
                val opened = RcoFile.open(item.file, part)
                val written = opened.extract(writer.folder(item.target), opened.entries, options, part)
                operation.log(Texts.titled(item.path, Counts.files(written)))
                count += written
                opened.entries.filter { it.isDamaged }.mapTo(damaged) { if (files.size == 1) it.path else "${item.target}/${it.path}" }
            } catch (error: UserException) {
                val reason = error.message.orEmpty()
                operation.log(if (item.path in reason) reason else Texts.titled(item.path, reason))
                failed++
            }
        }
        val text = t(count, "{0} file was extracted.", "{0} files were extracted.", count)
        if (failed == 0 && damaged.isEmpty()) return Outcome(text, files = listOf(folder))
        val problem = if (failed == 0) null else t(failed, "{0} resource file could not be read. See the log.", "{0} resource files could not be read. See the log.", failed)
        return Outcome(Texts.sentences(text, damageText(damaged), problem), if (failed == files.size) OutcomeState.Bad else OutcomeState.Warning, listOf(folder))
    }

    /** Never fails: the note tells why there is no preview. */
    fun preview(file: RcoFile, entry: RcoEntry): ResourcePreview = try {
        if (entry.isDamaged) throw UserException(RcoFile.damageOf(entry.name))
        when (entry.extension) {
            ".png", ".jpg" -> file.read(entry).let { data -> ResourcePreview(pictureFile = data, note = Pictures.sizeOf(data).let { "${it.width} x ${it.height}" }) }
            ".dds" -> DdsImage.decode(file.read(entry)).let { ResourcePreview(picture = it.smaller(MAX_SIDE), note = "${it.width} x ${it.height}") }
            ".cxml" -> ResourcePreview(text = cut(RcoDocument.parse(file.read(entry)).toXml()))
            ".json", ".xml", ".svg" -> ResourcePreview(text = cut(String(file.read(entry), Charsets.UTF_8).removePrefix("\uFEFF")))
            ".vag" -> ResourcePreview(note = t("Sounds in this format can be saved, but not played here."))
            ".wav", ".at9" -> ResourcePreview(note = t("Sound"), canPlay = true)
            else -> ResourcePreview(note = t("There is no preview for this kind of file."))
        }
    } catch (error: UserException) {
        ResourcePreview(note = t("No preview. {0}", describe(error)))
    } catch (error: IOException) {
        ResourcePreview(note = t("No preview. {0}", describe(error)))
    }

    private fun cut(text: String): String = if (text.length <= MAX_TEXT) text else text.take(MAX_TEXT) + "\n..."
}
