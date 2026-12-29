package com.psmultitools.app.tools.discs

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.ChipChoice
import com.psmultitools.app.ui.ChoiceInput
import com.psmultitools.app.ui.ExpandCard
import com.psmultitools.app.ui.FileInput
import com.psmultitools.app.ui.FileState
import com.psmultitools.app.ui.Section
import com.psmultitools.app.ui.ToolPage
import com.psmultitools.app.ui.onlyFiles
import com.psmultitools.core.discs.CompressedIsoFormat
import com.psmultitools.core.discs.CompressedIsoSource
import com.psmultitools.core.discs.CompressionJobs
import com.psmultitools.core.formats.FileInspector
import com.psmultitools.core.formats.FileKind
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.describe
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t

/** Compresses PSP disc images to CSO or ZSO and turns CSO, ZSO and DAX files back into ISO files. */
internal class CsoTool(info: ToolInfo) : DiscTool(info) {
    override val folderName = "Disc images"

    private val source = FileState()
    private var details by mutableStateOf<Details?>(null)

    /** Format of the new file, null for ISO. The content of the chosen file decides about it at first. */
    private var format by mutableStateOf<CompressedIsoFormat?>(CompressedIsoFormat.Cso)
    private var level by mutableIntStateOf(CompressionJobs.DEFAULT_LEVEL)
    private var blockSize by mutableIntStateOf(CompressionJobs.blockSizes[0])
    private var calls by mutableIntStateOf(0)

    /**
     * @property format Null for an image without compression.
     * @property size Size of the image without compression.
     */
    private class Details(val format: CompressedIsoFormat?, val size: Long, val kind: FileKind)

    override fun open(files: List<StorageEntry>) {
        if (!isFree()) return
        source.set(files.onlyFiles().firstOrNull() ?: return)
        readDetails()
    }

    private fun readDetails() {
        clearJob()
        details = null
        val file = source.file ?: return stopReading()
        aim(CompressionJobs.isCompressed(file.name))
        read({ detailsOf(file) }) { result ->
            result.onSuccess {
                details = it
                aim(it.format != null)
            }.onFailure { source.error = describe(it) }
        }
    }

    private fun aim(isCompressed: Boolean) {
        if (isCompressed) format = null else if (format == null) format = CompressedIsoFormat.Cso
    }

    private fun detailsOf(file: StorageFile): Details {
        val kind = FileInspector.identify(file)
        val isCompressed = file.open().use { CompressedIsoSource.isCompressed(it.readUpTo(0, 32)) }
        return if (isCompressed) CompressedIsoSource(file.open()).use { Details(it.format, it.size, kind) } else Details(null, file.size, kind)
    }

    private fun convert() = start {
        val file = source.require()
        if (file == null) {
            calls++
            return@start
        }
        val format = format
        val level = level
        val blockSize = blockSize
        val target = chooseName(CompressionJobs.outputName(file.name, format)) ?: return@start
        write(t("Creating {0}", target)) { operation, folder ->
            if (format == null) CompressionJobs.decompress(file, folder, target, operation) else CompressionJobs.compress(file, folder, target, format, level, blockSize, operation)
        }
    }

    private fun actionText(): String = if (format == null) t("Unpack") else if (details?.format == null) t("Compress") else t("Convert")

    @Composable
    override fun Page() = ToolPage(this) {
        AppCard {
            Called(calls, { calls = 0 }) {
                FileInput(source, t("Disc image"), enabled = !isLocked, canClear = true) { readDetails() }
            }
            details?.let { Facts(it) }
            if (isReading) ReadingRow(t("Reading the file"))
        }
        Section(t("Format")) {
            // An image without compression is an ISO file already.
            val choices = if (details?.format != null || format == null) listOf(null) + CompressionJobs.writableFormats else CompressionJobs.writableFormats
            ChipChoice(format, choices, { format = it; clearJob() }, enabled = !isLocked) { if (it == null) "ISO" else CompressionJobs.formatLabel(it) }
        }
        if (format != null) Options()
        SaveCard(actionText(), if (format == null) AppIcons.PackageOpen else AppIcons.Combine, !isLocked && !isReading, ::convert)
    }

    @Composable
    private fun Facts(details: Details) = when {
        details.format != null -> FactRow(AppIcons.CircleCheck, details.format.label, Texts.titled("ISO", ByteSize.format(details.size)), palette.ok)
        details.kind == FileKind.Unknown -> FactRow(AppIcons.TriangleExclamationPoint, details.kind.label, color = palette.warn)
        // The label of the field says that already.
        details.kind == FileKind.OtherIso -> Unit
        else -> FactRow(AppIcons.CircleCheck, details.kind.label, color = palette.ok)
    }

    private val summary: String
        get() = Texts.listOf(listOf(Texts.titled(t("Compression level"), CompressionJobs.levelLabel(level)), Texts.titled(t("Block size"), CompressionJobs.blockSizeLabel(blockSize))))

    @Composable
    private fun Options() = ExpandCard(t("Options"), summary = summary) {
        ChoiceInput(level, CompressionJobs.levels.toList(), { level = it }, t("Compression level"), enabled = !isLocked) { CompressionJobs.levelLabel(it) }
        ChoiceInput(
            blockSize, CompressionJobs.blockSizes, { blockSize = it }, t("Block size"),
            help = t("2 KB works with every emulator and the PSP. Larger blocks make the file smaller, but need a reader that supports them."), enabled = !isLocked,
        ) { CompressionJobs.blockSizeLabel(it) }
    }
}
