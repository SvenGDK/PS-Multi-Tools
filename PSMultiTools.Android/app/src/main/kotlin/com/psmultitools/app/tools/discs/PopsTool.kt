package com.psmultitools.app.tools.discs

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.Chip
import com.psmultitools.app.ui.ChoiceInput
import com.psmultitools.app.ui.ExpandCard
import com.psmultitools.app.ui.SwitchRow
import com.psmultitools.app.ui.ToolPage
import com.psmultitools.app.ui.onlyFiles
import com.psmultitools.core.discs.CueSheet
import com.psmultitools.core.discs.DiscIds
import com.psmultitools.core.discs.MissingFilesException
import com.psmultitools.core.discs.Msf
import com.psmultitools.core.discs.PopsGap
import com.psmultitools.core.discs.PopsJobs
import com.psmultitools.core.discs.PopsOptions
import com.psmultitools.core.formats.FileInspector
import com.psmultitools.core.formats.FileKind
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.describe
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t

/** Converts PS1 disc images to VCD files for POPS on the PS2 and PSX, and back. */
internal class PopsTool(info: ToolInfo) : DiscTool(info) {
    override val folderName = "Disc images"

    private val source = SourceState()
    private val name = NameState()

    /** The direction: a VCD file becomes BIN/CUE, everything else becomes a VCD file. */
    private var isVcd by mutableStateOf(false)
    private var details by mutableStateOf<Details?>(null)
    private var gap by mutableStateOf(PopsGap.AsOnDisc)
    private var patchesVideo by mutableStateOf(false)
    private var enablesCheats by mutableStateOf(false)

    /** The user has started the conversion before all files were there. */
    private var isWaiting = false

    /** @property tracks Number of tracks, 0 for a VCD file. */
    private class Details(val isVcd: Boolean, val tracks: Int, val sectors: Int, val id: String?)

    override fun open(files: List<StorageEntry>) {
        if (!isFree()) return
        files.onlyFiles().let { if (it.isNotEmpty()) choose(it) }
    }

    private fun choose(files: List<StorageFile>) {
        val main = files.firstOrNull { CueSheet.isSheet(it.name) } ?: files.firstOrNull { PopsJobs.isVcd(it.name) } ?: files.minBy { it.name.lowercase() }
        source.set(main, files)
        isWaiting = false
        aim(PopsJobs.isVcd(main.name))
        readDetails()
    }

    private fun aim(isVcd: Boolean) {
        this.isVcd = isVcd
        val file = source.file ?: return
        name.set(if (isVcd) PopsJobs.cueName(file.name) else PopsJobs.vcdName(file.name))
    }

    private fun readDetails() {
        clearJob()
        details = null
        val file = source.file ?: return stopReading()
        val near = source.near
        read({ operation ->
            if (PopsJobs.isVcd(file.name) || FileInspector.identify(file) == FileKind.PopsImage) {
                Details(true, 0, 0, DiscIds.find(file, near, operation = operation))
            } else {
                val sheet = CueSheet.open(file, near)
                Details(false, sheet.tracks.size, sheet.sectorCount, DiscIds.find(file, near, operation = operation))
            }
        }) { result ->
            result.onSuccess {
                details = it
                if (it.isVcd != isVcd) aim(it.isVcd)
                if (isWaiting) convert()
            }.onFailure {
                if (it is MissingFilesException) source.missing = it else source.error = describe(it)
                source.calls++
            }
        }
    }

    private fun convert() = start {
        isWaiting = source.missing != null
        val file = source.require() ?: return@start
        val near = source.near
        val wanted = name.require(if (isVcd) ".cue" else ".VCD") ?: return@start
        if (isVcd) {
            // The BIN file gets the name of the sheet, so both must be free.
            val target = chooseName(wanted, { PopsJobs.existing(it, wanted).firstOrNull() }, { PopsJobs.freeCueName(it, wanted) }) ?: return@start
            write(t("Creating {0}", target)) { operation, folder -> PopsJobs.extract(file, folder, target, operation) }
        } else {
            val options = PopsOptions(gap.seconds, patchesVideo, enablesCheats)
            val target = chooseName(wanted) ?: return@start
            write(t("Creating {0}", target)) { operation, folder -> PopsJobs.create(file, near, folder, target, options, operation) }
        }
    }

    @Composable
    override fun Page() = ToolPage(this) {
        AppCard {
            SourceInput(source, t("PS1 disc image"), t("Disc images with one BIN file per track work too. The tracks are merged along the way."), !isLocked, ::choose, ::readDetails)
            details?.let {
                val tracks = if (it.isVcd) null else t(it.tracks, "{0} track", "{0} tracks", it.tracks)
                FactRow(AppIcons.ArrowLeftRight, if (it.isVcd) t("VCD to BIN/CUE") else t("BIN/CUE to VCD"), Texts.listOf(listOf(it.id, tracks, if (it.isVcd) null else Msf.format(it.sectors))))
            }
            if (isReading) ReadingRow(t("Reading the disc"))
        }
        if (!isVcd) Options()
        SaveCard(t("Convert"), AppIcons.ArrowLeftRight, !isLocked && !isReading, ::convert) {
            NameInput(name, !isLocked, if (isVcd) t("The BIN file gets the same name.") else t("POPS on the PSX and on a PS2 hard disk needs the name IMAGE0.VCD. POPStarter takes any name."))
            if (!isVcd) Chip(PSX_NAME, name.text == PSX_NAME, !isLocked) { name.set(if (name.text == PSX_NAME) PopsJobs.vcdName(source.file?.name ?: PSX_NAME) else PSX_NAME) }
        }
    }

    private val summary: String
        get() = Texts.listOf(listOf(Texts.titled(t("Start of the tracks"), gap.label), if (patchesVideo) "vmode" else null, if (enablesCheats) "trainer" else null))

    @Composable
    private fun Options() = ExpandCard(t("Options"), summary = summary) {
        ChoiceInput(gap, PopsGap.entries, { gap = it }, t("Start of the tracks"), help = gap.help, enabled = !isLocked, detail = { it.help }) { it.label }
        SwitchRow(
            patchesVideo, { patchesVideo = it }, t("Change the video mode to NTSC and move the picture (vmode)"),
            help = t("For PAL games that show a shifted or black picture. Not every game can be changed. The log shows what was done."), enabled = !isLocked,
        )
        SwitchRow(enablesCheats, { enablesCheats = it }, t("Enable cheats (trainer)"), help = t("Opens a hidden test menu for saving. Only for SCES-00344, SCUS-94900 and SCPS-10031."), enabled = !isLocked)
    }

    private companion object {
        const val PSX_NAME = "IMAGE0.VCD"
    }
}
