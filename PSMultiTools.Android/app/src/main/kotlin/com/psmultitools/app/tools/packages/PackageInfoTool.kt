package com.psmultitools.app.tools.packages

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.ResultAction
import com.psmultitools.app.jobs.ResultState
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.storage.FileActions
import com.psmultitools.app.storage.TemporaryFiles
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.tools.media.Playable
import com.psmultitools.app.tools.media.Player
import com.psmultitools.app.ui.JobCards
import com.psmultitools.app.ui.PageFrame
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.ScrollContent
import com.psmultitools.app.ui.SecondaryButton
import com.psmultitools.app.ui.onlyFiles
import com.psmultitools.core.DetailRow
import com.psmultitools.core.formats.FileInspector
import com.psmultitools.core.formats.FileKind
import com.psmultitools.core.imaging.Pictures
import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.FileChecksums
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.at
import com.psmultitools.core.io.describe
import com.psmultitools.core.io.uniqueName
import com.psmultitools.core.io.write
import com.psmultitools.core.library.CoverCache
import com.psmultitools.core.packages.PackageFile
import com.psmultitools.core.packages.PackageInfo
import com.psmultitools.core.packages.PackageMerger
import com.psmultitools.core.packages.closeOnError
import com.psmultitools.core.sound.PcmReader
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import java.io.File

/** Shows everything that the app can read from a package, a game folder, a PBP file or a PARAM.SFO, and what other tools can do with it. */
internal class PackageInfoTool(info: ToolInfo) : PackageTool(info) {
    private var shown by mutableStateOf<OpenedPackage?>(null)
    private val music = Player(hasWave = false, onFailed = ::showMusicError).apply { repeat(true) }

    private val covers by lazy { CoverCache(DiskFolder(File(AppHost.context.cacheDir, "Covers"))) }

    /** Number of the picture on the whole screen. */
    private var picture by mutableStateOf<Int?>(null)
    private var pictureMessage by mutableStateOf("")

    override fun open(files: List<StorageEntry>) = launch {
        val folder = files.firstOrNull() as? StorageFolder
        if (folder != null) openFolder(folder) else choose(files.onlyFiles())
    }

    override fun onHidden() = music.close()

    /** A folder with a game, or one with packages. */
    private suspend fun openFolder(folder: StorageFolder) {
        val packages = try {
            withContext(Dispatchers.IO) {
                if (FileInspector.identify(folder) != FileKind.OtherFolder) emptyList() else folder.list().filterIsInstance<StorageFile>().filter { FileNames.extension(it.name) in setOf(".pkg", ".pbp") }
            }
        } catch (error: Exception) {
            showError(error)
            return
        }
        if (packages.isEmpty()) read(folder, null) else choose(packages)
    }

    private suspend fun choose(files: List<StorageFile>) {
        val chosen = choosePackage(files, shown?.chosen) ?: return
        read(chosen.file, chosen)
    }

    /**
     * Reads a package. The one before stays visible until then.
     * @param chosen Null for a folder.
     */
    private suspend fun read(entry: StorageEntry, chosen: ChosenPackage?) {
        if (!isFree()) return
        val opened = load(t("Reading {0}", entry.name)) {
            val kind = FileInspector.identify(entry)
            val info = if (chosen == null) PackageInfo.open(entry, kind) else chosen.read { file, neighbours -> PackageInfo.open(file, FileInspector.identify(file), neighbours) }
            info.closeOnError { OpenedPackage(it, kind, entry, chosen) }
        } ?: return
        music.close()
        picture = null
        val old = shown
        shown = opened
        if (old != null) {
            old.section.let { if (it in opened.sections) opened.section = it }
            closeLater(old)
        }
        loadPictures(opened)
    }

    /** Rows that are still visible for a moment may read from the old package. */
    private fun closeLater(old: OpenedPackage) = launch {
        delay(5000)
        withContext(Dispatchers.IO) { old.info.close() }
    }

    private suspend fun loadPictures(opened: OpenedPackage) {
        opened.background = readQuietly { opened.info.readBackground() }
        val url = opened.info.coverUrl
        opened.icon = readQuietly { opened.info.readIcon() } ?: if (url != null && AppHost.settings.current.loadsCovers) readQuietly { covers.find(listOf(url)) } else null
    }

    /** Pictures are an extra. The page works without them. */
    private suspend fun <T> readQuietly(read: () -> T?): T? = withContext(Dispatchers.IO) {
        try {
            read()
        } catch (error: CancellationException) {
            throw error
        } catch (_: Exception) {
            null
        }
    }

    private fun toggleMusic(opened: OpenedPackage) {
        val sound = opened.music ?: return
        if (music.isPlaying) return music.close()
        music.open(Playable(sound.name, sound.name, false, { PcmReader.open(opened.info.openFile(sound), sound.name) }) { null }, plays = true)
        showMusicError()
    }

