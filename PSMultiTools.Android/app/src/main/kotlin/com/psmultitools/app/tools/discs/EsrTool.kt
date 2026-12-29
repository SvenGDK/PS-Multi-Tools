package com.psmultitools.app.tools.discs

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.JobKind
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.FileInput
import com.psmultitools.app.ui.FileState
import com.psmultitools.app.ui.SwitchRow
import com.psmultitools.app.ui.ToolPage
import com.psmultitools.app.ui.onlyFiles
import com.psmultitools.core.discs.EsrJobs
import com.psmultitools.core.discs.EsrPatch
import com.psmultitools.core.discs.EsrState
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.describe
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t

/** Adds the ESR patch to PS2 DVD images and removes it. */
internal class EsrTool(info: ToolInfo) : DiscTool(info) {
    override val folderName = "Disc images"

    private val image = FileState()
    private val name = NameState()
    private var known by mutableStateOf<Known?>(null)

    /** Writes a changed copy. Otherwise the job changes the chosen file itself. */
    private var keepsOriginal by mutableStateOf(true)
    private var calls by mutableIntStateOf(0)

    /** @property canEdit False when the app may only read the file. */
    private class Known(val state: EsrState, val canEdit: Boolean)

    private val isAdding: Boolean get() = known?.state?.isPatched != true

    override fun open(files: List<StorageEntry>) {
        if (!isFree()) return
        image.set(files.onlyFiles().firstOrNull() ?: return)
        choose()
    }

    private fun choose() {
        clearJob()
        known = null
        val file = image.file ?: return stopReading()
        name.set(EsrJobs.copyName(file.name, isAdding = true))
        readState(file)
    }

    private fun readState(file: StorageFile) = read({ Known(EsrPatch.check(file), canEdit(file)) }) { result ->
        result.onSuccess {
            known = it
            name.set(EsrJobs.copyName(file.name, isAdding))
            if (!it.canEdit) keepsOriginal = true
        }.onFailure { image.error = describe(it) }
    }

    private fun canEdit(file: StorageFile): Boolean = runCatching { file.edit().close() }.isSuccess

    private fun change() = start {
        val file = image.require()
        if (file == null) {
            calls++
            return@start
        }
        val isAdding = isAdding
        val wanted = if (keepsOriginal) name.require(".iso") ?: return@start else null
        val warning = look { EsrJobs.warning(file, isAdding) }.getOrElse {
            showError(it)
            return@start
        }
        if (warning != null && !AppHost.dialogs.confirm(t("The image has data where the patch goes"), warning, t("Add patch"), isDangerous = true)) return@start
        if (wanted != null) {
            val target = chooseName(wanted) ?: return@start
            write(t("Creating {0}", target)) { operation, folder -> EsrJobs.copy(file, isAdding, folder, target, operation) }
        } else {
            run(t("Changing {0}", file.name), JobKind.Short) { EsrJobs.change(file, isAdding, it) } ?: return@start
            readState(file)
        }
    }

    private fun actionText(): String = if (isAdding) t("Add patch") else t("Remove patch")

    @Composable
    override fun Page() = ToolPage(this) {
        val known = known
        AppCard {
            Called(calls, { calls = 0 }) {
                FileInput(image, t("PS2 disc image"), t("Only DVD games. ESR cannot start CD games from a burned disc."), !isLocked, canClear = true) { choose() }
            }
            if (known != null) {
                val explanation = if (isAdding) t("A burned disc of the image looks like a video DVD, so ESR can start it.") else t("Brings back the original image.")
                val (icon, color) = when {
                    known.state.isPatched -> AppIcons.CircleCheck to palette.ok
                    known.state.isAreaFree -> AppIcons.Info to palette.accentText
                    else -> AppIcons.TriangleExclamationPoint to palette.warn
                }
                FactRow(icon, EsrJobs.label(known.state), Texts.titled(actionText(), explanation), color)
            }
            if (isReading) ReadingRow(t("Reading the disc"))
        }
        SaveCard(actionText(), if (isAdding) AppIcons.CircleCheck else AppIcons.Undo2, !isLocked && !isReading, ::change, hasOutput = keepsOriginal) {
            // A file that the app may only read stays as it is in any case.
            if (known?.canEdit != false) {
                SwitchRow(
                    keepsOriginal, { keepsOriginal = it }, t("Keep the original and change a copy"),
                    help = t("Off: the file itself is changed. 14 sectors at its start are different then. The patch can be removed again at any time."), enabled = !isLocked,
                )
            }
            if (keepsOriginal) NameInput(name, !isLocked)
        }
    }
}
