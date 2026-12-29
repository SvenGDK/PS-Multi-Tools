package com.psmultitools.app.tools.ps3

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.DetailList
import com.psmultitools.app.ui.FileInput
import com.psmultitools.app.ui.FileState
import com.psmultitools.app.ui.OutputRow
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.SwitchRow
import com.psmultitools.app.ui.ToolPage
import com.psmultitools.app.ui.onlyFiles
import com.psmultitools.app.ui.scrolledTo
import com.psmultitools.core.DetailRow
import com.psmultitools.core.Outcome
import com.psmultitools.core.formats.PupExtractor
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.describe
import com.psmultitools.core.ps3.Ps3PupExtractor
import com.psmultitools.core.text.t
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** The kinds of firmware files, each with its reader and its one option. */
internal enum class Firmware(val isOptionOn: Boolean) {
    Ps3(isOptionOn = true) {
        override val label get() = t("Firmware file")
        override val option get() = t("Unpack the TAR archives inside too")
        override val optionHelp get() = t("The packages of the firmware, such as CORE_OS_PACKAGE.pkg, are in update_files.tar.")
        override fun describe(file: StorageFile) = Ps3PupExtractor.describe(file)
        override fun folderName(file: String) = FileNames.stem(file)
        override fun extract(file: StorageFile, folder: StorageFolder, withOption: Boolean, operation: Operation) = Ps3PupExtractor.extract(file, folder, withOption, operation)
    },

    /** A decrypted update, or a downloaded one with its two encrypted files. */
    Ps4AndPs5(isOptionOn = false) {
        override val label get() = t("PUP update file")
        override val option get() = t("Also write the block tables")
        override val optionHelp get() = t("The tables contain the checksums of the blocks. Only needed to study firmware.")
        override fun describe(file: StorageFile) = PupExtractor.describe(file)
        override fun folderName(file: String) = PupExtractor.folderName(file)
        override fun extract(file: StorageFile, folder: StorageFolder, withOption: Boolean, operation: Operation) = PupExtractor.extract(file, folder, withOption, operation)
    }, ;

    abstract val label: String
    abstract val option: String
    abstract val optionHelp: String

    /** What the file is and how much it contains. Fails for other files. */
    abstract fun describe(file: StorageFile): String

    abstract fun folderName(file: String): String

    abstract fun extract(file: StorageFile, folder: StorageFolder, withOption: Boolean, operation: Operation): Outcome
}

/** Writes the parts of a firmware file into a new folder. */
internal class FirmwareTool(info: ToolInfo, private val firmware: Firmware) : Tool(info) {
    private val input = FileState()
    private var details by mutableStateOf("")
    private var isOptionOn by mutableStateOf(firmware.isOptionOn)

    override fun open(files: List<StorageEntry>) {
        if (!isFree()) return
        val file = files.onlyFiles().firstOrNull() ?: return
        input.set(file)
        read(file)
    }

    private fun read(file: StorageFile) = launch {
        details = ""
        clearResult()
        val text = try {
            withContext(Dispatchers.IO) { firmware.describe(file) }
        } catch (error: CancellationException) {
            throw error
        } catch (error: Exception) {
            if (input.file === file) input.error = describe(error)
            return@launch
        }
        if (input.file === file) details = text
    }

    private fun extract() = launch {
        val file = input.require() ?: return@launch
        val withOption = isOptionOn
        // The result shows the same reason below the button.
        input.error = null
        perform(t("Unpacking {0}", file.name)) { operation -> inNewFolder(firmware.folderName(file.name)) { firmware.extract(file, it, withOption, operation) }.toResult() }
    }

    @Composable
    override fun Page() = ToolPage(this) {
        AppCard(Modifier.scrolledTo(input.error != null)) {
            FileInput(input, firmware.label, enabled = !isBusy) { if (it != null) read(it) }
            if (details.isNotEmpty()) DetailList(listOf(DetailRow(t("Content"), details)))
        }
        AppCard {
            SwitchRow(isOptionOn, { isOptionOn = it }, firmware.option, help = firmware.optionHelp, enabled = !isBusy)
            OutputRow(!isBusy)
        }
        PrimaryButton(t("Unpack"), AppIcons.ArchiveArrowDown, Modifier.fillMaxWidth(), !isBusy, ::extract)
    }
}