    private fun showMusicError() {
        music.error?.let { showError(UserException(it)) }
    }

    private fun save(opened: OpenedPackage, chosen: List<PackageFile>) = launch {
        val readable = chosen.filter { !it.isEncrypted }
        val files = readable.filter { !it.isFolder }
        if (files.isEmpty()) {
            AppHost.dialogs.message(t("Files are encrypted"), t("The selected files are encrypted and cannot be saved in a readable form."))
            return@launch
        }
        val folder = folderFor(opened.folderName, files.map { it.name }, isAll = false) ?: return@launch
        val left = chosen.size - readable.size
        val done = perform(t("Save files")) { operation ->
            val target = packagesFolder().folder(folder)
            opened.info.saveFiles(readable, target, operation)
            val message = if (files.size == 1) t("{0} was saved.", files[0].name.substringAfterLast('/')) else t(files.size, "{0} file was saved.", "{0} files were saved.", files.size)
            val result = if (files.size == 1) target.at(placeOf(files[0].name)) ?: target else target
            ToolResult(Texts.sentences(message, if (left > 0) t(left, "{0} encrypted file was left out.", "{0} encrypted files were left out.", left) else null), files = listOf(result))
        }
        if (done != null) opened.files?.clear()
    }

    private fun saveAllPictures(opened: OpenedPackage) = launch {
        val pictures = opened.pictures
        perform(t(mark("name of a running job", "Save pictures"))) { operation ->
            val target = packagesFolder().folder(opened.folderName)
            var failed = 0
            pictures.forEachIndexed { index, picture ->
                operation.report(index.toLong(), pictures.size.toLong(), picture.name)
                val data = picture.read()
                if (data == null) {
                    failed++
                    operation.log(Texts.titled(picture.name, t("Not readable")))
                } else {
                    writePicture(target, picture, data)
                }
            }
            val saved = pictures.size - failed
            ToolResult(
                Texts.sentences(t(saved, "{0} picture was saved.", "{0} pictures were saved.", saved), if (failed > 0) t(failed, "{0} picture could not be read.", "{0} pictures could not be read.", failed) else null),
                if (failed > 0) ResultState.Warning else ResultState.Good,
                listOf(target),
            )
        }
    }

    /** Writes a picture with the ending of its real format. The same picture needs no second file, and another one with this name stays. */
    private fun writePicture(target: StorageFolder, picture: PackagePicture, data: ByteArray): StorageFile {
        val path = placeOf(FileNames.stem(picture.name) + if (Pictures.isPng(data)) ".png" else ".jpg")
        val folder = path.substringBeforeLast('/', "").split('/').filter { it.isNotEmpty() }.fold(target) { parent, part -> parent.folder(part) }
        val name = path.substringAfterLast('/')
        val old = folder.find(name)
        return if (old is StorageFile && old.has(data)) old else folder.write(folder.uniqueName(name), data)
    }

    /** Saves the picture on the screen. The message appears below it, because the picture covers the page. */
    private fun savePicture(opened: OpenedPackage, picture: PackagePicture) = launch {
        pictureMessage = try {
            val file = withContext(Dispatchers.IO) { writePicture(packagesFolder().folder(opened.folderName), picture, picture.read() ?: throw UserException(t("{0} cannot be read.", picture.shortName))) }
            AppHost.output.announce(listOf(file))
            t("{0} was saved.", file.location)
        } catch (error: Exception) {
            describe(error)
        }
    }

    private fun sharePicture(picture: PackagePicture) = launch {
        try {
            val file = withContext(Dispatchers.IO) {
                val data = picture.read() ?: throw UserException(t("{0} cannot be read.", picture.shortName))
                File(TemporaryFiles.folder(AppHost.context), FileNames.clean(FileNames.stem(picture.shortName)) + if (Pictures.isPng(data)) ".png" else ".jpg").apply { writeBytes(data) }
            }
            FileActions.share(listOf(DiskFile(file)))
        } catch (error: Exception) {
            pictureMessage = describe(error)
        }
    }

    private fun calculate(opened: OpenedPackage) = launch {
        val chosen = opened.chosen ?: return@launch
        var rows = emptyList<DetailRow>()
        perform(t("Calculate checksums")) { operation ->
            operation.begin(t("Reading the file"))
            val share = if (opened.info.canVerify) 0.5 else 1.0
            val sums = (if (chosen.problem == null) chosen.whole() else chosen.file).open().use { FileChecksums.of(it, operation.part(0.0, share)) }
            val isIntact = opened.info.verify(operation.part(share, 1.0))
            rows = listOf(DetailRow("CRC-32", sums.crc32Text), DetailRow("MD5", sums.md5), DetailRow("SHA-1", sums.sha1), DetailRow("SHA-256", sums.sha256)) +
                listOfNotNull(isIntact?.let { DetailRow(t("Checksum in the package"), if (it) t("Matches") else t("Does not match")) })
            when (isIntact) {
                true -> ToolResult(t("The package is intact. Its own checksum matches."))
                false -> ToolResult(t("The package is damaged or was changed. Its own checksum does not match."), ResultState.Warning)
                null -> ToolResult(t("The checksums were calculated."))
            }
        }
        if (rows.isNotEmpty()) opened.checksums = rows
    }

