package com.psmultitools.core.ps5

import com.psmultitools.core.DetailRow
import com.psmultitools.core.Details
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.net.ConsoleFtp
import com.psmultitools.core.net.FtpAddress
import com.psmultitools.core.net.FtpEntry
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t

/**
 * A payload that a button of the app sends. The user chooses its file once, or the app loads it from the release page of the project.
 * @property repo The project on GitHub, null when it has no release page.
 */
enum class BundledPayload(val fileName: String, val repo: String? = null, internal val asset: String = "") {
    KstuffToggle("kstuff-toggle.elf", "EchoStretch/kstuff-toggle", "kstuff-toggle.zip"),
    Spoofer("spoof.elf"),
    Lapse("lapse.js");

    /** Where the app remembers the file that the user has chosen. */
    val settingsKey: String get() = "payload.file.$fileName"

    /** Title of the question where to get the file. */
    val missingTitle: String get() = t("{0} is missing", fileName)

    /** What the user can do when no file was chosen yet. Without a release page there is only one way. */
    val missingText: String get() = if (repo == null) t("The file {0} does not exist. It was part of PS Multi Tools 16.", fileName) else t("Download the newest version from github.com/{0} or choose the file.", repo)

    /** Sends the payload. Without a file of the user the newest version is loaded, which needs a release page. */
    internal fun send(own: StorageFile?, host: String, port: Int, store: PayloadStore, operation: Operation) {
        val file = own ?: store.get(requireNotNull(repo) { "$fileName has no release page." }, asset, operation)
        PayloadFiles.send(file, host, port, operation)
    }
}

/** The buttons of the page with the console data. */
enum class QuickAction(
    private val titleText: String,
    private val helpText: String,
    private val buttonText: String,
    /** The payload that the button sends. */
    val payload: BundledPayload? = null,
    /** The page of websrv that the button opens, see [WebSrv.pageAddress]. */
    val page: String? = null,
) {
    ToggleKstuff(mark("Turn kstuff off or on"), mark("Sends kstuff-toggle.elf to the ELF loader. Send it again to change back."), mark("Send"), BundledPayload.KstuffToggle),
    SpoofFirmware(
        mark("Show the highest firmware version"),
        mark("Sends spoof.elf to the ELF loader, so discs that ask for newer firmware can be installed. Then eject the disc and insert it again. Send spoof.elf again to change back."),
        mark("Send"), BundledPayload.Spoofer,
    ),
    ClearErrors(mark("Clear the error history"), mark("Deletes the list in Settings, System, System Software, Error History over FTP."), mark("Clear")),
    OpenStartPage(mark("websrv start page"), mark("Opens the page of the websrv payload that starts homebrew and games."), mark("Open"), page = WebSrv.START_PAGE),
    OpenFileBrowser(mark("websrv file browser"), mark("Shows the files of the PS5 in your browser, read-only."), mark("Open"), page = WebSrv.FILE_BROWSER);

    val title: String get() = t(titleText)
    val help: String get() = t(helpText)
    val button: String get() = t(buttonText)

    /**
     * Sends the payload of this action to the ELF loader and returns a message for the user.
     * @param file The file that the user has chosen, null to load it from the release page.
     */
    fun send(file: StorageFile?, host: String, port: Int, store: PayloadStore, operation: Operation): String {
        requireNotNull(payload) { "$name sends nothing." }.send(file, host, port, store, operation)
        return if (this == ToggleKstuff) t("kstuff was turned off or on. Send the payload again to change back.")
        else t("The PS5 shows the highest firmware version now. Eject the disc and insert it again to install it. Send the payload again to change back.")
    }
}

/** Reads the data of a PS5 and its disc. */
object StatusReader {
    /** Model, serial number, versions and temperatures. Needs the payload shsrv. */
    fun readConsole(host: String, operation: Operation, port: Int = ShellClient.PORT): List<DetailRow> {
        operation.begin(t("Connecting to the shell server"))
        return ShellClient.connect(host, operation, port).use { shell ->
            val status = ShellClient.parseStatus(shell.greeting)
            operation.begin(t("Reading the AuthID"))
            val authId = shell.run("authid", operation)
            Details().apply {
                add(t("Model"), status.model)
                add(t("Serial number"), status.serial)
                add(t("System software"), status.software)
                add(t("Temperature of the chip"), status.socTemperature)
                add(t("Temperature of the processor"), status.cpuTemperature)
                add(t("Processor clock"), status.cpuFrequency)
                add(t("AuthID of the shell"), authId)
            }.rows
        }
    }

    /** What the disc in the drive tells about itself. */
    fun readDisc(address: FtpAddress, operation: Operation): List<DetailRow> = ConsoleFtp.connectToAny(address, operation).use { ftp ->
        operation.begin(t("Reading the disc information"))
        DiscInfo.read(ftp, operation).toRows()
    }
}

/** The list of errors that the PS5 shows in its settings. */
object ErrorHistory {
    const val REMOTE_FOLDER = "/system_data/priv/error/history"

    /** Counts the entries. */
    fun count(address: FtpAddress, operation: Operation): Int = ConsoleFtp.connectToAny(address, operation).use { list(it, operation).size }

    /** Question before [clear], null when the list is empty. */
    fun question(count: Int, host: String): String? = if (count == 0) null else t(
        count, "{0} file in {1} on the PS5 at {2} will be deleted.", "{0} files in {1} on the PS5 at {2} will be deleted.", count, REMOTE_FOLDER, host,
    )

    val emptyText: String get() = t("The error history is already empty.")

    /** Deletes all entries and returns a message for the user. */
    fun clear(address: FtpAddress, operation: Operation): String = ConsoleFtp.connectToAny(address, operation).use { ftp ->
        val files = list(ftp, operation)
        files.forEach { ftp.deleteFile(it.path, operation) }
        t(files.size, "The error history was cleared. {0} entry was deleted.", "The error history was cleared. {0} entries were deleted.", files.size)
    }

    /** The files of the list. Folders are left alone. */
    private fun list(ftp: ConsoleFtp, operation: Operation): List<FtpEntry> = ftp.list(REMOTE_FOLDER, operation).filter { !it.isFolder }
}
