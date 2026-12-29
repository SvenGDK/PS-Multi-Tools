package com.psmultitools.app.tools.packages

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.ExpandCard
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.SwitchRow
import com.psmultitools.app.ui.TextInput
import com.psmultitools.app.ui.ToolPage
import com.psmultitools.app.ui.onlyFiles
import com.psmultitools.core.extract.Ps5ProgramReader
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.packages.CheckState
import com.psmultitools.core.packages.Ps5Package
import com.psmultitools.core.packages.Ps5PackageCheck
import com.psmultitools.core.text.t

/** Checks a PS5 package before it goes to a console. */
internal class PackageCheckTool(info: ToolInfo) : PackageTool(info) {
    private val source = PackageState()
    private var card by mutableStateOf<PackageCard?>(null)
    private var withContent by mutableStateOf(true)
    private var contentId by mutableStateOf("")
    private var contentIdError by mutableStateOf<String?>(null)

    override fun open(files: List<StorageEntry>) = launch {
        if (!isFree() || !source.choose(files.onlyFiles())) return@launch
        val chosen = source.value ?: return@launch
        card = null
        card = load(t("Reading {0}", chosen.file.name)) {
            // Other packages fail here with a clear message.
            chosen.read { file, neighbours -> Ps5Package.open(file, neighbours).close() }
            cardOf(chosen)
        }
        if (card == null) source.error = takeError()
    }

    private fun start() = launch {
        val chosen = source.require() ?: return@launch
        // The field gets its text back in capital letters here. Changes while someone types can swallow letters.
        val id = contentId.trim().uppercase()
        contentId = id
        contentIdError = if (id.isEmpty() || CONTENT_ID.matches(id)) null else t("Enter a content ID such as IV9999-NPXS12345_00-XXXXXXXXXXXXXXXX.")
        if (contentIdError != null) return@launch
        perform(t("Checking the package")) { operation ->
            // All parts together are what a console gets, so nobody has to merge them for the check.
            val report = chosen.read { file, neighbours ->
                Ps5Package.open(file, neighbours).use { pack -> Ps5PackageCheck.run(pack, id, withContent, operation) { Ps5ProgramReader.open(file, operation, neighbours) } }
            }
            resultOf(
                report,
                listOfNotNull(
                    if (report.state == CheckState.Wrong || chosen.problem != null) null else nextStep(SENDER, t("Send to console"), chosen.entries),
                    if (chosen.parts.size > 1 && chosen.problem == null) nextStep("pkg.merger", t("Merge parts"), chosen.entries) else null,
                    nextStep("ps5.pkg.viewer", t("Show package"), chosen.entries),
                ),
            )
        }
    }

    @Composable
    override fun Page() = ToolPage(this) {
        AppCard { PackageField(source, t("PS5 package"), !isBusy, onFiles = ::open) }
        card?.let { shown ->
            GameCard(shown.head)
            shown.warning?.let { WarningNotice(it) }
        }
        ExpandCard(t("Options"), summary = contentIdError ?: contentId.ifBlank { t("Expected content ID") }, isOpenAtFirst = contentIdError != null) {
            TextInput(
                contentId,
                {
                    contentId = it
                    contentIdError = null
                },
                t("Expected content ID"),
                placeholder = "UP0000-PPSA00000_00-0000000000000000",
                help = t("Can be empty. An update needs the content ID of the installed game."),
                error = contentIdError,
                enabled = !isBusy,
                isCode = true,
            )
        }
        AppCard {
            SwitchRow(withContent, { withContent = it }, t("Look for damage"), help = t("Reads the complete file and compares it with its checksums. Large packages take a few minutes."), enabled = !isBusy)
            PrimaryButton(t("Check"), AppIcons.PackageCheck, Modifier.fillMaxWidth(), !isBusy && (source.value == null || card != null), ::start)
        }
    }

    private companion object {
        val CONTENT_ID = Regex("[A-Z]{2}[0-9]{4}-[A-Z]{4}[0-9]{5}_[0-9]{2}-[A-Z0-9]{16}")
    }
}
