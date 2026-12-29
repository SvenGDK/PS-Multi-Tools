package com.psmultitools.core.ps3

import com.psmultitools.core.net.Web
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t

/** What a command is about. The order is the order on the page. */
enum class WebManTopic(private val text: String) {
    Game(mark("Game and disc")),
    Console(mark("Console")),
    Install(mark("Downloads and installation")),
    Power(mark("Power")),
    ;

    val title: String get() = t(text)
}

enum class WebManInputKind {
    /** An address that starts with http:// or https://. */
    WebAddress,

    /** Like [WebAddress], for downloads by webMAN MOD, which cuts addresses at "&". */
    DownloadAddress,

    /** A path on the console that starts with "/". */
    ConsolePath,
}

/** A value the user types for a command. [preset] is the text the field starts with. */
class WebManInput(private val text: String, val preset: String, val kind: WebManInputKind) {
    /** Name of the field. */
    val label: String get() = t(text)

    /** What an empty field shows. */
    val placeholder: String get() = if (kind == WebManInputKind.ConsolePath) "/dev_hdd0/" else "http://"

    /** Returns an error text for a value that cannot be sent, or null. */
    fun check(value: String): String? {
        val text = value.trim()
        if (kind == WebManInputKind.ConsolePath) {
            return if (text.length > 1 && text[0] == '/' && !text.endsWith('/')) null else t("Enter a path on the PS3 such as /dev_hdd0/packages.")
        }
        if (!Web.isAddress(text)) return t("Enter an address that starts with http:// or https://.")
        return if (kind == WebManInputKind.DownloadAddress && '&' in text) t("webMAN MOD cuts off addresses at the character &. Use an address without it.") else null
    }
}

/**
 * A command of webMAN MOD that is started with a web request.
 * @property inputs Values the user has to enter. Without them the command is a simple button.
 * @property endsConnection The console switches off or restarts, so it may not answer any more.
 * @property takesLong The console answers only when the work is done.
 */
class WebManCommand internal constructor(
    val id: String,
    val topic: WebManTopic,
    private val labelText: String,
    private val descriptionText: String,
    val inputs: List<WebManInput> = emptyList(),
    private val sendText: String = mark("Send"),
    private val questionText: String? = null,
    private val jobText: String? = null,
    val endsConnection: Boolean = false,
    val takesLong: Boolean = false,
    private val path: (List<String>) -> String,
) {
    /** Text of the button. */
    val label: String get() = t(labelText)

    val description: String get() = t(descriptionText)

    /** Text of the button that sends the values. */
    val sendLabel: String get() = t(sendText)

    /** What the user has to know before the command is sent, because the running game ends. Null when nothing is lost. */
    val question: String? get() = questionText?.let { t(it) }

    /** Text of the question whether to send the command. Null when no question is needed. */
    val confirmation: String? get() = question?.let { Texts.sentences(description, it) }

    /** Name in the list of running and finished jobs, where it must not read like an order. */
    val jobName: String get() = t(jobText ?: labelText)

    /** The address behind the host name. The values have to be checked with [WebManInput.check] before. */
    fun pathFor(values: List<String> = emptyList()): String = path(values.map { it.trim() })

    /** Text for the user when the answer is there: "Scan for games: 12 games found". */
    fun resultOf(reply: WebManReply): String = WebManCommands.resultText(label, reply)
}

/** All commands of webMAN MOD that PS Multi Tools offers. */
object WebManCommands {
    private val endsGame = mark("A running game ends without saving.")

