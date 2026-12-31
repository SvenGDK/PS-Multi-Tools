package com.psmultitools.app.tools.discs

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.psmultitools.app.AppHost
import com.psmultitools.app.shell.Existing
import com.psmultitools.app.shell.askToReplace
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.ChipChoice
import com.psmultitools.app.ui.ChoiceInput
import com.psmultitools.app.ui.ErrorText
import com.psmultitools.app.ui.ExpandCard
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.IconAction
import com.psmultitools.app.ui.Notice
import com.psmultitools.app.ui.RowDivider
import com.psmultitools.app.ui.SecondaryButton
import com.psmultitools.app.ui.Section
import com.psmultitools.app.ui.Text
import com.psmultitools.app.ui.ToolPage
import com.psmultitools.app.ui.onlyFiles
import com.psmultitools.core.discs.AudioTrackOutput
import com.psmultitools.core.discs.CueSheet
import com.psmultitools.core.discs.DataTrackOutput
import com.psmultitools.core.discs.DiscConvertJob
import com.psmultitools.core.discs.DiscConvertTask
import com.psmultitools.core.discs.DiscConverter
import com.psmultitools.core.discs.MissingFilesException
import com.psmultitools.core.discs.Msf
import com.psmultitools.core.discs.Neighbours
import com.psmultitools.core.discs.TrackExporter
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.JobFolder
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.describe
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import java.util.concurrent.CancellationException

/** Converts BIN/CUE dumps: tracks to ISO and WAV, all tracks into one BIN and back, TOC for the PS4. */
internal class DiscConvertTool(info: ToolInfo) : DiscTool(info) {
    override val folderName = "Disc images"

    private var images by mutableStateOf(emptyList<Image>())
    private var task by mutableStateOf(DiscConvertTask.Export)
    private var data by mutableStateOf(DataTrackOutput.Iso)
    private var audio by mutableStateOf(AudioTrackOutput.Wave)
    private var error by mutableStateOf<String?>(null)
    private var calls by mutableIntStateOf(0)

    /** The user has started the conversion before all files were there. */
    private var isWaiting = false

    /** A disc image of the list. [sheet] is null when the app could not read it, then [problem] says why. */
    private class Image(val file: StorageFile, val folder: StorageFolder?, val others: List<StorageFile>, val near: Neighbours, val sheet: CueSheet?, val problem: Exception?) {
        val missing: MissingFilesException? get() = problem as? MissingFilesException
    }

    override fun open(files: List<StorageEntry>) {
        if (!isFree()) return
        // Images of a finished conversion make room for the new ones.
        if (result != null) images = emptyList()
        files.onlyFiles().let { if (it.isNotEmpty()) add(it) }
        files.filterIsInstance<StorageFolder>().firstOrNull()?.let(::add)
    }

    /** Sheets and BIN files that the user chooses together belong together. */
    private fun add(files: List<StorageFile>) {
        val waiting = images.filter { it.missing != null }
        update({ operation ->
            val near = Neighbours(files = files)
            val sheets = files.filter { CueSheet.isSheet(it.name) }.map { inspect(it, null, files, near, operation) }
            val completed = waiting.map { inspect(it.file, it.folder, it.others + files, Neighbours(it.folder, it.others + files), operation) }
            // A BIN file without a sheet is an image of its own.
            val used = (sheets + completed).flatMap(::namesIn).toSet()
            val single = files.filter { !CueSheet.isSheet(it.name) && it.name.lowercase() !in used }.map { inspect(it, null, files, near, operation) }
            completed + sheets + single
        })
    }

    private fun add(folder: StorageFolder) {
        val waiting = images.filter { it.missing != null }
        update({ operation ->
            val found = imagesIn(folder, 0, operation)
            if (found.isEmpty()) throw UserException(t("{0} contains no CUE sheets or BIN files.", folder.location))
            waiting.map { complete(it, folder, operation) } + found
        })
    }

    /** Looks for missing files in a folder. */
    private fun use(folder: StorageFolder) {
        val waiting = images.filter { it.missing != null }
        update({ operation -> waiting.map { complete(it, folder, operation) } })
    }

    private fun complete(image: Image, folder: StorageFolder, operation: Operation) = inspect(image.file, folder, image.others, Neighbours(folder, image.others), operation)

    /** Reads images in the background and puts them into the list. They replace the entries of the same files. */
    private fun update(work: (Operation) -> List<Image>) {
        clearJob()
        error = null
        read(work) { result ->
            val found = result.getOrElse {
                error = describe(it)
                calls++
                return@read
            }
            val new = found.filterIndexed { i, image -> found.take(i).none { isSame(it.file, image.file) } }
            images = images.map { old -> new.firstOrNull { isSame(it.file, old.file) } ?: old } + new.filter { image -> images.none { isSame(it.file, image.file) } }
            if (images.any { it.missing != null }) calls++ else if (isWaiting) convert()
        }
    }

