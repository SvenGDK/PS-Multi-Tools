package com.psmultitools.app.tools.drives

import android.hardware.usb.UsbDevice
import android.provider.DocumentsContract
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.JobKind
import com.psmultitools.app.jobs.ResultLine
import com.psmultitools.app.jobs.ResultState
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.shell.DialogChoice
import com.psmultitools.app.storage.Documents
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.EmptyState
import com.psmultitools.app.ui.ErrorText
import com.psmultitools.app.ui.FileInput
import com.psmultitools.app.ui.FileState
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.LinkButton
import com.psmultitools.app.ui.Notice
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.Section
import com.psmultitools.app.ui.Text
import com.psmultitools.app.ui.ToolPage
import com.psmultitools.app.ui.flush
import com.psmultitools.app.ui.onlyFiles
import com.psmultitools.app.usb.UsbDrives
import com.psmultitools.app.usb.UsbPort
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.describe
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import com.psmultitools.core.usb.DriveWriter
import com.psmultitools.core.usb.UsbDrive
import com.psmultitools.core.usb.UsbStorage
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.util.concurrent.CancellationException

/** Writes a disk image to a USB drive at the port of this device and compares the drive with the image afterwards. */
internal class DriveWriterTool(info: ToolInfo) : Tool(info) {
    /** A connected device. What the tool has learned about it counts as long as it stays connected. */
    private class Slot(val device: UsbDevice) {
        private val name = UsbDrives.nameOf(device)

        /** Known after the first look into the device. A card reader can have several. */
        var drives by mutableStateOf(emptyList<UsbDrive>())

        val title: String get() = name.ifEmpty { drives.singleOrNull()?.name ?: t("USB drive") }
        val sizes: String get() = Texts.listOf(drives.filter { it.isRemovable }.map { ByteSize.format(it.size) })
    }

    private val image = FileState()
    private var slots by mutableStateOf(emptyList<Slot>())
    private var choice by mutableStateOf<Slot?>(null)
    private var driveError by mutableStateOf<String?>(null)

    /** A single drive needs no choice. The question before erasing comes in every case. */
    private val chosen: Slot? get() = choice ?: slots.singleOrNull()

    init {
        UsbPort.watch(::update)
    }

    private fun update(devices: List<UsbDevice>) {
        slots = devices.filter(UsbDrives::isDrive).map { device -> slots.find { it.device.deviceName == device.deviceName } ?: Slot(device) }
        if (choice !in slots) choice = null
        if (chosen != null) driveError = null
    }

    override fun open(files: List<StorageEntry>) {
        if (isFree()) files.onlyFiles().firstOrNull()?.let(::use)
    }

    private fun use(file: StorageFile) {
        // The last result belongs to another image.
        result = null
        image.set(file)
        image.error = problemOf(file)
    }

    /** The system picker offers every file, so users easily choose an archive with the image inside. */
    private fun problemOf(file: StorageFile): String? =
        if (FileNames.extension(file.name) in ARCHIVES) t("{0} is an archive. Extract it first, then choose the image from it.", file.name) else null

    private fun start() {
        result = null
        val file = image.require()
        if (file != null) image.error = problemOf(file)
        val slot = chosen
        driveError = if (slot == null) t("Choose a USB drive.") else null
        if (file != null && image.error == null && slot != null) launch { write(file, slot) }
    }

    private suspend fun write(file: StorageFile, slot: Slot) {
        val drive = look(slot)?.let { choose(it) }
        val volume = volumeOf(file)
        if (drive == null || !mayErase(file, drive, volume)) {
            // Nothing happens to the drive, so other apps can go on with it.
            withContext(Dispatchers.IO) { UsbDrives.giveBack(slot.device) }
            return
        }
        work(t("Writing to the drive"), JobKind.Device, slot) { storage, operation ->
            DriveWriter.write(file, drive, storage, operation, volume)
            ToolResult(
                t("{0} was written to {1} and checked.", file.name, drive.name),
                lines = listOf(ResultLine(ResultState.Warning, t("Unplug the drive now. Do not connect it to this device again before you use it, because Android could change its content."))),
            )
        }
    }

    /** Asks the device for its drives. Null when that did not work. Then the page shows the reason. */
    private suspend fun look(slot: Slot): List<UsbDrive>? {
        if (!UsbPort.allow(slot.device)) {
            if (UsbPort.isConnected(slot.device)) result = ToolResult(t("Android has to allow the app to use the drive. Try again and confirm the request."), ResultState.Bad)
            return null
        }
        var found: List<UsbDrive>? = null
        work(t("Checking the drive"), JobKind.Short, slot) { storage, operation ->
            operation.begin(t("Checking the drive"))
            found = storage.drives()
            null
        }
        slot.drives = found.orEmpty()
        return found
    }

    /** Runs a job with the drive. The text after a cancel is about the drive and not about files. */
    private suspend fun work(title: String, kind: JobKind, slot: Slot, action: (UsbStorage, Operation) -> ToolResult?): ToolResult? = perform(title, kind) { operation ->
        try {
            if (!UsbPort.isConnected(slot.device)) throw UserException(t("The chosen drive is not connected anymore. Nothing was written."))
            UsbDrives.open(slot.device, operation).use { action(it, operation) }
        } catch (error: Exception) {
            if (!operation.isCancelled) throw error
            val isUnchanged = error is CancellationException
            if (isUnchanged) UsbDrives.giveBack(slot.device)
            ToolResult(if (isUnchanged) t("Canceled. The drive was not changed.") else describe(error), ResultState.Warning)
        }
    }