    val all: List<WebManCommand> = listOf(
        WebManCommand("play", WebManTopic.Game, mark("Start the disc"), mark("Starts the inserted disc or the mounted backup.")) { "/play.ps3" },
        WebManCommand("unmount", WebManTopic.Game, mark("Unmount the backup"), mark("Takes the mounted backup out of the console.")) { "/mount.ps3/unmount" },
        WebManCommand("eject", WebManTopic.Game, mark("Eject the disc"), mark("Ejects the disc from the drive.")) { "/eject.ps3" },
        WebManCommand("insert", WebManTopic.Game, mark("Insert the disc"), mark("Pulls in a disc that is in the slot.")) { "/insert.ps3" },
        WebManCommand("exit", WebManTopic.Game, mark("Exit to XMB"), mark("Ends the running game and shows the XMB."), questionText = endsGame) { "/xmb.ps3\$exit" },
        WebManCommand("reload", WebManTopic.Game, mark("Restart the game"), mark("Starts the running game again."), questionText = endsGame) { "/xmb.ps3\$reloadgame" },
        WebManCommand("record", WebManTopic.Game, mark("Record video"), mark("Starts or stops the recording of a running game.")) { "/videorec.ps3" },
        WebManCommand("music", WebManTopic.Game, mark("Background music"), mark("Turns music during games on or off.")) { "/sysbgm.ps3" },

        WebManCommand(
            "refresh", WebManTopic.Console, mark("Scan for games"), mark("Reads all game folders again and updates the list on the XMB."),
            takesLong = true, jobText = mark("name of a running job", "Scan for games"),
        ) { "/refresh.ps3?xmb" },
        WebManCommand("info", WebManTopic.Console, mark("System information"), mark("Shows temperatures, firmware and free space on the TV.")) { "/popup.ps3" },
        WebManCommand(
            "browser", WebManTopic.Console, mark("Open a web page"), mark("Opens a web page in the browser of the PS3."),
            listOf(WebManInput(mark("Web address"), "", WebManInputKind.WebAddress)), mark("Open"),
        ) { "/browser.ps3?" + WebManPath.escapeValue(it[0]) },

        WebManCommand(
            "download-package", WebManTopic.Install, mark("Download a package"), mark("The PS3 downloads a PKG file to /dev_hdd0/packages."),
            listOf(WebManInput(mark("Address of the PKG file"), "", WebManInputKind.DownloadAddress)), mark("Download"),
        ) { "/xmb.ps3/download.ps3?url=" + WebManPath.escapeValue(it[0]) },
        WebManCommand(
            "download-file", WebManTopic.Install, mark("Download a file"), mark("The PS3 downloads a file into a folder. A missing folder is created."),
            listOf(WebManInput(mark("Address of the file"), "", WebManInputKind.DownloadAddress), WebManInput(mark("Folder on the PS3"), "/dev_hdd0/packages", WebManInputKind.ConsolePath)), mark("Download"),
        ) { "/xmb.ps3/download.ps3?to=" + WebManPath.escapeValue(it[1]) + "&url=" + WebManPath.escapeValue(it[0]) },
        WebManCommand(
            "install-address", WebManTopic.Install, mark("Download and install"), mark("The PS3 downloads a PKG file, installs it and deletes the file."),
            listOf(WebManInput(mark("Address of the PKG file"), "", WebManInputKind.DownloadAddress)), mark("Install"),
        ) { "/xmb.ps3/install.ps3?url=" + WebManPath.escapeValue(it[0]) },
        WebManCommand(
            "install-package", WebManTopic.Install, mark("Install a package"), mark("Installs a PKG file that is on the PS3 or on a USB drive."),
            listOf(WebManInput(mark("Path of the PKG file"), "/dev_hdd0/packages/Homebrew.pkg", WebManInputKind.ConsolePath)), mark("Install"),
            takesLong = true, jobText = mark("name of a running job", "Install a package"),
        ) { "/install.ps3" + WebManPath.escape(it[0]) },
        WebManCommand(
            "install-theme", WebManTopic.Install, mark("Install a theme"), mark("Installs a P3T file that is on the PS3 or on a USB drive."),
            listOf(WebManInput(mark("Path of the P3T file"), "/dev_hdd0/Themes/THEME.p3t", WebManInputKind.ConsolePath)), mark("Install"),
            takesLong = true, jobText = mark("name of a running job", "Install a theme"),
        ) { "/install.ps3" + WebManPath.escape(it[0]) },

        WebManCommand("shutdown", WebManTopic.Power, mark("Shut down"), mark("Turns the PS3 off."), questionText = endsGame, endsConnection = true) { "/shutdown.ps3" },
        WebManCommand("restart", WebManTopic.Power, mark("Restart"), mark("Restarts the PS3 without a scan for games."), questionText = endsGame, endsConnection = true) { "/restart.ps3" },
        WebManCommand("restart-scan", WebManTopic.Power, mark("Restart and scan"), mark("Restarts the PS3 and lets webMAN MOD scan for games."), questionText = endsGame, endsConnection = true) { "/restart.ps3?0" },
        WebManCommand(
            "restart-version", WebManTopic.Power, mark("Restart, show version"), mark("Restarts the PS3 and shows the lowest firmware it can be changed to."), questionText = endsGame, endsConnection = true,
        ) { "/restart.ps3?min" },
        WebManCommand("reboot-hard", WebManTopic.Power, mark("Hard reboot"), mark("Restarts all parts of the console."), questionText = endsGame, endsConnection = true) { "/reboot.ps3" },
        WebManCommand("reboot-soft", WebManTopic.Power, mark("Soft reboot"), mark("Restarts only the system software."), questionText = endsGame, endsConnection = true) { "/reboot.ps3?soft" },
        WebManCommand(
            "reboot-quick", WebManTopic.Power, mark("Quick reboot"), mark("Loads the system software again without a check of the hardware."), questionText = endsGame, endsConnection = true,
        ) { "/reboot.ps3?quick" },
        WebManCommand("reboot-vsh", WebManTopic.Power, mark("Reboot via XMB"), mark("Restarts the way the XMB does it."), questionText = endsGame, endsConnection = true) { "/reboot.ps3?vsh" },
    )

