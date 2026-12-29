package com.psmultitools.core.ps5

import com.psmultitools.core.install.FoundInstaller
import com.psmultitools.core.install.InstallRequest
import com.psmultitools.core.install.InstallerKind
import com.psmultitools.core.install.PackageInstaller
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.net.ConsoleFtp
import com.psmultitools.core.net.FtpAddress
import com.psmultitools.core.net.WebAddress
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import java.util.Locale

/** The jobs around the YouTube app with Y2JB. */
enum class YouTubeTask(private val labelText: String, private val helpText: String, private val buttonText: String, private val jobText: String) {
    ReplaceData(
        mark("Replace download0.dat"), mark("Copies the data file with Y2JB into the YouTube app. Close YouTube on the PS5 first."),
        mark("Replace"), mark("name of a running job", "Replace download0.dat"),
    ),
    SaveUpdate(
        mark("Save y2jb_update.zip to a USB drive"), mark("Downloads the newest update of the Y2JB autoloader. Put the drive into the PS5 and start YouTube, which installs it."),
        mark("Save"), mark("name of a running job", "Save y2jb_update.zip to a USB drive"),
    ),
    Reinstall(
        mark("Install YouTube again"), mark("Needs etaHEN with the Direct Package Installer V2 (toolbox, Services)."),
        mark("Install"), mark("name of a running job", "Install YouTube again"),
    ),
    SendLapse(
        mark("Send Lapse"), mark("Start YouTube with Y2JB on the PS5 first and wait until it shows that it is waiting for a payload, and on which port."),
        mark("Send"), mark("name of a running job", "Send Lapse"),
    ),
    SendEtaHen(
        mark("Send etaHEN"), mark("Downloads the newest version from GitHub and sends it to the ELF loader. It is kept for the next time."),
        mark("Send"), mark("name of a running job", "Send etaHEN"),
    ),
    SendOwn(
        mark("Send your own payload"), mark("Sends a file to the ELF loader."),
        mark("Send"), mark("name of a running job", "Send your own payload"),
    );

    val label: String get() = t(labelText)
    val help: String get() = t(helpText)

    /** Text of the button that starts the job. */
    val button: String get() = t(buttonText)

    /** Name of the running job. */
    val jobName: String get() = t(jobText)
}

/** Where the data file for the YouTube app comes from. */
enum class YouTubeData(private val labelText: String, private val helpText: String, internal val repo: String = "", internal val asset: String = "") {
    Autoloader(mark("Newest Y2JB autoloader (itsPLK)"), mark("About 320 MB. It is downloaded once and kept."), "itsPLK/ps5-y2jb-autoloader", "download0.dat"),
    Y2jb(mark("Newest Y2JB (Gezine)"), mark("About 300 MB. It is downloaded once and kept. This version does not block YouTube updates."), "Gezine/Y2JB", "Y2JB_download0_*.zip"),
    OwnFile(mark("Your own file"), "");

    val label: String get() = t(labelText)

    /** Explanation, "" when none is needed. */
    val help: String get() = t(helpText)
}

/** Everything around the YouTube app with Y2JB: its data file, the update for USB, installing the app again and sending payloads. */
class YouTubeToolbox(private val store: PayloadStore, private val releases: ReleaseSource) {
    /** Question before [replaceData]. */
    fun replaceQuestion(titleId: String, host: String): String = t("The data file of {0} on the PS5 at {1} will be replaced. YouTube must be closed.", titleId, host)

    /**
     * Copies a data file into the app on the console and returns a message for the user.
     * @param ownFile Only needed for [YouTubeData.OwnFile].
     */
    fun replaceData(source: YouTubeData, ownFile: StorageFile?, titleId: String, address: FtpAddress, operation: Operation): String {
        UpdateBlocker.checkTitleId(titleId)?.let { throw UserException(it) }
        val id = titleId.trim().uppercase(Locale.ROOT)
        val isOwn = source == YouTubeData.OwnFile
        val file = (if (isOwn) ownFile else store.get(source.repo, source.asset, operation.part(0.0, 0.5))) ?: throw UserException(t("Choose a file."))
        ConsoleFtp.connect(address, operation).use { ftp ->
            if (!ftp.exists("/user/appmeta/$id", operation)) throw UserException(t("The app {0} is not installed on the PS5. Check the title ID, or install YouTube first.", id))
            val remote = "/user/download/$id/$DATA_NAME"
            file.open().use { ftp.uploadFile(it, remote, if (isOwn) operation else operation.part(0.5, 1.0)) }
            operation.log(t("{0} was replaced.", remote))
        }
        return t("download0.dat was replaced. Start YouTube on the PS5.")
    }

