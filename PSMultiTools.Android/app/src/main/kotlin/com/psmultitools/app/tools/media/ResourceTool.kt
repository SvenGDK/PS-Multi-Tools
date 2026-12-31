package com.psmultitools.app.tools.media

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.JobKind
import com.psmultitools.app.jobs.ResultState
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.shell.Existing
import com.psmultitools.app.shell.askToReplace
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.BottomSheet
import com.psmultitools.app.ui.ChoiceInput
import com.psmultitools.app.ui.ChooseFiles
import com.psmultitools.app.ui.ConsoleField
import com.psmultitools.app.ui.ConsolePort
import com.psmultitools.app.ui.ConsoleState
import com.psmultitools.app.ui.EmptyState
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.IconMenu
import com.psmultitools.app.ui.JobPanel
import com.psmultitools.app.ui.LocalPageWidth
import com.psmultitools.app.ui.MenuItem
import com.psmultitools.app.ui.OutputRow
import com.psmultitools.app.ui.PageFrame
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.ScrollContent
import com.psmultitools.app.ui.SecondaryButton
import com.psmultitools.app.ui.SwitchRow
import com.psmultitools.app.ui.WidePage
import com.psmultitools.app.ui.onlyFiles
import com.psmultitools.app.ui.open
import com.psmultitools.app.ui.readFiles
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.formats.RcoEntry
import com.psmultitools.core.formats.RcoFile
import com.psmultitools.core.formats.RcoKind
import com.psmultitools.core.formats.RcoOptions
import com.psmultitools.core.formats.ResourceFile
import com.psmultitools.core.formats.ResourceFiles
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.uniqueName
import com.psmultitools.core.sound.PcmReader
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import kotlinx.coroutines.CancellationException

/** Shows and extracts pictures, sounds and texts in resource files (*.rco) of PS Vita, PS4 and PS5. */
internal class ResourceTool(info: ToolInfo) : MediaTool(info) {
    private val console = ConsoleState(ConsoleId.PS5, ConsolePort.Ftp)
    private var files by mutableStateOf<List<ResourceFile>>(emptyList())

    /** The file whose entries the page shows. */
    private var current by mutableStateOf<ResourceFile?>(null)
    private var content by mutableStateOf<RcoFile?>(null)

    /** What the open sheet extracts. */
    private var order by mutableStateOf<Extraction?>(null)
    private var texturesAsPng by mutableStateOf(true)
    private var textAsXml by mutableStateOf(true)
    private var isDownloadOpen by mutableStateOf(false)

    /** The same folders that the extraction uses, so everything of a resource file is in one place. */
    override val target: List<String> get() = current?.let(::foldersOf).orEmpty()

    private fun foldersOf(file: ResourceFile): List<String> = FileNames.partsInside(file.path).let { listOf(ResourceFiles.OUTPUT_FOLDER) + it.dropLast(1) + FileNames.stem(it.last()) }

    override fun open(files: List<StorageEntry>) = launch { if (isFree()) read(files) }

    private fun openFolder() = launch { AppHost.pickers.folder()?.let { read(listOf(it)) } }

    private suspend fun read(entries: List<StorageEntry>) {
        if (entries.isEmpty()) return
        val found = load(t("Reading the files")) { operation ->
            val chosen = entries.filterIsInstance<StorageFile>()
            val all = entries.filterIsInstance<StorageFolder>().flatMap { ResourceFiles.find(it, operation) } + if (chosen.isEmpty()) emptyList() else ResourceFiles.of(chosen)
            all to openFirst(all, operation)
        } ?: return
        files = found.first
        found.second.let { (file, opened) -> show(file, opened) }
    }

    /** The first file that the app can read. The others tell their reason when the user chooses them. */
    private fun openFirst(files: List<ResourceFile>, operation: Operation): Pair<ResourceFile, RcoFile> {
        var problem: Exception? = null
        for (file in files) {
            try {
                return file to RcoFile.open(file.file, operation)
            } catch (error: CancellationException) {
                throw error
            } catch (error: Exception) {
                if (problem == null) problem = error
            }
        }
        throw problem ?: UserException(t("There are no resource files (*.rco) in this folder."))
    }

    private fun show(file: ResourceFile, opened: RcoFile?) {
        current = file
        content = opened
        browser.show(opened?.entries.orEmpty().map { EntryItem(opened!!, it) })
        opened?.let(ResourceFiles::damageOf)?.let { result = ToolResult(it, ResultState.Warning) }
    }

