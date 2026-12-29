package com.psmultitools.app.tools.packages

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.ResultState
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.storage.Documents
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.ChipChoice
import com.psmultitools.app.ui.ChooseFolder
import com.psmultitools.app.ui.ErrorText
import com.psmultitools.app.ui.ExpandCard
import com.psmultitools.app.ui.FileInput
import com.psmultitools.app.ui.FileState
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.OutputRow
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.RowDivider
import com.psmultitools.app.ui.SecondaryButton
import com.psmultitools.app.ui.Section
import com.psmultitools.app.ui.Text
import com.psmultitools.app.ui.TextInput
import com.psmultitools.app.ui.ToolPage
import com.psmultitools.app.ui.onlyFiles
import com.psmultitools.app.ui.open
import com.psmultitools.core.DetailRow
import com.psmultitools.core.formats.SfoFile
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.describe
import com.psmultitools.core.io.readAll
import com.psmultitools.core.io.uniqueName
import com.psmultitools.core.packages.PbpFile
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Splits a PBP file into its eight parts and builds a PBP file from single files. */
internal class PbpTool(info: ToolInfo) : PackageTool(info) {
    private class Content(val card: PackageCard, val parts: List<DetailRow>, val folder: String)

    private var isBuilding by mutableStateOf(false)
    private val source = FileState()
    private var content by mutableStateOf<Content?>(null)

    private val parts = PbpFile.names.associateWith { FileState() }

    private var name by mutableStateOf(USUAL_NAME)

    /** The last name that did not come from the user. */
    private var suggestion = USUAL_NAME

    override fun open(files: List<StorageEntry>) = launch {
        if (!isFree()) return@launch
        val file = files.onlyFiles().firstOrNull() ?: return@launch
        isBuilding = false
        source.set(file)
        show(file)
    }

    private fun choose(building: Boolean) {
        if (building == isBuilding) return
        isBuilding = building
        // The last result belongs to the other half of the page.
        result = null
        log.clear()
    }

    private suspend fun show(file: StorageFile) {
        content = null
        val read = load(t("Reading {0}", file.name)) {
            PbpFile.open(file).use { pbp ->
                val card = cardOf(file, null, ByteSize.format(file.size), more = listOf(pbp.content.label))
                val stem = FileNames.stem(file.name)
                // Every game has a file with this name, so it says nothing about the content.
                val folder = if (stem.equals("EBOOT", ignoreCase = true)) card.head.title.ifEmpty { pbp.discId } else stem
                Content(card, pbp.sections.filter { !it.isEmpty }.map { DetailRow(it.name, ByteSize.format(it.size)) }, FileNames.clean(folder).ifEmpty { "EBOOT" })
            }
        }
        content = read
        if (read == null) source.error = takeError()
    }

    private fun extract() = launch {
        val file = source.require() ?: return@launch
        val name = content?.folder ?: FileNames.stem(file.name)
        perform(t("Unpack a PBP")) { operation ->
            PbpFile.open(file).use { pbp ->
                val packages = packagesFolder()
                val folder = packages.folder(packages.uniqueName(name, isFolder = true))
                val written = pbp.extract(folder, operation)
                val names = Texts.listOf(written.map { it.name })
                ToolResult(t(written.size, "{0} part was written: {1}.", "{0} parts were written: {1}.", written.size, names), files = listOf(folder))
            }
        }
    }

    /** Takes the parts out of a folder by their names. */
    private suspend fun fill(files: List<StorageFile>) {
        for ((name, state) in parts) files.firstOrNull { it.name.equals(name, ignoreCase = true) }?.let(state::set)
        if (parts.values.all { it.file == null }) result = ToolResult(t("There is no file with the name of a part in this folder."), ResultState.Bad)
        suggest()
    }

    private suspend fun suggest() {
        val file = parts.getValue(PARAMETERS).file
        val title = if (file == null || file.size > MOST_SFO) "" else withContext(Dispatchers.IO) { runCatching { file.open().use { SfoFile.tryParse(it.readAll()) }?.text("TITLE") }.getOrNull() }.orEmpty()
        val better = if (title.isBlank()) USUAL_NAME else FileNames.clean(title.split(Regex("\\s+")).joinToString(" ").trim()) + EXTENSION
        if (name.isBlank() || name == suggestion) name = better
        suggestion = better
    }