    /** Other tools that work with the open file. The merger is only useful for a part. */
    private fun otherTools(opened: OpenedPackage): List<ToolInfo> {
        val isSplit = opened.entries.size > 1 || PackageMerger.isPart(opened.entries.first().name)
        return AppHost.tools.accepting(opened.kind).filter { it.id != info.id && (it.id != MERGER || isSplit) }
    }

    /** Short words for the usual steps. Two tools with the same word get their full names. */
    private fun labelOf(tool: ToolInfo): String = when (tool.id) {
        "ps5.pkg-sender" -> t("Send to console")
        MERGER -> t("Merge")
        "ps5.pkg.check", "ps5.app-check" -> t("Check")
        "ps3.pkg", "vita.pkg", "ps4.pkg", "ps5.pkg.extractor" -> t("Extract")
        else -> tool.name
    }

    @Composable
    override fun Page() {
        val opened = shown
        val pickers = rememberPickers({ result = ToolResult(it, ResultState.Bad) }, ::open) { open(listOf(it)) }
        PageFrame(info.name, actions = { if (opened != null) OpenActions(pickers, !isBusy) }) {
            if (opened == null) {
                ScrollContent {
                    JobCards(this@PackageInfoTool)
                    OpenCard(t("Open a package"), t("PKG files of PS3, PS4, PS5, PSP and PS Vita, EBOOT.PBP, PARAM.SFO and folders with games."), pickers, !isBusy)
                }
            } else {
                val names = opened.sections.map { opened.nameOf(it) }
                val tabs = @Composable { modifier: Modifier -> SectionTabs(names, opened.sections.indexOf(opened.section), modifier) { opened.section = opened.sections[it] } }
                SectionPage(this@PackageInfoTool, opened.section, tabs, { Head(opened, pickers) }) { state -> section(opened, actionsOf(opened), state) }
            }
            if (opened != null && opened.section == InfoSection.Files) opened.files?.let { list -> SelectionBar(list, t("Save"), AppIcons.Save, !isBusy) { save(opened, opened.chosenFiles()) } }
        }
        if (opened != null) {
            SectionEffects(opened)
            picture?.let { index -> Viewer(opened, index) }
        }
    }

    @OptIn(ExperimentalLayoutApi::class)
    @Composable
    private fun Head(opened: OpenedPackage, pickers: SourcePickers) {
        PackageHead(opened, if (opened.music == null) null else music.isPlaying, { toggleMusic(opened) }) { picture = opened.backgroundIndex }
        val missing = opened.chosen?.problem
        if (missing != null) MissingPart(missing, pickers, !isBusy) else opened.notice?.let { WarningNotice(it) }
        val tools = otherTools(opened)
        if (tools.isEmpty()) return
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            tools.forEachIndexed { index, tool ->
                val label = labelOf(tool).takeIf { text -> tools.count { labelOf(it) == text } == 1 } ?: tool.name
                val start = { AppHost.openTool(tool.id, opened.entries) }
                if (index == 0) PrimaryButton(label, tool.icon(), onClick = start) else SecondaryButton(label, tool.icon(), onClick = start)
            }
        }
    }

    private fun actionsOf(opened: OpenedPackage) = SectionActions(
        isEnabled = !isBusy,
        saveAll = { save(opened, opened.info.files) },
        savePictures = { saveAllPictures(opened) },
        showPicture = { picture = it },
        saveSfo = {
            opened.info.sfo?.let { sfo ->
                launch {
                    saveSmall(opened.folderName, "PARAM.SFO", sfo.toBytes(), t("Save PARAM.SFO")) { file ->
                        listOfNotNull(if (AppHost.tools.find(SFO_EDITOR) == null) null else ResultAction(t("Edit"), { AppIcons.Pencil }) { AppHost.openTool(SFO_EDITOR, listOf(file)) })
                    }
                }
            }
        },
        saveJson = { opened.info.json?.let { json -> launch { saveSmall(opened.folderName, "param.json", json.toByteArray(), t("Save param.json")) } } },
        calculate = { calculate(opened) },
    )

    @Composable
    private fun Viewer(opened: OpenedPackage, index: Int) {
        LaunchedEffect(pictureMessage) {
            if (pictureMessage.isEmpty()) return@LaunchedEffect
            delay(5000)
            pictureMessage = ""
        }
        PictureViewer(opened.pictures, index, { picture = it }, pictureMessage, { savePicture(opened, it) }, ::sharePicture) {
            picture = null
            pictureMessage = ""
        }
    }

    private companion object {
        const val MERGER = "pkg.merger"
    }
}
