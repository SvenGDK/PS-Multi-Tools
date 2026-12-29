package com.psmultitools.app.tools.packages

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.ResultState
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.shell.DialogChoice
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.FolderInput
import com.psmultitools.app.ui.FolderState
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.SecondaryButton
import com.psmultitools.app.ui.SwitchRow
import com.psmultitools.app.ui.Text
import com.psmultitools.app.ui.ToolPage
import com.psmultitools.core.Outcome
import com.psmultitools.core.OutcomeState
import com.psmultitools.core.formats.FileInspector
import com.psmultitools.core.formats.FileKind
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.ps5.SignedPrograms
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Fake signs all decrypted programs in the folder of an app and can bring the originals back. */
internal class FakeSignTool(info: ToolInfo) : PackageTool(info) {
    private val source = FolderState()
    private var head by mutableStateOf<GameHead?>(null)
    private var content by mutableStateOf<SignedPrograms.Content?>(null)
    private var keepsOriginals by mutableStateOf(true)

    override fun open(files: List<StorageEntry>) = launch {
        val folder = files.firstOrNull() as? StorageFolder ?: return@launch
        if (!isFree()) return@launch
        source.set(folder)
        show(folder)
    }

    private suspend fun show(folder: StorageFolder) {
        head = null
        content = null
        val (card, programs) = load(t("Reading {0}", folder.name)) { operation -> headOf(folder) to SignedPrograms.read(folder, operation) } ?: run {
            source.error = takeError()
            return
        }
        head = card
        content = programs
    }

    /** Folders without param.json have no picture and no title. Their programs can be signed all the same. */
    private fun headOf(folder: StorageFolder): GameHead = try {
        if (FileInspector.identify(folder) == FileKind.Ps5Folder) cardOf(folder).head else null
    } catch (_: UserException) {
        null
    } ?: GameHead(folder.name, "", emptyList(), null)

    private fun sign() = launch {
        val folder = source.require() ?: return@launch
        val found = content ?: return@launch
        var replacesBackups = false
        if (!keepsOriginals) {
            val text = t(
                found.decrypted,
                "{0} decrypted program will be replaced. Without a backup it cannot be changed again.",
                "{0} decrypted programs will be replaced. Without a backup they cannot be changed again.",
                found.decrypted,
            )
            if (!AppHost.dialogs.confirm(t("Sign without backups?"), text, t("Sign"), isDangerous = true)) return@launch
        } else if (found.older > 0) {
            replacesBackups = AppHost.dialogs.choose(
                t("There are older backups"),
                listOf(DialogChoice(false, t("Keep the older ones")), DialogChoice(true, t("Replace them"))),
                t(found.older, "{0} decrypted program has a backup from an earlier run (.esbak).", "{0} decrypted programs have a backup from an earlier run (.esbak).", found.older),
            ) ?: return@launch
        }
        val keeps = keepsOriginals
        run(folder, t("Signing programs")) { SignedPrograms.sign(folder, keeps, replacesBackups, it) }
    }

    private fun restore() = launch {
        val folder = source.require() ?: return@launch
        run(folder, t("Restoring programs")) { SignedPrograms.restore(folder, it) }
    }

    private suspend fun run(folder: StorageFolder, title: String, work: (Operation) -> Outcome) {
        perform(title) { operation ->
            val outcome = work(operation)
            ToolResult(outcome.message, stateOf(outcome.state), outcome.files, actions = if (outcome.state == OutcomeState.Good) listOfNotNull(nextStep("ps5.app-check", t("Check PS5 app"), listOf(folder))) else emptyList())
        }
        // A cancelled job has changed a part of the programs, too.
        content = withContext(Dispatchers.IO) { runCatching { SignedPrograms.read(folder, Operation()) }.getOrDefault(content) }
    }

    private fun stateOf(state: OutcomeState): ResultState = when (state) {
        OutcomeState.Good -> ResultState.Good
        OutcomeState.Warning -> ResultState.Warning
        OutcomeState.Bad -> ResultState.Bad
    }

    @Composable
    override fun Page() = ToolPage(this) {
        AppCard {
            FolderInput(source, t("Folder of the app or game"), enabled = !isBusy) { folder -> if (folder != null) launch { show(folder) } }
        }
        val found = content ?: return@ToolPage
        GameCard(head ?: return@ToolPage, AppIcons.Folder) {
            Text(countsOf(found), color = palette.fg)
            if (found.decrypted > 0) {
                SwitchRow(
                    keepsOriginals,
                    { keepsOriginals = it },
                    t("Keep the originals as .esbak"),
                    help = t("They are needed to change the programs again. Packages made with PS Multi Tools leave them out."),
                    enabled = !isBusy,
                )
                PrimaryButton(t("Fake sign"), AppIcons.Signature, Modifier.fillMaxWidth(), !isBusy, ::sign)
            } else {
                Hint(t("There are no decrypted programs in this folder. Signed ones do not have to be signed again."))
            }
            if (found.backups > 0) SecondaryButton(t("Restore the originals"), AppIcons.RotateCcw, enabled = !isBusy, onClick = ::restore)
        }
    }

    private fun countsOf(found: SignedPrograms.Content): String = Texts.titled(
        t("Programs and libraries"),
        Texts.listOf(
            listOf(
                t(found.decrypted, "{0} decrypted", "{0} decrypted", found.decrypted),
                t(found.signed, "{0} signed", "{0} signed", found.signed),
                if (found.backups > 0) t(found.backups, "{0} backup", "{0} backups", found.backups) else null,
            ),
        ),
    )
}
