package com.psmultitools.core.discs

import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.copyTo
import com.psmultitools.core.io.requireSpace
import com.psmultitools.core.io.write
import com.psmultitools.core.text.t

/** A new CUE sheet with its BIN files. */
class BinCue(val cue: StorageFile, val bins: List<StorageFile>)

/** Joins the BIN files of a dump into one file, or splits it into one file per track. */
object BinMerger {
    /**
     * Writes one BIN file with a new CUE sheet. The result is the same as that of binmerge.
     * @param sheet Sheet with one or several BIN files.
     * @param cueName Name of the new sheet. The BIN file gets the same name.
     */
    fun merge(sheet: CueSheet, folder: StorageFolder, cueName: String, operation: Operation): BinCue {
        check(sheet)
        val binName = binNameOf(cueName)
        requireOtherFiles(folder, listOf(binName, cueName), sheet.allFiles)

        val sectorSize = sheet.tracks[0].sectorSize
        val starts = HashMap<StorageFile, Long>()
        var total = 0L
        for (file in sheet.files) {
            starts[file] = total / sectorSize
            val length = file.size
            if (length % sectorSize != 0L && file != sheet.files.last()) {
                throw UserException(t("The size of {0} is not a multiple of {1} bytes. The file is incomplete.", file.name, sectorSize))
            }
            total += length
        }
        val text = StringBuilder("FILE \"$binName\" BINARY\r\n")
        for (track in sheet.tracks) text.appendTrack(track) { starts.getValue(it.file) + it.sector }

        folder.requireSpace(total)
        var done = 0L
        val bin = folder.write(binName) { output ->
            for (file in sheet.files) {
                file.open().use { input ->
                    input.copyTo(output, operation, doneBefore = done, total = total, status = t("Adding {0}", file.name))
                    done += input.size
                }
            }
        }
        return BinCue(folder.write(cueName, text.toString().toByteArray()), listOf(bin))
    }

    /**
     * Writes one BIN file per track with a new CUE sheet, named as in the Redump database.
     * @param cueName Name of the new sheet. The BIN files start with the same name.
     * @param subfolder Name of a folder in [folder] that is created for the files. Null writes them into [folder] itself.
     */
    fun split(sheet: CueSheet, folder: StorageFolder, cueName: String, operation: Operation, subfolder: String? = null): BinCue {
        check(sheet)
        if (sheet.files.size > 1) throw UserException(t("{0} already has one file per track.", sheet.name))
        val stem = FileNames.stem(cueName)
        val names = sheet.tracks.map { trackFileName(stem, it.number, sheet.tracks.size) }
        (if (subfolder == null) folder else folder.find(subfolder) as? StorageFolder)?.let { requireOtherFiles(it, names + cueName, sheet.allFiles) }

        val text = StringBuilder()
        val written = mutableListOf<StorageFile>()
        return sheet.files[0].open().use { input ->
            folder.requireSpace(input.size)
            val target = if (subfolder == null) folder else folder.folder(subfolder)
            sheet.tracks.forEachIndexed { i, track ->
                val first = track.indexes[0].sector
                val start = track.offset - (track.start.sector - first).toLong() * track.sectorSize
                // The last track takes everything up to the end of the file.
                val length = if (i + 1 < sheet.tracks.size) (track.start.sector - first + track.sectorCount).toLong() * track.sectorSize else input.size - start
                text.append("FILE \"${names[i]}\" BINARY\r\n")
                text.appendTrack(track) { (it.sector - first).toLong() }
                written += target.write(names[i]) { output -> input.copyTo(output, operation, start, length, start, input.size, t("Writing {0}", names[i])) }
            }
            BinCue(target.write(cueName, text.toString().toByteArray()), written)
        }
    }

    /** "Name.bin" for one track, "Name (Track 1).bin" up to nine tracks, "Name (Track 01).bin" above. */
    fun trackFileName(name: String, track: Int, count: Int): String =
        if (count == 1) "$name.bin" else "$name (Track ${track.toString().padStart(if (count > 9) 2 else 1, '0')}).bin"

    /** The BIN file that belongs to a new sheet. */
    internal fun binNameOf(cueName: String): String = FileNames.stem(cueName) + ".bin"

    /** Stops before a new file takes the place of one that is still read. */
    internal fun requireOtherFiles(folder: StorageFolder, names: List<String>, sources: List<StorageFile>) {
        if (names.any { folder.wouldReplace(it, sources) }) throw UserException(t("The new files would have the same names as the source files. Choose another name or folder."))
    }

    /** The lines of a track. Gaps that are not in the files move all following tracks, so they must not get lost. */
    private fun StringBuilder.appendTrack(track: CueTrack, position: (CueIndex) -> Long) {
        append("  TRACK ${two(track.number)} ${track.modeText}\r\n")
        if (track.pregap > 0) append("    PREGAP ${Msf.format(track.pregap)}\r\n")
        for (index in track.indexes) append("    INDEX ${two(index.number)} ${Msf.format(position(index))}\r\n")
        if (track.postgap > 0) append("    POSTGAP ${Msf.format(track.postgap)}\r\n")
    }

    private fun check(sheet: CueSheet) {
        if (sheet.tracks.any { it.fileType != CueFileType.Binary }) throw UserException(t("{0} contains tracks that are not BIN files. Only BIN files can be merged or split.", sheet.name))
        if (sheet.tracks.distinctBy { it.sectorSize }.size > 1) throw UserException(t("{0} mixes tracks with different sector sizes. They cannot be stored in one BIN file.", sheet.name))
    }
}

/** A number with at least two digits. */
internal fun two(number: Int): String = number.toString().padStart(2, '0')
