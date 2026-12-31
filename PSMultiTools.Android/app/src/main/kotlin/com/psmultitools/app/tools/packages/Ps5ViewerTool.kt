package com.psmultitools.app.tools.packages

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.ResultState
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.shell.DialogChoice
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.Gap
import com.psmultitools.app.ui.JobCards
import com.psmultitools.app.ui.PageFrame
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.ScrollContent
import com.psmultitools.app.ui.SecondaryButton
import com.psmultitools.app.ui.onlyFiles
import com.psmultitools.core.extract.Ps5Image
import com.psmultitools.core.imaging.Pictures
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.at
import com.psmultitools.core.io.copyTo
import com.psmultitools.core.io.describe
import com.psmultitools.core.io.requireSpace
import com.psmultitools.core.io.write
import com.psmultitools.core.packages.Ps5Entry
import com.psmultitools.core.packages.Ps5Package
import com.psmultitools.core.packages.Ps5PackageTables
import com.psmultitools.core.packages.Ps5PackageType
import com.psmultitools.core.text.t

/** The name of a saved entry. The names of tables begin with a point, and apps for files do not show such files. */
internal fun fileNameOf(entry: String): String = entry.removePrefix(".")

/** Shows title, pictures, param.json, tables and files of PS5 packages and saves single parts. */
internal class Ps5ViewerTool(info: ToolInfo) : PackageTool(info) {
    private sealed interface Section {
        object Entries : Section

        /** The files of the app, which only packages for debug mode show. */
        object Files : Section

        object Json : Section

        class Table(val table: SearchedTable) : Section
    }

    /** A small part of the package that one tap saves. */
    private class Part(val label: String, val name: String, val data: ByteArray)

    /** Everything that the page shows of an open package. The constructor reads it, so it belongs on a worker thread. */
    private class Viewed(val chosen: ChosenPackage) {
        val head: GameHead
        val warning: String?
        val isDebug: Boolean
        val entries: FileList
        val lines: List<String>
        val json: String
        val parts: List<Part>
        val sections: List<Section>

        init {
            chosen.read(Ps5Package::open).use { pack ->
                val icon = pack.readFile("icon0.png") ?: pack.readIcon()
                val background = pack.readFile("pic0.png") ?: pack.readBackground()
                val firmware = pack.requiredFirmware
                val card = cardOf(chosen, more = listOf(if (pack.version.isEmpty()) "" else t("version {0}", pack.version), if (firmware.isEmpty()) "" else t("needs firmware {0}", firmware)))
                head = card.head
                isDebug = pack.type == Ps5PackageType.Debug
                entries = FileList(pack.entries.map { ListedFile(it.name, it.size, it.isEncrypted, placeOf(it)) })
                json = pack.paramJson.orEmpty()
                lines = if (json.isEmpty()) emptyList() else json.lines()
                val configuration = Ps5PackageTables.readConfiguration(pack)
                var damage: String? = null
                val tables = try {
                    Ps5PackageTables.read(pack, configuration)
                } catch (error: UserException) {
                    damage = describe(error)
                    Ps5PackageTables.read(pack, null)
                }
                warning = damage ?: card.warning
                parts = listOfNotNull(
                    icon?.let { Part(t("Icon (PNG)"), "icon0" + extensionOf(it), it) },
                    background?.let { Part(t("Background (PNG)"), "pic0" + extensionOf(it), it) },
                    if (json.isEmpty()) null else Part(PARAM, PARAM, json.toByteArray()),
                    configuration?.let { Part(t("Configuration (XML)"), "package-configuration.xml", it.toByteArray()) },
                )
                // The first table has the entries. They have their own section with check boxes, because the user can save them.
                sections = listOfNotNull(Section.Entries, if (isDebug) Section.Files else null, if (json.isEmpty()) null else Section.Json) + tables.drop(1).map { Section.Table(SearchedTable(it)) }
            }
        }

        var section by mutableStateOf<Section>(Section.Entries)

        /** The files of the app, null until the page has read them. */
        var files by mutableStateOf<FileList?>(null)

        val folderName: String get() = folderNameOf(chosen.file.name)

        /** The list with check boxes in the open section. */
        val list: FileList? get() = if (section == Section.Entries) entries else if (section == Section.Files) files else null