    /** Question before [saveUpdate], null when the drive has no update yet. */
    fun saveQuestion(drive: StorageFolder): String? = drive.find(UPDATE_NAME)?.let { t("{0} already exists.", it.location) }

    /** Loads the newest update to a USB drive. Returns a message for the user and the file. */
    fun saveUpdate(drive: StorageFolder, operation: Operation): Pair<String, StorageFile> {
        val release = releases.find(YouTubeData.Autoloader.repo, UPDATE_NAME, operation) ?: throw UserException(t("The project has no y2jb_update.zip at the moment."))
        val file = releases.load(release, drive, UPDATE_NAME, operation)
        return t("y2jb_update.zip {0} was saved.", release.version) to file
    }

    /** Question before [reinstall]. */
    fun reinstallQuestion(host: String): String = t("The PS5 at {0} will download and install the YouTube package.", host)

    /**
     * Lets etaHEN install the package of the app and returns a message for the user.
     * @param address Result of [packageAddress].
     */
    fun reinstall(address: String, host: String, operation: Operation, port: Int = InstallerKind.EtaHen2.port): String {
        PackageInstaller.create(host.trim(), FoundInstaller(InstallerKind.EtaHen2, port), "").use { it.install(InstallRequest(address, "YouTube"), operation) }
        return t("The PS5 is installing YouTube. The download list of the console shows the progress.")
    }

    /** Sends the newest etaHEN to the ELF loader and returns a message for the user. */
    fun sendEtaHen(host: String, port: Int, operation: Operation): String = send(store.get("etaHEN/etaHEN", "etaHEN-*.bin", operation), host, port, operation)

    /** Sends a payload and returns a message for the user. Lapse needs the port that YouTube shows, usually [PayloadFiles.Y2JB_PORT]. */
    fun send(file: StorageFile, host: String, port: Int, operation: Operation): String {
        PayloadFiles.send(file, host, port, operation)
        return t("{0} was sent to port {1}.", file.name, port)
    }

    companion object {
        /** The package on the download server of the project. The address of the server is not part of the source code. */
        private const val PACKAGE_PATH = "/ps5/hb/UP4381-PPSA01650_00-YOUTUBESIEA00000.pkg"
        private const val DATA_NAME = "download0.dat"
        private const val UPDATE_NAME = "y2jb_update.zip"

        /**
         * Address of the YouTube package. Fails with a message for the user when there is none.
         * @param typed What the user has entered, "" for the package on the own download server.
         * @param server Address of the own download server, null or "" when this build has none.
         */
        fun packageAddress(typed: String, server: String?): String {
            val address = typed.trim()
            if (address.isEmpty()) return if (server.isNullOrEmpty()) throw UserException(t("Enter the address of the YouTube package.")) else server.trimEnd('/') + PACKAGE_PATH
            // The console loads the package itself, so the address has to be ready for a request.
            return WebAddress.clean(address) ?: throw UserException(t("Enter an address that starts with http:// or https://."))
        }

        /** Explanation below the field with the address of the package. */
        fun packageHelp(server: String?): String = if (server.isNullOrEmpty()) t("This build has no address for the download server. Enter the address of the package.")
        else t("Empty: the package on the download server of PS Multi Tools (US version PPSA01650).")

        /** Note for [YouTubeTask.SendEtaHen] and [YouTubeTask.SendOwn]. */
        val loaderNote: String get() = t("The ELF loader that the Y2JB autoloader starts only takes payloads from the PS5 itself. To send from this device, add your own elfldr.elf to its autoload.txt.")

        /** Why the updates of the app should be blocked with [UpdateBlocker]. */
        val updateNote: String get() = t("YouTube must not update itself. Otherwise Y2JB is lost.")
    }
}