    private fun choose(file: ResourceFile) {
        if (file === current || isBusy) return
        launch { show(file, load(t("Reading {0}", file.file.name)) { operation -> RcoFile.open(file.file, operation) }) }
    }

    private fun download() {
        val address = console.require() ?: return
        isDownloadOpen = false
        launch {
            val done = perform(t("Downloading resource files"), JobKind.Console) { operation ->
                val output = AppHost.output.open()
                val free = output.uniqueName(DOWNLOADS, isFolder = true)
                val name = if (free == DOWNLOADS || isReplaced(listOf(DOWNLOADS), output.location, free, operation)) DOWNLOADS else free
                ResourceFiles.download(address.ftp, output.folder(name), operation).toResult()
            } ?: return@launch
            read(done.files.onlyFiles())
            // The message of the download is worth more than the empty one of the last step.
            if (result == null) result = done
        }
    }

    override fun save(items: List<MediaItem>) {
        order = Extraction(listOfNotNull(current), items.map { (it as EntryItem).entry })
    }

    private fun extract(order: Extraction) {
        if (!isFree()) return
        val options = RcoOptions(texturesAsPng, textAsXml)
        val opened = content
        launch {
            val done = perform(t("Extracting resource files")) { operation ->
                val output = AppHost.output.open()
                val files = placesFor(order.files, output, operation)
                if (order.entries == null || opened == null) return@perform ResourceFiles.extract(files, output, options, operation).toResult()
                val folder = foldersOf(files[0]).fold(output) { folder, name -> folder.folder(FileNames.clean(name)) }
                ResourceFiles.extract(opened, order.entries, folder, options, operation).toResult()
            }
            if (done != null && order.entries != null) browser.selectNone()
        }
    }

    /** The files with paths that name the folders for their content. Files with a folder from before get a second one when the user wants to keep the first one. */
    private fun placesFor(files: List<ResourceFile>, output: StorageFolder, operation: Operation): List<ResourceFile> {
        fun isExtracted(file: ResourceFile) = ResourceFiles.isExtracted(listOf(file), output)
        val others = files.filter(::isExtracted).associateWith { file ->
            val (stem, extension) = FileNames.split(file.path)
            generateSequence(2) { it + 1 }.map { ResourceFile(file.file, "$stem ($it)$extension") }.first { !isExtracted(it) }
        }
        if (others.isEmpty() || isReplaced(others.keys.map { foldersOf(it).last() }, "${output.location}/${ResourceFiles.OUTPUT_FOLDER}", foldersOf(others.values.first()).last(), operation)) return files
        return files.map { others[it] ?: it }
    }

    /** Asks what to do with folders that exist already. */
    private fun isReplaced(folders: List<String>, place: String, free: String, operation: Operation): Boolean {
        val choice = AppHost.dialogs.ask(operation) {
            if (folders.size == 1) askToReplace(t("Folder already exists"), t("{0} is already in {1}.", folders[0], place), free)
            else askToReplace(t("Folders already exist"), t(folders.size, "{0} of these names is already in {1}.", "{0} of these names are already in {1}.", folders.size, place))
        }
        return (choice ?: throw CancellationException()) == Existing.Replace
    }

    @Composable
    override fun Page() {
        val picker = rememberLauncherForActivityResult(ChooseFiles) { uris -> readFiles(uris, ::showProblem) { open(it) } }
        val isWide = LocalPageWidth.current >= WidePage
        PageFrame(info.name, actions = {
            if (files.isNotEmpty()) {
                if (isWide) ExtractButtons()
                SourceMenu { picker.open(arrayOf("*/*")) }
            }
        }) {
            if (files.isEmpty()) {
                Start { picker.open(arrayOf("*/*")) }
            } else {
                MediaPage(browser, this@ResourceTool, this@ResourceTool, t("Extract")) {
                    FileChoice()
                    if (!isWide) ExtractButtons()
                    JobPanel(this@ResourceTool)
                    if (browser.items.isNotEmpty()) MediaFilter(browser, t("Filter by name"))
                }
            }
        }
        if (isDownloadOpen) DownloadSheet()
        order?.let { ExtractSheet(it) }
    }

    @Composable
    private fun SourceMenu(onFiles: () -> Unit) = IconMenu(AppIcons.EllipsisVertical, t("Open files")) { close ->
        MenuItem(t("Open files"), AppIcons.File, !isBusy) {
            close()
            onFiles()
        }
        MenuItem(t("Open folder"), AppIcons.FolderOpen, !isBusy) {
            close()
            openFolder()
        }
        MenuItem(t("Get from PS5"), AppIcons.Download, !isBusy) {
            close()
            isDownloadOpen = true
        }
    }

