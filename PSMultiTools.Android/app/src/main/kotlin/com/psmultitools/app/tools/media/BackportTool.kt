package com.psmultitools.app.tools.media

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import com.psmultitools.app.AppHost
import com.psmultitools.app.AppLog
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.tools.packages.GameCard
import com.psmultitools.app.tools.packages.GameHead
import com.psmultitools.app.tools.packages.InfoNotice
import com.psmultitools.app.tools.packages.WarningNotice
import com.psmultitools.app.tools.packages.cardOf
import com.psmultitools.app.tools.packages.nextStep
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.ChoiceInput
import com.psmultitools.app.ui.FolderInput
import com.psmultitools.app.ui.FolderState
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.Section
import com.psmultitools.app.ui.SwitchRow
import com.psmultitools.core.OutcomeState
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.ps5.Backport
import com.psmultitools.core.ps5.Ps5Sdk
import com.psmultitools.core.text.t
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Sets a lower SDK version in decrypted programs. For 6.xx and 7.xx it also patches system libraries into "fakelib". */
internal class BackportTool(info: ToolInfo) : Tool(info) {
    private val folder = FolderState()

    /** The game in the chosen folder. */
    private var game by mutableStateOf<GameHead?>(null)
    private var sdk by mutableStateOf(Ps5Sdk.default)
    private var keepsOriginals by mutableStateOf(true)
    private var patchesLibraries by mutableStateOf(false)

    override fun open(files: List<StorageEntry>) {
        val chosen = files.firstNotNullOfOrNull { it as? StorageFolder } ?: return
        if (!isFree()) return
        folder.set(chosen)
        read(chosen)
    }

    /** Folders without a game are fine, too. Then there is only no card. */
    private fun read(chosen: StorageFolder?) = launch {
        game = null
        // The last result says nothing about this folder.
        result = null
        log.clear()
        if (chosen == null) return@launch
        val found = withContext(Dispatchers.IO) {
            try {
                cardOf(chosen).head
            } catch (error: Exception) {
                AppLog.info("Backport", "No game in ${chosen.name}: $error")
                null
            }
        }
        if (folder.folder === chosen) game = found
    }

    private fun start() = launch {
        val chosen = folder.require() ?: return@launch
        val target = sdk
        val keeps = keepsOriginals
        if (!keeps && !AppHost.dialogs.confirm(t("Change SDK version"), t("{0} will be changed without a backup.", chosen.name), t("Change SDK version"), isDangerous = true)) return@launch
        val withPatches = patchesLibraries && Backport.hasPatches(target)
        perform(t("Changing the SDK version")) { operation ->
            val outcome = Backport.run(chosen, target, keeps, if (withPatches) Backport.patches(target) else emptyMap(), operation)
            outcome.toResult(listOfNotNull(if (outcome.state == OutcomeState.Good) nextStep("ps5.fself", t("Fake sign programs"), listOf(chosen)) else null))
        }
    }

    @Composable
    override fun Page() = FormPage(
        this,
        {
            AppCard { FolderInput(folder, t("Folder with decrypted programs"), t("The folder of a game or any folder with decrypted ELF, PRX and SPRX files."), !isBusy, onChange = ::read) }
            game?.let { GameCard(it) }
        },
        {
            Options()
            Start()
        },
    )

    @Composable
    private fun Options() = Section(t("Options")) {
        // The marks keep "7.xx" together in Arabic and Persian. Otherwise the number comes last.
        ChoiceInput(sdk, Ps5Sdk.all, { sdk = it }, t("Firmware of the console"), enabled = !isBusy, detail = { it.detail }) { "\u2066${it.label}\u2069" }
        Hint(t("Afterwards the programs start on this version and on newer ones."))
        SwitchRow(keepsOriginals, { keepsOriginals = it }, t("Create backups (.bak)"), enabled = !isBusy)
        val hasPatches = Backport.hasPatches(sdk)
        SwitchRow(
            patchesLibraries && hasPatches,
            { patchesLibraries = it },
            t("Patch system libraries and save them fake-signed in fakelib"),
            help = if (hasPatches) t("The console loads these libraries instead of its own.") else t("There are patches for 6.xx and 7.xx only."),
            enabled = !isBusy && hasPatches,
        )
    }

    @Composable
    private fun Start() = AppCard {
        if (keepsOriginals) InfoNotice(t("The app changes the decrypted programs in this folder. The originals stay next to them with the extension .bak."))
        else WarningNotice(t("The app changes the decrypted programs in this folder. Without backups you cannot undo this."))
        PrimaryButton(t("Change SDK version"), AppIcons.ClockFading, Modifier.fillMaxWidth(), !isBusy, ::start)
    }
}