    /** The most used commands, for the start page of the console. */
    val mostUsed: List<WebManCommand> get() = listOf("play", "exit", "refresh", "info", "restart", "shutdown").map { find(it) }

    /** Commands that need an address or a path, installations first. */
    val withInputs: List<WebManCommand> get() = all.filter { it.inputs.isNotEmpty() }.sortedBy { it.topic != WebManTopic.Install }

    fun find(id: String): WebManCommand = all.first { it.id == id }

    /** Commands without values, for simple buttons. */
    fun buttonsOf(topic: WebManTopic): List<WebManCommand> = all.filter { it.topic == topic && it.inputs.isEmpty() }

    /** Mounts a backup. The path is escaped already, see [WebManPath]. */
    fun mount(escapedPath: String): String = "/mount.ps3$escapedPath"

    /** Mounts a backup and starts it. Only for backups on the console itself, not for network folders. */
    fun mountAndPlay(escapedPath: String): String = "/play.ps3$escapedPath"

    /** Starts what is mounted. */
    const val PLAY = "/play.ps3"

    /** Starts an installed game. */
    fun playInstalled(titleId: String): String = "/play.ps3?" + WebManPath.escapeValue(titleId)

    fun installPackage(escapedPath: String): String = "/install.ps3$escapedPath"

    /** Text for the user when the answer is there. */
    fun resultText(title: String, reply: WebManReply): String = if (reply.text.isEmpty()) t("{0}: sent to the PS3.", title) else Texts.titled(title, Texts.listOf(reply.text.split('\n')))

    /** Text for the temperatures, also when there are none. */
    fun statusText(status: WebManStatus?): String = if (status == null) t("webMAN MOD answers, but sends no temperatures.") else t("CPU {0} °C, RSX {1} °C", status.cpu, status.rsx)
}

/** A page of the web interface. */
enum class WebManPage(private val text: String, val path: String) {
    Start(mark("Start page"), "/"),
    Celsius(mark("Temperatures in °C"), "/tempc.html"),
    Fahrenheit(mark("Temperatures in °F"), "/tempf.html"),
    Setup(mark("Setup"), "/setup.ps3"),
    ;

    val title: String get() = t(text)
}