    @Composable
    private fun ColumnScope.Start(onFiles: () -> Unit) = ScrollContent {
        Hint(info.summary)
        EmptyState(AppIcons.Images, t("Open a resource file"), t("Resource files (*.rco) contain the pictures, sounds and texts of system apps. They are in dumps of the PS Vita, PS4 and PS5 firmware.")) {
            FlowRow(horizontalArrangement = Arrangement.spacedBy(10.dp, Alignment.CenterHorizontally), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                PrimaryButton(t("Open files"), AppIcons.File, enabled = !isBusy, onClick = onFiles)
                SecondaryButton(t("Open folder"), AppIcons.FolderOpen, enabled = !isBusy) { openFolder() }
                SecondaryButton(t("Get from PS5"), AppIcons.Download, enabled = !isBusy) { isDownloadOpen = true }
            }
        }
        JobPanel(this@ResourceTool)
    }

    @Composable
    private fun FileChoice() {
        val current = current ?: return
        if (files.size > 1) ChoiceInput(current, files, ::choose, t("Resource file"), enabled = !isBusy) { it.path } else Hint(current.path, maxLines = 2)
        if (content != null && browser.items.isEmpty()) Hint(t("This file is empty."))
    }

    @Composable
    private fun ExtractButtons() = FlowRow(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        val current = current
        if (current != null && browser.items.isNotEmpty()) SecondaryButton(t("Extract"), AppIcons.FolderOutput, enabled = !isBusy) { order = Extraction(listOf(current)) }
        if (files.size > 1) SecondaryButton(t("Extract all ({0})", files.size), AppIcons.FolderOutput, enabled = !isBusy) { order = Extraction(files) }
    }

    @Composable
    private fun ExtractSheet(order: Extraction) = BottomSheet({ this@ResourceTool.order = null }, t("Extract")) {
        val names = order.entries?.map { it.name } ?: order.files.map { it.path }
        Hint(if (names.size == 1) names[0] else Texts.titled(t(names.size, "{0} file", "{0} files", names.size), Texts.firstOf(names, 3)))
        SwitchRow(texturesAsPng, { texturesAsPng = it }, t("Also save textures as PNG"))
        SwitchRow(textAsXml, { textAsXml = it }, t("Also save string tables as XML"))
        OutputRow(!isBusy)
        PrimaryButton(t("Extract"), AppIcons.FolderOutput, Modifier.fillMaxWidth(), !isBusy) {
            this@ResourceTool.order = null
            extract(order)
        }
    }

    @Composable
    private fun DownloadSheet() = BottomSheet({ isDownloadOpen = false }, t("Get from PS5")) {
        Hint(t("Downloads the resource files of the home screen over FTP"))
        ConsoleField(console, !isBusy)
        OutputRow(!isBusy)
        PrimaryButton(t("Download"), AppIcons.Download, Modifier.fillMaxWidth(), !isBusy, onClick = ::download)
    }

    /**
     * What the user wants to extract.
     * @param entries Null for complete resource files.
     */
    private class Extraction(val files: List<ResourceFile>, val entries: List<RcoEntry>? = null)

    private companion object {
        /** Folder for the downloaded files below the output folder. */
        const val DOWNLOADS = "Resource files"
    }
}

/** An entry of a resource file. It is small, so it fits into the memory. */
private class EntryItem(private val source: RcoFile, val entry: RcoEntry) : MediaItem(entry.path, entry.path, entry.size, kindOf(entry.kind)) {
    override val view: MediaKind = when (extension) {
        ".png", ".jpg", ".dds" -> MediaKind.Picture
        ".at9", ".wav" -> MediaKind.Sound
        ".cxml", ".xml", ".json", ".svg" -> MediaKind.Text
        else -> MediaKind.Other
    }

    override val playable: Playable? = if (view == MediaKind.Sound) Playable(key, name, false, { PcmReader.open(open(), name) }) { null } else null

    override fun open(): RandomSource = MemorySource(source.read(entry))

    override fun text(): ShownText = ResourceFiles.preview(source, entry).let { ShownText(it.text, it.note) }
}

private fun kindOf(kind: RcoKind): MediaKind = when (kind) {
    RcoKind.Picture -> MediaKind.Picture
    RcoKind.Sound -> MediaKind.Sound
    RcoKind.Text -> MediaKind.Text
    RcoKind.Other -> MediaKind.Other
}
