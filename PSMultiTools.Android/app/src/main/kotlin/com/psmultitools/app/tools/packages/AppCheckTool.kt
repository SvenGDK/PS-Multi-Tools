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
import com.psmultitools.app.ui.FolderInput
import com.psmultitools.app.ui.FolderState
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.ToolPage
import com.psmultitools.core.formats.FileInspector
import com.psmultitools.core.formats.FileKind
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.packages.Ps5LaunchCheck
import com.psmultitools.core.text.t

/** Tells whether the app or game in a folder can start. */
internal class AppCheckTool(info: ToolInfo) : PackageTool(info) {
    private val source = FolderState()
    private var head by mutableStateOf<GameHead?>(null)

    override fun open(files: List<StorageEntry>) = launch {
        val folder = files.firstOrNull() as? StorageFolder ?: return@launch
        if (!isFree()) return@launch
        source.set(folder)
        show(folder)
    }

    /** Folders without param.json show nothing. The check tells what is wrong with them. */
    private suspend fun show(folder: StorageFolder) {
        head = null
        val read = load(t("Reading {0}", folder.name)) {
            try {
                if (FileInspector.identify(folder) == FileKind.Ps5Folder) listOf(cardOf(folder).head) else emptyList()
            } catch (_: UserException) {
                emptyList()
            }
        }
        if (read == null) source.error = takeError()
        head = read?.firstOrNull()
    }

    private fun start() = launch {
        val folder = source.require() ?: return@launch
        perform(t("Checking the app")) { operation ->
            val found = Ps5LaunchCheck.run(folder, operation)
            resultOf(
                found.report,
                listOfNotNull(
                    if (found.canBePacked) nextStep("ps5.pkg.builder", t("Build package"), listOf(folder)) else null,
                    if (found.hasUnsigned) nextStep("ps5.fself", t("Fake sign programs"), listOf(folder)) else null,
                ),
            )
        }
    }

    @Composable
    override fun Page() = ToolPage(this) {
        AppCard {
            FolderInput(source, t("Folder of the app or game"), t("The files are only read."), !isBusy) { folder -> if (folder != null) launch { show(folder) } }
            if (head == null) PrimaryButton(t("Check"), AppIcons.Rocket, Modifier.fillMaxWidth(), !isBusy, ::start)
        }
        head?.let { GameCard(it) { PrimaryButton(t("Check"), AppIcons.Rocket, Modifier.fillMaxWidth(), !isBusy, ::start) } }
    }
}
