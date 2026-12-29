package com.psmultitools.app.tools.packages

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.ResultAction
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.ChoiceInput
import com.psmultitools.app.ui.ExpandCard
import com.psmultitools.core.extract.Ps4ExtractLayout
import com.psmultitools.core.extract.Ps4PackageExtractor
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.at
import com.psmultitools.core.packages.Ps4Package
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t

/** Extracts the files of a PS4 fake package, or of a retail package with its passcode. */
internal class Ps4PackageTool(info: ToolInfo) : ExtractorTool(info) {
    private var layout by mutableStateOf(Ps4ExtractLayout.Application)

    override val label: String
        @Composable get() = t("PS4 package")

    override fun read(chosen: ChosenPackage): PackageCard {
        // Other packages fail here with a clear message.
        chosen.read { file, _ -> Ps4Package.open(file).close() }
        return cardOf(chosen)
    }

    private fun openPackage(chosen: ChosenPackage, operation: Operation) = Ps4PackageExtractor.open(chosen.whole(), passcode.text.ifEmpty { null }, operation)

    override fun list(chosen: ChosenPackage, operation: Operation): List<ListedFile> = openPackage(chosen, operation).use { pack -> pack.files.map { ListedFile(it.path, it.size, isEncrypted = false) } }

    override fun extract(chosen: ChosenPackage, paths: Set<String>?, operation: Operation, target: () -> StorageFolder): ToolResult = openPackage(chosen, operation).use { pack ->
        val folder = target()
        val count = pack.extract(folder, layout, operation, paths)
        val sfo = if (AppHost.tools.find(SFO_EDITOR) == null) null else folder.at("sce_sys/param.sfo") ?: folder.at("Sc0/param.sfo")
        ToolResult(
            t(count, "{0} file was extracted.", "{0} files were extracted.", count),
            files = listOf(folder),
            actions = listOfNotNull(sfo?.let { file -> ResultAction(t("Open PARAM.SFO"), { AppIcons.Table }) { AppHost.openTool(SFO_EDITOR, listOf(file)) } }),
        )
    }

    override fun targetOf(path: String): String = when {
        layout == Ps4ExtractLayout.Application -> path
        path.startsWith(SYSTEM) -> "Sc0/" + path.removePrefix(SYSTEM)
        else -> "Image0/$path"
    }

    @Composable
    override fun Options() {
        if (passcode.isNeeded) AppCard { PackagePasscode() }
        ExpandCard(t("Options"), summary = passcode.hiddenError ?: Texts.titled(t("Folder layout"), nameOf(layout))) {
            ChoiceInput(layout, Ps4ExtractLayout.entries, { layout = it }, t("Folder layout"), help = detailOf(layout), enabled = !isBusy, detail = ::detailOf, text = ::nameOf)
            if (!passcode.isNeeded) PackagePasscode()
        }
    }

    @Composable
    private fun PackagePasscode() =
        PasscodeInput(passcode, t("Fake packages need none. A retail package only opens with the passcode it was built with."), !isWorking)

    private fun nameOf(layout: Ps4ExtractLayout): String = if (layout == Ps4ExtractLayout.Application) t("One app folder (sce_sys inside)") else t("Image0 and Sc0")

    private fun detailOf(layout: Ps4ExtractLayout): String =
        if (layout == Ps4ExtractLayout.Application) t("The layout a PS4 uses. Emulators and the library read it.") else t("The two folders of the PS4 publishing tools.")

    private companion object {
        const val SYSTEM = "sce_sys/"
    }
}

/** The tool for PARAM.SFO files. */
internal const val SFO_EDITOR = "sfo.editor"
