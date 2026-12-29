package com.psmultitools.core.discs

import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.describe
import com.psmultitools.core.io.write
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import java.io.IOException

/** What [DiscConverter] does with CUE sheets. */
enum class DiscConvertTask(private val title: String, private val explanation: String, private val button: String) {
    Export(mark("Tracks to ISO and WAV"), mark("Writes every track into its own file: data as ISO, sound as WAV."), mark("Convert")),
    Merge(mark("Merge into one BIN"), mark("Joins disc images that have one BIN file per track and writes a new CUE sheet."), mark("Merge")),
    Split(mark("Split into tracks"), mark("Writes one BIN file per track, named as in the Redump database."), mark("Split")),
    Toc(mark("Create TOC"), mark("Writes the TOC file that the PS1 emulator of the PS4 needs next to a BIN file."), mark("Create TOC")),
    ;

    val label: String get() = t(title)

    val help: String get() = t(explanation)

    /** Text of the button that starts the task. */
    val action: String get() = t(button)
}

/**
 * A disc image to convert.
 * @property source CUE sheet, or a BIN file. A BIN file without a CUE sheet counts as one data track.
 * @property near The files next to the source.
 * @property folder Folder for the new files.
 */
class DiscConvertJob(val source: StorageFile, val near: Neighbours, val folder: StorageFolder)

/** Converts BIN/CUE dumps: tracks to ISO and WAV, all tracks into one BIN and back, TOC for the PS4. */
class DiscConverter(val task: DiscConvertTask, private val data: DataTrackOutput = DataTrackOutput.Iso, private val audio: AudioTrackOutput = AudioTrackOutput.Wave) {
    /** Files that the jobs would replace, null when there are none. A sheet that cannot be read is left out here, its error comes when it is converted. */
    fun existing(jobs: List<DiscConvertJob>, operation: Operation): ExistingFiles? {
        check()
        operation.begin(t("Reading the file list"))
        val folders = HashMap<StorageFolder, FolderIndex>()
        val found = mutableListOf<Pair<StorageFolder, String>>()
        for (job in jobs) {
            val targets = try {
                targets(CueSheet.open(job.source, job.near), FileNames.stem(job.source.name), keepBoth = false)
            } catch (error: Exception) {
                if (!isExpected(error)) throw error
                continue
            }
            folders.getOrPut(job.folder) { FolderIndex(job.folder, operation) }.existing(targets).mapTo(found) { job.folder to it }
        }
        val (folder, path) = found.firstOrNull() ?: return null
        val name = path.substringAfterLast('/')
        val question = if (found.size == 1) {
            t("{0} is already in {1}.", name, if ('/' in path) "${folder.location}/${path.substringBeforeLast('/')}" else folder.location)
        } else {
            t(found.size, "{0} file with one of these names already exists, for example {1}.", "{0} files with these names already exist, for example {1}.", found.size, name)
        }
        return ExistingFiles(found.map { it.second }, question)
    }

    /**
     * Converts one or several disc images. When there are several, one that fails does not stop the others.
     * @param keepBoth Gives the new files other names when files with their names exist. Otherwise those are replaced.
     */
    fun run(jobs: List<DiscConvertJob>, operation: Operation, keepBoth: Boolean = false): JobOutcome {
        check()
        val files = mutableListOf<StorageFile>()
        val problems = mutableListOf<String>()
        jobs.forEachIndexed { i, job ->
            if (jobs.size > 1) operation.log("${job.source.name}:")
            try {
                files += convert(job, keepBoth, operation.part(i.toDouble() / jobs.size, (i + 1.0) / jobs.size))
            } catch (error: Exception) {
                if (jobs.size == 1 || !isExpected(error)) throw error
                problems += describe(error)
                operation.log(t("Error: {0}", problems.last()))
            }
        }
        if (jobs.size == 1) return JobOutcome(doneText(), files)
        if (problems.isEmpty()) return JobOutcome(t(jobs.size, "{0} file was converted.", "{0} files were converted.", jobs.size), files)
        val good = jobs.size - problems.size
        val reason = if (problems.size == 1) problems[0] else t(problems.size, "{0} failed. The log shows the reason.", "{0} failed. The log shows the reasons.", problems.size)
        val message = Texts.sentences(t(good, "{0} of {1} files was converted.", "{0} of {1} files were converted.", good, jobs.size), reason)
        return JobOutcome(message, files, isWarning = good > 0, isError = good == 0)
    }

    private fun check() {
        if (task == DiscConvertTask.Export && data == DataTrackOutput.None && audio == AudioTrackOutput.None) throw UserException(t("Choose at least one kind of tracks."))
    }

    private fun convert(job: DiscConvertJob, keepBoth: Boolean, operation: Operation): List<StorageFile> {
        val sheet = CueSheet.open(job.source, job.near)
        val stem = FileNames.stem(job.source.name)
        val index = FolderIndex(job.folder, operation)
        val names = sequenceOf(stem) + generateSequence(2) { it + 1 }.map { "$stem ($it)" }
        val name = if (keepBoth) names.first { index.existing(targets(sheet, it, keepBoth = true)).isEmpty() } else stem
        return when (task) {
            DiscConvertTask.Export -> TrackExporter.export(sheet, job.folder, name, data, audio, operation)
            DiscConvertTask.Merge -> {
                if (sheet.files.size == 1) throw UserException(t("{0} already has all tracks in one BIN file.", job.source.name))
                val merged = BinMerger.merge(sheet, job.folder, mergedName(name), operation)
                operation.log(t(sheet.files.size, "{0} file merged into {1}", "{0} files merged into {1}", sheet.files.size, merged.bins[0].name))
                listOf(merged.cue) + merged.bins
            }
            DiscConvertTask.Split -> {
                if (sheet.tracks.size == 1) throw UserException(t("{0} has only one track.", job.source.name))
                val parts = BinMerger.split(sheet, job.folder, "$name.cue", operation, subfolder = tracksFolder(name))
                parts.bins.forEach { operation.log(it.name) }
                listOf(parts.cue) + parts.bins
            }
            DiscConvertTask.Toc -> {
                val toc = job.folder.write(targets(sheet, name, keepBoth)[0], CueToc.create(sheet))
                operation.log(toc.name)
                listOf(toc)
            }
        }
    }

    /** Paths of the files that a job writes. */
    private fun targets(sheet: CueSheet, name: String, keepBoth: Boolean): List<String> = when (task) {
        DiscConvertTask.Export -> TrackExporter.targets(sheet, name, data, audio)
        DiscConvertTask.Merge -> listOf(mergedName(name), BinMerger.binNameOf(mergedName(name)))
        DiscConvertTask.Split -> (listOf("$name.cue") + sheet.tracks.map { BinMerger.trackFileName(name, it.number, sheet.tracks.size) }).map { "${tracksFolder(name)}/$it" }
        // The emulator looks for the name of the BIN file.
        DiscConvertTask.Toc -> listOf((if (keepBoth) name else FileNames.stem(sheet.files[0].name)) + ".TOC")
    }

    private fun mergedName(name: String): String = name + "_merged.cue"

    private fun tracksFolder(name: String): String = name + "_tracks"

    private fun doneText(): String = when (task) {
        DiscConvertTask.Export -> t("The tracks were written.")
        DiscConvertTask.Merge -> t("The tracks are in one BIN file now.")
        DiscConvertTask.Split -> t("Every track has its own BIN file now.")
        DiscConvertTask.Toc -> t("The TOC file was created. Keep it next to the BIN file.")
    }

    private fun isExpected(error: Exception): Boolean = error is UserException || error is IOException || error is SecurityException
}
