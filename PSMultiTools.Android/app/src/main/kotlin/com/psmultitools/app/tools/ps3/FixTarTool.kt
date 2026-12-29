package com.psmultitools.app.tools.ps3

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import com.psmultitools.app.AppHost
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.FilesInput
import com.psmultitools.app.ui.FilesState
import com.psmultitools.app.ui.OutputRow
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.SwitchRow
import com.psmultitools.app.ui.ToolPage
import com.psmultitools.app.ui.onlyFiles
import com.psmultitools.app.ui.scrolledTo
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.ps3.TarFixer
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t

/** Writes the owner data into TAR archives that the updater of the PS3 expects. */
internal class FixTarTool(info: ToolInfo) : Tool(info) {
    private val archives = FilesState()
    private var keepsCopies by mutableStateOf(true)

    override fun open(files: List<StorageEntry>) {
        if (!isFree()) return
        clearResult()
        archives.set(files.onlyFiles())
    }

    private fun fix() = launch {
        val files = archives.require() ?: return@launch
        val withCopies = keepsCopies
        perform(t("Fixing {0}", Texts.firstOf(files.map { it.name }, 2))) { TarFixer.fix(files, if (withCopies) AppHost.output.open() else null, it).toResult() }
    }

    @Composable
    override fun Page() = ToolPage(this) {
        AppCard(Modifier.scrolledTo(archives.error != null)) { FilesInput(archives, t("TAR archives"), t("The archives themselves are changed. The files inside stay the same."), !isBusy) }
        AppCard {
            SwitchRow(keepsCopies, { keepsCopies = it }, t("Keep a copy with the extension .bak"), enabled = !isBusy)
            // Files from the system picker have no neighbors, so the copies go into the folder for results.
            if (keepsCopies) OutputRow(!isBusy)
        }
        PrimaryButton(t("Fix headers"), AppIcons.Wrench, Modifier.fillMaxWidth(), !isBusy, ::fix)
    }
}
