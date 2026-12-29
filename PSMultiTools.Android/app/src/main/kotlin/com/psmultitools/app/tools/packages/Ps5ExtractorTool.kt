package com.psmultitools.app.tools.packages

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.ResultAction
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.ExpandCard
import com.psmultitools.app.ui.SwitchRow
import com.psmultitools.core.extract.Ps5ExtractOptions
import com.psmultitools.core.extract.Ps5PackageExtractor
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.packages.Ps5Package
import com.psmultitools.core.packages.Ps5PackageType
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t

/** Extracts PS5 packages: everything from fake-signed ones and packages for debug mode, the metadata from packages of the store. */
internal class Ps5ExtractorTool(info: ToolInfo) : ExtractorTool(info) {
    private var withInstallationData by mutableStateOf(false)

    override val label: String
        @Composable get() = t("PS5 package")

    override fun read(chosen: ChosenPackage): PackageCard = cardOf(chosen, isLocked = chosen.read { file, neighbours -> Ps5Package.open(file, neighbours).use { it.type != Ps5PackageType.Debug } })

    private fun openPackage(chosen: ChosenPackage, operation: Operation): Ps5PackageExtractor {
        // A locked package only gives its metadata, without any options. It is there even when parts are missing.
        if (card?.isLocked == true) return chosen.read { file, neighbours -> Ps5PackageExtractor.open(file, Ps5ExtractOptions(), operation, neighbours) }
        return Ps5PackageExtractor.open(chosen.whole(), Ps5ExtractOptions(passcode.text.ifEmpty { USUAL_PASSCODE }, withInstallationData = withInstallationData), operation)
    }

    override fun list(chosen: ChosenPackage, operation: Operation): List<ListedFile> = openPackage(chosen, operation).use { pack -> pack.files.map { ListedFile(it.path, it.size, isEncrypted = false) } }

    override fun extract(chosen: ChosenPackage, paths: Set<String>?, operation: Operation, target: () -> StorageFolder): ToolResult = openPackage(chosen, operation).use { pack ->
        val folder = target()
        val result = pack.extract(folder, operation, paths)
        val left = result.encrypted.size
        val check = AppHost.tools.find("ps5.app-check")
        ToolResult(
            Texts.sentences(
                t(result.files, "{0} file was extracted.", "{0} files were extracted.", result.files),
                if (pack.hasGameFiles) null else t("The game files are encrypted and were left out."),
                if (left == 0) null else t(left, "{0} encrypted file was left out.", "{0} encrypted files were left out.", left),
            ),
            files = listOf(folder),
            actions = if (check == null || !pack.hasGameFiles || paths != null) emptyList() else listOf(ResultAction(check.name, check.icon) { AppHost.openTool(check.id, listOf(folder)) }),
        )
    }

    @Composable
    override fun Options() {
        val card = card ?: return
        if (card.isLocked) {
            InfoNotice(t("The game files of store packages are encrypted with a key that only a console has. Only param.json, pictures, trophies and tables can be extracted from this package."))
            return
        }
        if (passcode.isNeeded) AppCard { PackagePasscode() }
        val content = if (withInstallationData) t("With the installation data (sce_suppl)") else t("Without the installation data (sce_suppl)")
        ExpandCard(t("Options"), summary = passcode.hiddenError ?: content) {
            if (!passcode.isNeeded) PackagePasscode()
            SwitchRow(
                withInstallationData,
                {
                    withInstallationData = it
                    update()
                },
                t("Also extract the installation data (sce_suppl)"),
                help = t("Tables for the installer. They are not needed to run or repack the app."),
                enabled = !isWorking,
            )
        }
    }

    @Composable
    private fun PackagePasscode() =
        PasscodeInput(passcode, t("Fake-signed packages only need it for their network files and licenses. If you enter nothing, the app uses 32 zeros, like most packages."), !isWorking)
}