        private fun extensionOf(picture: ByteArray) = if (Pictures.isPng(picture)) ".png" else ".jpg"
    }

    private val passcode = PasscodeState(::readAgain)
    private var viewed by mutableStateOf<Viewed?>(null)

    override fun open(files: List<StorageEntry>) = launch { show(files.onlyFiles()) }

    private fun openFolder(folder: StorageFolder) = launch {
        try {
            show(packagesIn(folder))
        } catch (error: Exception) {
            showError(error)
        }
    }

    /** Reads a package. The one before stays visible until then. */
    private suspend fun show(files: List<StorageFile>) {
        if (!isFree()) return
        val chosen = choosePackage(files, viewed?.chosen) ?: return
        val read = load(t("Reading {0}", chosen.file.name)) { Viewed(chosen) } ?: return
        passcode.clear()
        viewed = read
        if (read.isDebug && chosen.problem == null) readFiles(read)
        passcode.judge()
    }

    /** Lists the files of the app. This needs the passcode of the package. */
    private suspend fun readFiles(shown: Viewed) {
        val key = passcode.text.ifEmpty { USUAL_PASSCODE }
        shown.files = null
        val files = load(t("Reading the files")) { operation -> readQuietly(operation) { quiet -> openImage(shown.chosen, key, quiet).use { image -> FileList(image.files.map { ListedFile(it.path, it.size) }) } } }
        passcode.problem = if (files == null) takeError() else null
        shown.files = files
    }

    private fun readAgain() = launch {
        val shown = viewed ?: return@launch
        if (shown.isDebug && shown.chosen.problem == null && !isBusy) readFiles(shown)
    }

    private fun openImage(chosen: ChosenPackage, passcode: String, operation: Operation) = Ps5Image.open(chosen.whole(), passcode, operation)

    private fun save(shown: Viewed) = launch {
        val list = shown.list ?: return@launch
        val chosen = list.chosen
        if (chosen.isEmpty()) return@launch
        val isImage = shown.section == Section.Files
        val targets = chosen.map { if (isImage) it.path else fileNameOf(it.path) }
        val folder = folderFor(shown.folderName, targets, isAll = false) ?: return@launch
        val key = passcode.text.ifEmpty { USUAL_PASSCODE }
        val count = chosen.size
        val done = perform(if (count == 1) t("Saving {0}", chosen[0].path) else t(count, "Saving {0} file", "Saving {0} files", count)) { operation ->
            val target = packagesFolder().folder(folder)
            if (isImage) openImage(shown.chosen, key, operation).use { it.extract(target, operation, chosen.map { file -> file.path }) } else saveEntries(shown.chosen, chosen, key, target, operation)
            val saved = if (count == 1) target.at(placeOf(targets[0])) ?: target else target
            ToolResult(if (count == 1) t("{0} was saved.", chosen[0].path) else t(count, "{0} file was saved.", "{0} files were saved.", count), files = listOf(saved))
        }
        if (done != null) list.clear()
    }

    private fun saveEntries(source: ChosenPackage, chosen: List<ListedFile>, passcode: String, target: StorageFolder, operation: Operation) = source.read(Ps5Package::open).use { pack ->
        // The same name can exist twice, so the place counts as well.
        val wanted = chosen.mapTo(HashSet()) { it.path to it.detail }
        val total = chosen.sumOf { it.size }
        target.requireSpace(total)
        var before = 0L
        for (entry in pack.entries.filter { it.name to placeOf(it) in wanted }) {
            operation.throwIfCancelled()
            val decrypted = if (entry.isEncrypted) pack.decrypt(entry, passcode) else null
            write(target, fileNameOf(entry.name)) { output ->
                if (decrypted != null) output.write(decrypted) else pack.openFile(entry).use { it.copyTo(output, operation, doneBefore = before, total = total, status = entry.name) }
            }
            before += entry.size
            if (entry.isEncrypted && decrypted == null) operation.log(t("{0} is encrypted. It is saved as it is.", entry.name))
        }
    }

    private fun write(target: StorageFolder, name: String, block: (java.io.OutputStream) -> Unit): StorageFile {
        val path = FileNames.partsInside(name)
        return path.dropLast(1).fold(target) { parent, part -> parent.folder(part) }.write(path.last()) { block(it) }
    }

