package com.psmultitools.core.discs

import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t

/** Where the tracks of a VCD file start, compared with the disc. */
enum class PopsGap(val seconds: Int, private val title: String, private val explanation: String) {
    AsOnDisc(0, mark("As on the disc"), mark("For all games that play the music at the right moment.")),
    Later(2, mark("2 seconds later (gap++)"), mark("If the music starts too early, for example with some disc images made by CDRWIN.")),
    Earlier(-2, mark("2 seconds earlier (gap--)"), mark("If the music starts too late.")),
    ;

    val label: String get() = t(title)

    val help: String get() = t(explanation)
}

/** Converts PS1 dumps to VCD files for POPS and back, with suggested names and the result in words. */
object PopsJobs {
    /** True for a file that is converted to BIN/CUE. All others become VCD files. */
    fun isVcd(name: String): Boolean = FileNames.extension(name) == ".vcd"

    /** Suggested name of the VCD file for a CUE sheet or BIN file. */
    fun vcdName(source: String): String = FileNames.stem(source) + ".VCD"

    /** Suggested name of the CUE sheet for a VCD file. */
    fun cueName(source: String): String = FileNames.stem(source) + ".cue"

    /** Files that [extract] would replace: the sheet, its BIN file or both. */
    fun existing(folder: StorageFolder, cueName: String): List<StorageFile> = listOf(cueName, BinMerger.binNameOf(cueName)).mapNotNull { folder.find(it) as? StorageFile }

    /** The name itself, or "Name (2).cue" when the sheet or its BIN file exists already. */
    fun freeCueName(folder: StorageFolder, cueName: String): String {
        val index = FolderIndex(folder)
        val stem = FileNames.stem(cueName)
        val names = sequenceOf("$stem.cue") + generateSequence(2) { it + 1 }.map { "$stem ($it).cue" }
        return names.first { index.existing(listOf(it, BinMerger.binNameOf(it))).isEmpty() }
    }

    /**
     * Creates a VCD file.
     * @param source CUE sheet or BIN file. Disc images with one BIN file per track work, too.
     * @param near The files next to the source.
     */
    fun create(source: StorageFile, near: Neighbours, folder: StorageFolder, name: String, options: PopsOptions, operation: Operation): JobOutcome {
        val sheet = CueSheet.open(source, near)
        operation.log(Texts.listOf(listOf(t(sheet.tracks.size, "{0} track", "{0} tracks", sheet.tracks.size), Msf.format(sheet.sectorCount))))
        val image = PopsImage.create(sheet, folder, name, options, operation)
        return JobOutcome(t("{0} is ready for POPS.", image.name), listOf(image))
    }

    /** Writes the CUE sheet and the BIN file of a VCD file. */
    fun extract(source: StorageFile, folder: StorageFolder, cueName: String, operation: Operation): JobOutcome {
        val files = PopsImage.extract(source, folder, cueName, operation)
        return JobOutcome(t("{0} and its CUE sheet are ready.", files.bins[0].name), listOf(files.cue) + files.bins)
    }
}