    /** The CUE sheets in a folder and up to two levels below, or the BIN files of a folder without sheets. */
    private fun imagesIn(folder: StorageFolder, level: Int, operation: Operation): List<Image> {
        operation.throwIfCancelled()
        val near = Neighbours(folder)
        val files = near.files
        val sheets = files.filter { CueSheet.isSheet(it.name) }.ifEmpty { files.filter { FileNames.extension(it.name) in setOf(".bin", ".img") } }
        val own = sheets.map { inspect(it, folder, emptyList(), near, operation) }
        if (level == 2) return own
        return own + folder.list().filterIsInstance<StorageFolder>().sortedBy { it.name.lowercase() }.flatMap { imagesIn(it, level + 1, operation) }
    }

    private fun inspect(file: StorageFile, folder: StorageFolder?, others: List<StorageFile>, near: Neighbours, operation: Operation): Image {
        operation.throwIfCancelled()
        return try {
            Image(file, folder, others, near, CueSheet.open(file, near), null)
        } catch (error: CancellationException) {
            throw error
        } catch (error: Exception) {
            Image(file, folder, others, near, null, error)
        }
    }

    /** Names of the files that belong to a sheet, in lower case. When some of its files are missing, the text of the sheet tells which of the chosen ones belong to it. */
    private fun namesIn(image: Image): List<String> {
        image.sheet?.let { sheet -> return sheet.files.map { it.name.lowercase() } }
        if (image.missing == null) return emptyList()
        val text = image.file.open().use { String(it.readUpTo(0, 1 shl 20)) }.lowercase()
        return image.others.map { it.name.lowercase() }.filter { it in text }
    }

    /** The system gives a file and the same file in a chosen folder different addresses. */
    private fun isSame(a: StorageFile, b: StorageFile) = a.name == b.name && a.size == b.size && a.modified == b.modified && (a.location == b.location || '/' !in a.location || '/' !in b.location)

    /** Number of files that belong to a finished image. */
    private fun fileCount(sheet: CueSheet?): Int = when {
        sheet == null -> 0
        task == DiscConvertTask.Export -> TrackExporter.targets(sheet, "", data, audio).size
        task == DiscConvertTask.Merge -> 2
        task == DiscConvertTask.Split -> sheet.tracks.size + 1
        else -> 1
    }

    private fun convert() = start {
        isWaiting = false
        if (images.isEmpty()) {
            error = t("Add at least one file.")
            calls++
            return@start
        }
        if (images.any { it.missing != null }) {
            isWaiting = true
            calls++
            return@start
        }
        val chosen = images
        val counts = chosen.map { fileCount(it.sheet) }
        val converter = DiscConverter(task, data, audio)
        val existing = look { findTarget()?.let { folder -> converter.existing(chosen.map { DiscConvertJob(it.file, it.near, folder) }, Operation()) } }.getOrElse {
            showError(it)
            return@start
        }
        val title = if (existing?.paths?.size == 1) t("File already exists") else t("Files already exist")
        val answer = if (existing == null) Existing.Replace else AppHost.dialogs.askToReplace(title, existing.question) ?: return@start
        run(if (chosen.size == 1) Texts.titled(t("Converting the image"), chosen[0].file.name) else task.label) { operation ->
            val output = JobFolder(AppHost.output.open())
            val target = output.shared(folderName).folder
            val folders = chosen.map { JobFolder(target) }
            try {
                converter.run(chosen.mapIndexed { i, image -> DiscConvertJob(image.file, image.near, folders[i]) }, operation, answer == Existing.KeepBoth)
            } finally {
                // Finished images stay when a later one fails or the user cancels. An incomplete image leaves nothing behind.
                folders.forEachIndexed { i, folder -> if (folder.fileCount < counts[i]) folder.undo() }
                // A new folder for the results goes again when nothing is in it.
                output.undo()
            }
        }
    }

    @Composable
    override fun Page() = ToolPage(this) {
        Images()
        TaskCard()
        if (task == DiscConvertTask.Export) Options()
        SaveCard(task.action, AppIcons.ArrowRight, !isLocked && !isReading, ::convert)
    }

