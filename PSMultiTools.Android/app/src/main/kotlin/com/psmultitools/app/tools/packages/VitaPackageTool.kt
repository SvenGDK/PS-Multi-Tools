package com.psmultitools.app.tools.packages

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.ExpandCard
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.OutputRow
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.Section
import com.psmultitools.app.ui.TextInput
import com.psmultitools.app.ui.ToolPage
import com.psmultitools.app.ui.onlyFiles
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.uniqueName
import com.psmultitools.core.packages.NpPackage
import com.psmultitools.core.packages.VitaContent
import com.psmultitools.core.packages.VitaPackageExtractor
import com.psmultitools.core.text.t

/** Extracts packages for the PS Vita, also those with PSP and PS1 games. The user enters the zRIF license key, and it stays on the device. */
internal class VitaPackageTool(info: ToolInfo) : PackageTool(info) {
    private val source = PackageState()
    private var card by mutableStateOf<PackageCard?>(null)
    private var content by mutableStateOf<VitaContent?>(null)
    private var license by mutableStateOf("")

    override fun open(files: List<StorageEntry>) = launch {
        if (!isFree() || !source.choose(files.onlyFiles())) return@launch
        val chosen = source.value ?: return@launch
        card = null
        content = null
        license = ""
        val shown = load(t("Reading {0}", chosen.file.name)) { read(chosen) }
        if (shown == null) {
            source.error = takeError()
            return@launch
        }
        content = shown.first
        card = shown.second
    }

    private fun read(chosen: ChosenPackage): Pair<VitaContent, PackageCard> = VitaPackageExtractor.open(chosen.file).use { pack ->
        val card = cardOf(chosen)
        val problem = if (pack.isComplete) null else t("The package is incomplete: {0} of {1}.", ByteSize.format(pack.size), ByteSize.format(pack.expectedSize))
        val icon = card.head.icon ?: NpPackage.open(chosen.file).use { it.readFile("sce_sys/icon0.png") }
        val tags = listOf(pack.content.label) + card.head.tags.filterIndexed { index, _ -> index > 2 }
        pack.content to PackageCard(GameHead(pack.title.ifEmpty { card.head.title }, pack.contentId, tags, icon), problem)
    }

    private fun start() = launch {
        val chosen = source.require() ?: return@launch
        val name = folderFor(FOLDER) { operation -> findTaken(chosen, operation) } ?: return@launch
        val key = license
        perform(t("Extracting the package")) { operation ->
            val target = AppHost.output.open().folder(name)
            VitaPackageExtractor.open(chosen.file).use { it.extract(target, key, operation) }
            ToolResult(t("The package was extracted into {0}.", target.name), files = listOf(target))
        }
    }

    /** The folder has other games, too. Only old files of this one are in the way. */
    private fun findTaken(chosen: ChosenPackage, operation: Operation): Taken? {
        val output = AppHost.output.find() ?: return null
        val target = output.find(FOLDER) as? StorageFolder ?: return null
        val (old, isLocked) = VitaPackageExtractor.open(chosen.file).use { pack -> pack.existing(target)?.let { it to pack.isLocked(target) } } ?: return null
        if (!isLocked && old is StorageFolder && !old.isFilled(operation)) return null
        val question = if (old is StorageFolder) t("{0} already contains files. Files with the same name are replaced.", old.location) else t("{0} is already in {1}.", old.name, FOLDER)
        return Taken(t("Replace files"), question, isLocked, output.uniqueName(FOLDER, isFolder = true))
    }

    @Composable
    override fun Page() = ToolPage(this) {
        AppCard { PackageField(source, t("PS Vita package"), !isBusy, help = "", onFiles = ::open) }
        card?.let { shown ->
            GameCard(shown.head)
            shown.warning?.let { WarningNotice(it) }
        }
        content?.let { License(it) }
        AppCard {
            OutputRow(!isBusy)
            Hint(t("Copy the content of the folder {0} to ux0: of the console, for example with VitaShell. Then choose \"Refresh livearea\" there.", FOLDER))
            PrimaryButton(t("Extract"), AppIcons.PackageOpen, Modifier.fillMaxWidth(), !isBusy, ::start)
        }
    }

    /** In sight for games that need it, else only for those who look for it. */
    @Composable
    private fun License(content: VitaContent) {
        val help = t("A Vita game needs its zRIF key to be usable. PSP, PS1 and theme packages need none. PS Multi Tools does not look up keys.")
        if (content.needsLicense) {
            Section(t("License"), help = help) { LicenseInput() }
        } else if (content.usesLicense) {
            ExpandCard(t("License"), summary = t("zRIF key (optional)")) {
                Hint(help)
                LicenseInput()
            }
        }
    }

    @Composable
    private fun LicenseInput() =
        TextInput(
            license,
            { license = it },
            t("zRIF key (optional)"),
            placeholder = t("Paste the zRIF key of the game"),
            enabled = !isBusy,
            isCode = true,
            lines = 3,
            trailing = { PasteAction(license, !isBusy) { license = it } },
        )

    private companion object {
        /** Has the folders of a memory card of the console. */
        const val FOLDER = "PS Vita"
    }
}