    private fun build() = launch {
        parts.values.forEach { it.error = null }
        if (REQUIRED.count { parts.getValue(it).require() == null } > 0) return@launch
        val files = parts.mapValues { it.value.file }
        val problems = withContext(Dispatchers.IO) { files.mapNotNull { (name, file) -> file?.let { runCatching { PbpFile.checkPart(name, it) }.getOrElse(::describe) }?.let { name to it } } }
        for ((name, problem) in problems) parts.getValue(name).error = problem
        if (problems.isNotEmpty()) return@launch
        val wanted = FileNames.clean(name.trim().ifEmpty { suggestion }).let { if (it.endsWith(EXTENSION, ignoreCase = true)) it else it + EXTENSION }
        perform(t("Build a PBP")) { operation ->
            val folder = packagesFolder()
            val file = PbpFile.pack(files.values.toList(), folder, folder.uniqueName(wanted), operation)
            ToolResult(t("{0} was built ({1}).", file.name, ByteSize.format(file.size)), files = listOf(file), actions = listOfNotNull(nextStep("pkg.info", t("Show package"), listOf(file))))
        }
    }

    @Composable
    override fun Page() = ToolPage(this) {
        ChipChoice(isBuilding, listOf(false, true), ::choose, enabled = !isBusy, icon = { if (it) AppIcons.PackagePlus else AppIcons.PackageOpen }) { if (it) t("Build a PBP") else t("Unpack a PBP") }
        if (isBuilding) Build() else Extract()
    }

    @Composable
    private fun Extract() {
        AppCard { FileInput(source, t("PBP file"), enabled = !isBusy) { file -> if (file != null) launch { show(file) } } }
        content?.let { shown ->
            GameCard(shown.card.head) {
                RowDivider()
                Column(Modifier.widthIn(max = 360.dp), Arrangement.spacedBy(6.dp)) {
                    shown.parts.forEach { part ->
                        Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp)) {
                            Text(part.label, Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium, color = palette.fg)
                            Hint(part.value)
                        }
                    }
                }
            }
            shown.card.warning?.let { WarningNotice(it) }
        }
        AppCard {
            OutputRow(!isBusy)
            Hint(t("The files go into the folder {0}.", PACKAGES))
            PrimaryButton(t("Unpack"), AppIcons.PackageOpen, Modifier.fillMaxWidth(), !isBusy, ::extract)
        }
    }

    @Composable
    private fun Build() {
        val picker = rememberLauncherForActivityResult(ChooseFolder) { uri ->
            if (uri != null) {
                launch {
                    try {
                        fill(withContext(Dispatchers.IO) { Documents.folder(AppHost.context, uri).list().filterIsInstance<StorageFile>() })
                    } catch (error: Exception) {
                        showError(error)
                    }
                }
            }
        }
        Section(t(mark("parts of a PBP file such as PARAM.SFO and ICON0.PNG", "Parts")), help = t("Choose the files one by one, or a folder that has them with the names of the parts.")) {
            SecondaryButton(t("Choose folder"), AppIcons.FolderOpen, enabled = !isBusy) { picker.open(null) }
            for (name in REQUIRED) PartInput(name)
        }
        val optional = parts.keys - REQUIRED.toSet()
        val chosen = optional.filter { parts.getValue(it).file != null }
        ExpandCard(t("Optional parts"), summary = Texts.listOf(chosen.ifEmpty { optional.toList() })) { for (name in optional) PartInput(name) }
        // The closed card hides the fields.
        for (name in chosen) parts.getValue(name).error?.let { ErrorText(Texts.titled(name, it)) }
        AppCard {
            TextInput(name, { name = it }, t("Save the PBP as"), enabled = !isBusy)
            OutputRow(!isBusy)
            Hint(t("The files go into the folder {0}.", PACKAGES))
            PrimaryButton(t("Build"), AppIcons.PackagePlus, Modifier.fillMaxWidth(), !isBusy, ::build)
        }
    }

    @Composable
    private fun PartInput(name: String) = FileInput(parts.getValue(name), name, enabled = !isBusy, canClear = true) { if (name == PARAMETERS) launch { suggest() } }

    private companion object {
        const val PARAMETERS = "PARAM.SFO"
        const val EXTENSION = ".PBP"
        const val USUAL_NAME = "game$EXTENSION"
        const val MOST_SFO = 1 shl 20
        val REQUIRED = listOf(PARAMETERS, "DATA.PSP")
    }
}