    private fun savePart(shown: Viewed) = launch { AppHost.dialogs.choose(t("Save part"), shown.parts.map { DialogChoice(it, it.label) })?.let { save(shown, it) } }

    private suspend fun save(shown: Viewed, part: Part) = saveSmall(shown.folderName, part.name, part.data, t("Saving {0}", part.name))

    @Composable
    override fun Page() {
        val shown = viewed
        val pickers = rememberPickers({ result = ToolResult(it, ResultState.Bad) }, ::open, ::openFolder)
        PageFrame(info.name, actions = { if (shown != null) OpenActions(pickers, !isBusy) }) {
            if (shown == null) {
                ScrollContent {
                    JobCards(this@Ps5ViewerTool)
                    val text = t("Games, updates and add-ons from the store, fake-signed packages, packages for debug mode and the parts _0.pkg and _sc.pkg of split packages.")
                    OpenCard(t("Open a PS5 package"), text, pickers, !isBusy)
                }
                return@PageFrame
            }
            val names = shown.sections.map { nameOf(it, shown) }
            val tabs = @Composable { modifier: Modifier -> SectionTabs(names, shown.sections.indexOf(shown.section), modifier) { shown.section = shown.sections[it] } }
            SectionPage(this@Ps5ViewerTool, shown.section, tabs, { Head(shown, pickers) }) { state -> rows(shown, state) }
            shown.list?.let { list ->
                FileListEffects(list)
                SelectionBar(list, t("Save"), AppIcons.Save, !isBusy) { save(shown) }
            }
            (shown.section as? Section.Table)?.let { TableEffects(it.table) }
        }
    }

    @OptIn(ExperimentalLayoutApi::class)
    @Composable
    private fun Head(shown: Viewed, pickers: SourcePickers) {
        GameCard(shown.head) {
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                PrimaryButton(t("Extract"), AppIcons.PackageOpen, enabled = !isBusy) { AppHost.openTool("ps5.pkg.extractor", shown.chosen.entries) }
                if (shown.parts.isNotEmpty()) SecondaryButton(t("Save part"), AppIcons.Save, enabled = !isBusy) { savePart(shown) }
            }
        }
        val missing = shown.chosen.problem
        if (missing != null) MissingPart(missing, pickers, !isBusy) else shown.warning?.let { WarningNotice(it) }
    }

    private fun nameOf(section: Section, shown: Viewed): String = when (section) {
        Section.Entries -> countedName(t("Entries"), shown.entries.files.size)
        Section.Files -> shown.files?.let { countedName(t("Files"), it.files.size) } ?: t("Files")
        Section.Json -> PARAM
        is Section.Table -> countedName(section.table.title, section.table.count)
    }

    private fun LazyListScope.rows(shown: Viewed, state: LazyListState) {
        when (val section = shown.section) {
            Section.Entries -> fileRows(shown.entries, state, !isBusy, SECTION_TABS)
            Section.Files -> {
                val files = shown.files
                if (files != null) fileRows(files, state, !isBusy, SECTION_TABS) else item("files.locked") { Locked(shown) }
            }
            Section.Json -> jsonRows(shown.json, shown.lines, !isBusy) { shown.parts.firstOrNull { it.name == PARAM }?.let { launch { save(shown, it) } } }
            is Section.Table -> tableRows(section.table)
        }
    }

    /** Why the page has no list of the files of the app, with the field for the passcode. */
    @Composable
    private fun Locked(shown: Viewed) {
        val missing = shown.chosen.problem
        if (passcode.problem == null && missing == null) {
            Box(Modifier.fillMaxWidth().padding(24.dp), Alignment.Center) { CircularProgressIndicator(Modifier.size(28.dp), palette.accent) }
            return
        }
        Column(Modifier.padding(bottom = Gap), Arrangement.spacedBy(Gap)) {
            (missing ?: passcode.notice)?.let { WarningNotice(it) }
            if (passcode.isNeeded) AppCard { PasscodeInput(passcode, t("The creator of a package chooses its passcode. Most packages use 32 zeros, and the app tries those first."), true) }
        }
    }

    private companion object {
        const val PARAM = "param.json"

        /** The place of an entry in the package. */
        fun placeOf(entry: Ps5Entry): String = "0x%08X".format(entry.offset)
    }
}