    private suspend fun choose(drives: List<UsbDrive>): UsbDrive? =
        drives.singleOrNull() ?: AppHost.dialogs.choose(t("Choose a USB drive."), drives.map { DialogChoice(it, it.name, ByteSize.format(it.size), { AppIcons.MemoryStick }) })

    /** Checks the drive, and lets the user decide. */
    private suspend fun mayErase(file: StorageFile, drive: UsbDrive, volume: String?): Boolean {
        val problem = withContext(Dispatchers.IO) { DriveWriter.findProblem(file, drive, volume) }
        if (problem != null) {
            result = ToolResult(problem, ResultState.Bad)
            return false
        }
        return AppHost.dialogs.confirm(
            t("Erase the drive and write the image"),
            Texts.sentences(t("Everything on {0} will be erased and replaced by {1} ({2}).", drive.description, file.name, ByteSize.format(file.size)), t("This cannot be undone.")),
            t("Erase and write"),
            isDangerous = true,
        )
    }

    /** The file system with the image, as its address names it. Null when the image comes from another app. */
    private fun volumeOf(file: StorageFile): String? {
        val address = Documents.addressOf(file)?.takeIf { it.authority == Documents.SYSTEM } ?: return null
        return DocumentsContract.getDocumentId(address).substringBefore(':')
    }

    @Composable
    override fun Page() = ToolPage(this) {
        if (!UsbPort.isSupported) {
            AppCard {
                EmptyState(AppIcons.Unplug, t("This device cannot use USB drives"), t("Its USB port only works with a computer or a charger. Use PS Multi Tools for Windows, macOS or Linux to write the image."))
            }
            return@ToolPage
        }
        AppCard { FileInput(image, t("Image file"), Texts.titled(t("Disk images"), Texts.inOrder(".img, .iso")), !isBusy) { if (it != null) use(it) } }
        Section(t("USB drive"), help = t("USB sticks and memory cards. The app refuses hard disks and SSDs, so you cannot erase one by mistake.")) { Drives() }
        if (isBusy && job?.kind == JobKind.Device) {
            Notice(t("Do not unplug the drive. If writing stops too early, the drive has no usable content."), AppIcons.TriangleExclamationPoint, palette.warn, palette.warnSoft)
        } else {
            PrimaryButton(t("Erase and write"), AppIcons.HardDriveDownload, Modifier.fillMaxWidth(), !isBusy, ::start)
        }
    }

    @Composable
    private fun Drives() {
        val hasChoice = slots.size > 1
        Column(if (hasChoice) Modifier.selectableGroup() else Modifier, Arrangement.spacedBy(8.dp)) {
            if (slots.isEmpty()) DriveRow(t("No USB drive connected"), t("Connect a USB drive to this device, with an adapter if the plug does not fit. It appears here at once."), isKnown = false)
            slots.forEach { slot ->
                val isChosen = slot == chosen
                val modifier = if (hasChoice) Modifier.selectable(isChosen, !isBusy, Role.RadioButton) { choice = slot; driveError = null } else Modifier
                DriveRow(slot.title, slot.sizes, isKnown = true, modifier, if (hasChoice) isChosen else null)
            }
        }
        ErrorText(driveError)
        val slot = chosen
        if (slot != null && slot.drives.isEmpty() && !isBusy) LinkButton(t("Show the size"), AppIcons.Info, Modifier.flush()) { launch { showSize(slot) } }
    }

    private suspend fun showSize(slot: Slot) {
        result = null
        look(slot)?.singleOrNull()?.let(DriveWriter::findProblem)?.let { result = ToolResult(it, ResultState.Bad) }
        withContext(Dispatchers.IO) { UsbDrives.giveBack(slot.device) }
    }

    /** @param isChosen Null when there is nothing to choose. */
    @Composable
    private fun DriveRow(title: String, text: String, isKnown: Boolean, modifier: Modifier = Modifier, isChosen: Boolean? = null) {
        Surface(shape = MaterialTheme.shapes.medium, color = palette.bgSunken, border = BorderStroke(1.dp, if (isChosen == true) palette.accent else palette.lineStrong)) {
            Row(modifier.fillMaxWidth().heightIn(min = 60.dp).padding(horizontal = 14.dp, vertical = 8.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                Icon(AppIcons.Usb, null, Modifier.size(22.dp), if (isKnown) palette.accentText else palette.fgMuted)
                Column(Modifier.weight(1f), Arrangement.spacedBy(1.dp)) {
                    Text(title, style = MaterialTheme.typography.bodyLarge, color = if (isKnown) palette.fg else palette.fgMuted, maxLines = 2, overflow = TextOverflow.Ellipsis)
                    if (text.isNotEmpty()) Hint(text)
                }
                if (isChosen != null) Icon(if (isChosen) AppIcons.CircleDot else AppIcons.Circle, null, Modifier.size(22.dp), if (isChosen) palette.accentText else palette.fgMuted)
            }
        }
    }

    private companion object {
        val ARCHIVES = setOf(".zip", ".7z", ".rar", ".gz", ".xz", ".bz2", ".zst", ".tar")
    }
}
