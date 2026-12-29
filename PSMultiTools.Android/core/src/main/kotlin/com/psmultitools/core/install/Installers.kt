package com.psmultitools.core.install

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import java.io.Closeable

/** The services on consoles that install a package from an address. */
enum class InstallerKind(val console: ConsoleId, private val text: String, val port: Int) {
    /** App of the PS4 with a web service. */
    RemoteInstaller(ConsoleId.PS4, mark("Remote Package Installer"), 12800),

    /** GoldHEN runs a small program that this app sends. */
    GoldHen(ConsoleId.PS4, mark("GoldHEN (BinLoader Server)"), 9090),

    /** Web form of etaHEN. */
    EtaHen2(ConsoleId.PS5, mark("etaHEN (Direct Package Installer V2)"), 12800),

    /** JSON message to etaHEN. */
    EtaHen1(ConsoleId.PS5, mark("etaHEN (Direct Package Installer V1)"), 9090),

    /** Payload of the project pkg-sender. */
    Receiver(ConsoleId.PS5, mark("pkg-sender receiver"), 12800),

    /** Service of the ezRemote client. */
    EzRemote(ConsoleId.PS5, mark("ezRemote"), 9040),
    ;

    val label: String get() = t(text)

    /** What the user has to do on the console before it works. */
    val help: String
        get() = when (this) {
            RemoteInstaller -> t("Open the app Remote Package Installer on the PS4 and keep it open.")
            GoldHen -> t("Turn on \"BinLoader Server\" in the settings of GoldHEN.")
            EtaHen2 -> t("Turn on the Direct Package Installer V2 in the etaHEN toolbox under Services.")
            EtaHen1 -> t("Turn on the Direct Package Installer in the etaHEN toolbox under Services.")
            Receiver -> t("Start pkg-receiver.elf on the PS5.")
            EzRemote -> t("Start the package installer of ezRemote on the PS5.")
        }

    companion object {
        /** The installers of a console, the most convenient one first. */
        fun of(console: ConsoleId): List<InstallerKind> = entries.filter { it.console == console }
    }
}

/** An installer that answers on a console. */
data class FoundInstaller(val kind: InstallerKind, val port: Int = kind.port)

/**
 * What an installer needs to know about a package.
 * @property contentType GD, AC, AL or DP, as the header of the package says.
 * @property digest Checksum in the header of PS4 packages as hex text.
 * @property manifestUrl Address of the description of a package on the own web server. Only the way through GoldHEN needs it.
 * @property hasStarted Tells whether the console has loaded something from the own web server.
 */
class InstallRequest(
    val url: String,
    val name: String,
    val contentId: String = "",
    val contentType: String = "GD",
    val size: Long = 0,
    val digest: String = "",
    val icon: ByteArray? = null,
    val iconUrl: String? = null,
    val manifestUrl: String? = null,
    val hasStarted: () -> Boolean = { false },
)

/** Progress that the console itself reports. */
data class TaskState(val done: Long, val total: Long, val secondsLeft: Long, val isFinished: Boolean, val error: Int)

/** An installation that the console reports about. */
interface InstallTask {
    fun read(operation: Operation): TaskState

    fun pause(operation: Operation)

    fun resume(operation: Operation)

    /** Removes the download from the list of the console. */
    fun remove(operation: Operation)
}

/** A connection to an installer. It is used for one package after the other. */
interface PackageInstaller : Closeable {
    /** Asks the console to load and install a package. Fails with the reason of the console. Returns null when the console gives no progress. */
    fun install(request: InstallRequest, operation: Operation): InstallTask?

    override fun close() {}

    companion object {
        /** @param ownAddress Address of this device in the network of the console. */
        fun create(host: String, installer: FoundInstaller, ownAddress: String): PackageInstaller = when (installer.kind) {
            InstallerKind.RemoteInstaller -> RemoteInstaller(host, installer.port)
            InstallerKind.GoldHen -> GoldHenInstaller(host, ownAddress)
            InstallerKind.EtaHen2 -> EtaHenInstaller(host, installer.port)
            InstallerKind.EtaHen1 -> EtaHenMessageInstaller(host, installer.port)
            InstallerKind.Receiver -> ReceiverInstaller(host, installer.port)
            InstallerKind.EzRemote -> EzRemoteInstaller(host, installer.port)
        }
    }
}

/** Texts for the error codes of the install services. */
object InstallErrors {
    /** The console has no more information than the code, so the text names the usual reason, if there is one. */
    fun describe(code: Int): String = Texts.sentences(t("The console did not install the package, error {0} (0x{1}).", code, Integer.toHexString(code).uppercase().padStart(8, '0')), reasonOf(code))

    fun failure(code: Int): UserException = UserException(describe(code))

    fun reasonOf(code: Int): String? = when (code) {
        // Background downloads of the PS4.
        0x80990033.toInt() -> t("The console could not load the package. It has to be in the same network as this device.")
        0x80990015.toInt(), 0x80990086.toInt() -> t("An older download of this package is still in the list of the console. Delete it there first.")
        0x80990088.toInt() -> t("The console has this package already.")
        0x80990006.toInt() -> t("The installer on the console does not support this package.")
        0x80990039.toInt(), 0x80990085.toInt() -> t("The console does not have enough free space.")
        // Installer of the PS4 and PS5.
        0x80A30002.toInt(), 0x80A30010.toInt(), 0x80A30026.toInt(), 0x80A3002E.toInt(), 0x80A3002F.toInt() -> t("The console does not have enough free space.")
        0x80A30004.toInt(), 0x80A3000A.toInt() -> t("The main game is missing. Install it first.")
        0x80A30006.toInt(), 0x80A30009.toInt() -> t("The console does not accept this kind of package.")
        0x80A30008.toInt(), 0x80A3000B.toInt(), 0x80A30014.toInt() -> t("The package is damaged or incomplete.")
        0x80A3000C.toInt() -> t("The game is running. Close it on the console first.")
        0x80A3000D.toInt() -> t("The package needs a newer system version.")
        0x80A30015.toInt(), 0x80A30021.toInt() -> t("The console is installing something else. Wait until it finishes.")
        0x80A30016.toInt(), 0x80A30022.toInt() -> t("The console has this package already.")
        0x80A30019.toInt() -> t("The update does not fit the installed game.")
        else -> null
    }
}