    @OptIn(ExperimentalLayoutApi::class)
    @Composable
    private fun Images() = Section(
        t("Disc images"),
        help = if (images.isEmpty()) t("Choose CUE sheets together with their BIN files, or the folder with them. A BIN file without a CUE sheet counts as one data track.") else "",
    ) {
        val pickFiles = rememberFilesPicker({ error = it }, ::add)
        val pickFolder = rememberFolderPicker({ error = it }, onFolder = ::add)
        Called(calls, { calls = 0 }) {
            if (images.isNotEmpty()) {
                Surface(shape = MaterialTheme.shapes.medium, color = palette.bgSunken, border = BorderStroke(1.dp, palette.lineStrong)) {
                    Column {
                        images.take(MOST_ROWS).forEachIndexed { i, image ->
                            if (i > 0) RowDivider()
                            ImageRow(image)
                        }
                        val rest = images.drop(MOST_ROWS)
                        if (rest.isNotEmpty()) {
                            RowDivider()
                            Hint(Texts.firstOf(rest.map { it.file.name }, 2), Modifier.padding(horizontal = 14.dp, vertical = 10.dp))
                        }
                    }
                }
            }
            ErrorText(error)
            images.firstOrNull { it.missing != null }?.let { image -> MissingFiles(image.missing!!, image.file, image.folder == null, !isLocked && !isReading, ::use, ::add) }
            if (isReading) ReadingRow(t("Reading the files"))
        }
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            SecondaryButton(t("Add files"), AppIcons.FilePlus, enabled = !isLocked && !isReading, onClick = pickFiles)
            SecondaryButton(t("Add folder"), AppIcons.FolderPlus, enabled = !isLocked && !isReading, onClick = pickFolder)
        }
    }

    @Composable
    private fun ImageRow(image: Image) = Row(Modifier.fillMaxWidth().heightIn(min = 60.dp).padding(start = 14.dp, end = 6.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        val sheet = image.sheet
        Icon(if (sheet == null) AppIcons.CircleExclamationPoint else AppIcons.Disc3, null, Modifier.size(22.dp), if (sheet == null) palette.bad else palette.accentText)
        Column(Modifier.weight(1f).padding(vertical = 8.dp), Arrangement.spacedBy(1.dp)) {
            Text(image.file.name, style = MaterialTheme.typography.bodyLarge, color = palette.fg, maxLines = 2, overflow = TextOverflow.Ellipsis)
            when {
                sheet != null -> Hint(describe(sheet))
                // The notice below the list names the files of the first image.
                image.missing != null -> if (images.count { it.missing != null } > 1) ErrorText(t("Files are missing: {0}.", Texts.firstOf(image.missing!!.names, 2)))
                else -> ErrorText(describe(image.problem!!))
            }
        }
        IconAction(AppIcons.X, t("Remove"), enabled = !isLocked && !isReading) {
            clearJob()
            isWaiting = false
            images = images - image
        }
    }

    private fun describe(sheet: CueSheet): String =
        Texts.listOf(listOf(t(sheet.tracks.size, "{0} track", "{0} tracks", sheet.tracks.size), Msf.format(sheet.sectorCount), ByteSize.format(sheet.files.sumOf { it.size })))

    @Composable
    private fun TaskCard() = Section(t("Task")) {
        ChipChoice(task, DiscConvertTask.entries, { task = it; isWaiting = false; clearJob() }, enabled = !isLocked) { it.label }
        Hint(task.help)
        val sheets = images.mapNotNull { it.sheet }
        val problem = when (task) {
            DiscConvertTask.Merge -> sheets.firstOrNull { it.files.size == 1 }?.let { t("{0} already has all tracks in one BIN file.", it.name) }
            DiscConvertTask.Split -> sheets.firstOrNull { it.tracks.size == 1 }?.let { t("{0} has only one track.", it.name) }
                ?: sheets.firstOrNull { it.files.size > 1 }?.let { t("{0} already has one file per track.", it.name) }
            DiscConvertTask.Toc -> sheets.firstOrNull { it.files.size > 1 }?.let { t("{0} has one BIN file per track. Merge the tracks first.", it.name) }
            DiscConvertTask.Export -> null
        }
        if (problem != null) Notice(problem, AppIcons.TriangleExclamationPoint, palette.warn, palette.warnSoft)
    }

    @Composable
    private fun Options() = ExpandCard(t("Options"), summary = Texts.listOf(listOf(Texts.titled(t("Data tracks"), data.label), Texts.titled(t("Sound tracks"), audio.label)))) {
        ChoiceInput(data, DataTrackOutput.entries, { data = it }, t("Data tracks"), help = data.help, enabled = !isLocked, detail = { it.help }) { it.label }
        ChoiceInput(audio, AudioTrackOutput.entries, { audio = it }, t("Sound tracks"), enabled = !isLocked) { it.label }
    }

    private companion object {
        const val MOST_ROWS = 50
    }
}
