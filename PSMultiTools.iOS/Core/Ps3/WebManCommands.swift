import Foundation

/// What a command is about. The order is the order on the page.
enum WebManTopic: CaseIterable {
    case game, console, install, power

    var title: String {
        switch self {
        case .game: t("Game and disc")
        case .console: t("Console")
        case .install: t("Downloads and installation")
        case .power: t("Power")
        }
    }
}

enum WebManInputKind {
    /// An address that starts with http:// or https://.
    case webAddress

    /// Like ``webAddress``, for downloads by webMAN MOD, which cuts addresses at "&".
    case downloadAddress

    /// A path on the console that starts with "/".
    case consolePath
}

/// A value the user types for a command.
struct WebManInput {
    private let text: String
    /// The text the field starts with.
    let preset: String
    let kind: WebManInputKind

    init(text: String, preset: String, kind: WebManInputKind) {
        self.text = text
        self.preset = preset
        self.kind = kind
    }

    /// Name of the field.
    var label: String { t(text) }

    /// What an empty field shows.
    var placeholder: String { kind == .consolePath ? "/dev_hdd0/" : "http://" }

    /// Returns an error text for a value that cannot be sent, or nil.
    func check(_ value: String) -> String? {
        let text = value.trim()
        if kind == .consolePath { return text.count > 1 && text.hasPrefix("/") && !text.hasSuffix("/") ? nil : t("Enter a path on the PS3 such as /dev_hdd0/packages.") }
        if !Web.isAddress(text) { return t("Enter an address that starts with http:// or https://.") }
        return kind == .downloadAddress && text.contains("&") ? t("webMAN MOD cuts off addresses at the character &. Use an address without it.") : nil
    }
}

/// A command of webMAN MOD that is started with a web request.
struct WebManCommand: Identifiable {
    let id: String
    let topic: WebManTopic
    private let labelText: String
    private let descriptionText: String
    /// Values the user has to enter. Without them the command is a simple button.
    let inputs: [WebManInput]
    private let sendText: String
    private let questionText: String?
    private let jobText: String?
    /// The console switches off or restarts, so it may not answer any more.
    let endsConnection: Bool
    /// The console answers only when the work is done.
    let takesLong: Bool
    private let path: ([String]) -> String

    fileprivate init(
        _ id: String, _ topic: WebManTopic, _ label: String, _ description: String, inputs: [WebManInput] = [], send: String = mark("Send"),
        question: String? = nil, job: String? = nil, endsConnection: Bool = false, takesLong: Bool = false, _ path: @escaping ([String]) -> String
    ) {
        self.id = id
        self.topic = topic
        labelText = label
        descriptionText = description
        self.inputs = inputs
        sendText = send
        questionText = question
        jobText = job
        self.endsConnection = endsConnection
        self.takesLong = takesLong
        self.path = path
    }

    /// Text of the button.
    var label: String { t(labelText) }

    var description: String { t(descriptionText) }

    /// Text of the button that sends the values.
    var sendLabel: String { t(sendText) }

    /// What the user has to know before the command is sent, because the running game ends. Nil when nothing is lost.
    var question: String? { questionText.map { t($0) } }

    /// Text of the question whether to send the command. Nil when no question is needed.
    var confirmation: String? { question.map { Texts.sentences(description, $0) } }

    /// Name in the list of running and finished jobs, where it must not read like an order.
    var jobName: String { t(jobText ?? labelText) }

    /// The address behind the host name. The values have to be checked with ``WebManInput/check(_:)`` before.
    func pathFor(values: [String] = []) -> String { path(values.map { $0.trim() }) }

    /// Text for the user when the answer is there: "Scan for games: 12 games found".
    func resultOf(_ reply: WebManReply) -> String { WebManCommands.resultText(label, reply) }
}

/// All commands of webMAN MOD that PS Multi Tools offers.
enum WebManCommands {
    static let all: [WebManCommand] = game + console + install + power

    private static let endsGame = mark("A running game ends without saving.")

    private static let game: [WebManCommand] = [
        WebManCommand("play", .game, mark("Start the disc"), mark("Starts the inserted disc or the mounted backup.")) { _ in "/play.ps3" },
        WebManCommand("unmount", .game, mark("Unmount the backup"), mark("Takes the mounted backup out of the console.")) { _ in "/mount.ps3/unmount" },
        WebManCommand("eject", .game, mark("Eject the disc"), mark("Ejects the disc from the drive.")) { _ in "/eject.ps3" },
        WebManCommand("insert", .game, mark("Insert the disc"), mark("Pulls in a disc that is in the slot.")) { _ in "/insert.ps3" },
        WebManCommand("exit", .game, mark("Exit to XMB"), mark("Ends the running game and shows the XMB."), question: endsGame) { _ in "/xmb.ps3$exit" },
        WebManCommand("reload", .game, mark("Restart the game"), mark("Starts the running game again."), question: endsGame) { _ in "/xmb.ps3$reloadgame" },
        WebManCommand("record", .game, mark("Record video"), mark("Starts or stops the recording of a running game.")) { _ in "/videorec.ps3" },
        WebManCommand("music", .game, mark("Background music"), mark("Turns music during games on or off.")) { _ in "/sysbgm.ps3" },
    ]

    private static let console: [WebManCommand] = [
        WebManCommand(
            "refresh", .console, mark("Scan for games"), mark("Reads all game folders again and updates the list on the XMB."),
            job: mark("name of a running job", "Scan for games"), takesLong: true
        ) { _ in "/refresh.ps3?xmb" },
        WebManCommand("info", .console, mark("System information"), mark("Shows temperatures, firmware and free space on the TV.")) { _ in "/popup.ps3" },
        WebManCommand(
            "browser", .console, mark("Open a web page"), mark("Opens a web page in the browser of the PS3."),
            inputs: [WebManInput(text: mark("Web address"), preset: "", kind: .webAddress)], send: mark("Open")
        ) { "/browser.ps3?" + WebManPath.escapeValue($0[0]) },
    ]

    private static let install: [WebManCommand] = [
        WebManCommand(
            "download-package", .install, mark("Download a package"), mark("The PS3 downloads a PKG file to /dev_hdd0/packages."),
            inputs: [WebManInput(text: mark("Address of the PKG file"), preset: "", kind: .downloadAddress)], send: mark("Download")
        ) { "/xmb.ps3/download.ps3?url=" + WebManPath.escapeValue($0[0]) },
        WebManCommand(
            "download-file", .install, mark("Download a file"), mark("The PS3 downloads a file into a folder. A missing folder is created."),
            inputs: [
                WebManInput(text: mark("Address of the file"), preset: "", kind: .downloadAddress),
                WebManInput(text: mark("Folder on the PS3"), preset: "/dev_hdd0/packages", kind: .consolePath),
            ],
            send: mark("Download")
        ) { "/xmb.ps3/download.ps3?to=" + WebManPath.escapeValue($0[1]) + "&url=" + WebManPath.escapeValue($0[0]) },
        WebManCommand(
            "install-address", .install, mark("Download and install"), mark("The PS3 downloads a PKG file, installs it and deletes the file."),
            inputs: [WebManInput(text: mark("Address of the PKG file"), preset: "", kind: .downloadAddress)], send: mark("Install")
        ) { "/xmb.ps3/install.ps3?url=" + WebManPath.escapeValue($0[0]) },
        WebManCommand(
            "install-package", .install, mark("Install a package"), mark("Installs a PKG file that is on the PS3 or on a USB drive."),
            inputs: [WebManInput(text: mark("Path of the PKG file"), preset: "/dev_hdd0/packages/Homebrew.pkg", kind: .consolePath)], send: mark("Install"),
            job: mark("name of a running job", "Install a package"), takesLong: true
        ) { "/install.ps3" + WebManPath.escape($0[0]) },
        WebManCommand(
            "install-theme", .install, mark("Install a theme"), mark("Installs a P3T file that is on the PS3 or on a USB drive."),
            inputs: [WebManInput(text: mark("Path of the P3T file"), preset: "/dev_hdd0/Themes/THEME.p3t", kind: .consolePath)], send: mark("Install"),
            job: mark("name of a running job", "Install a theme"), takesLong: true
        ) { "/install.ps3" + WebManPath.escape($0[0]) },
    ]

    private static let power: [WebManCommand] = [
        WebManCommand("shutdown", .power, mark("Shut down"), mark("Turns the PS3 off."), question: endsGame, endsConnection: true) { _ in "/shutdown.ps3" },
        WebManCommand("restart", .power, mark("Restart"), mark("Restarts the PS3 without a scan for games."), question: endsGame, endsConnection: true) { _ in "/restart.ps3" },
        WebManCommand(
            "restart-scan", .power, mark("Restart and scan"), mark("Restarts the PS3 and lets webMAN MOD scan for games."), question: endsGame, endsConnection: true
        ) { _ in "/restart.ps3?0" },
        WebManCommand(
            "restart-version", .power, mark("Restart, show version"), mark("Restarts the PS3 and shows the lowest firmware it can be changed to."), question: endsGame,
            endsConnection: true
        ) { _ in "/restart.ps3?min" },
        WebManCommand("reboot-hard", .power, mark("Hard reboot"), mark("Restarts all parts of the console."), question: endsGame, endsConnection: true) { _ in "/reboot.ps3" },
        WebManCommand(
            "reboot-soft", .power, mark("Soft reboot"), mark("Restarts only the system software."), question: endsGame, endsConnection: true
        ) { _ in "/reboot.ps3?soft" },
        WebManCommand(
            "reboot-quick", .power, mark("Quick reboot"), mark("Loads the system software again without a check of the hardware."), question: endsGame, endsConnection: true
        ) { _ in "/reboot.ps3?quick" },
        WebManCommand(
            "reboot-vsh", .power, mark("Reboot via XMB"), mark("Restarts the way the XMB does it."), question: endsGame, endsConnection: true
        ) { _ in "/reboot.ps3?vsh" },
    ]

    /// The most used commands, for the start page of the console.
    static var mostUsed: [WebManCommand] { ["play", "exit", "refresh", "info", "restart", "shutdown"].map(find) }

    /// Commands that need an address or a path, installations first.
    static var withInputs: [WebManCommand] { all.filter { !$0.inputs.isEmpty }.sortedBy { $0.topic == .install ? 0 : 1 } }

    static func find(_ id: String) -> WebManCommand { all.first { $0.id == id }! }

    /// Commands without values, for simple buttons.
    static func buttonsOf(_ topic: WebManTopic) -> [WebManCommand] { all.filter { $0.topic == topic && $0.inputs.isEmpty } }

    /// Mounts a backup. The path is escaped already, see ``WebManPath``.
    static func mount(_ escapedPath: String) -> String { "/mount.ps3\(escapedPath)" }

    /// Mounts a backup and starts it. Only for backups on the console itself, not for network folders.
    static func mountAndPlay(_ escapedPath: String) -> String { "/play.ps3\(escapedPath)" }

    /// Starts what is mounted.
    static let play = "/play.ps3"

    /// Starts an installed game.
    static func playInstalled(_ titleId: String) -> String { "/play.ps3?" + WebManPath.escapeValue(titleId) }

    static func installPackage(_ escapedPath: String) -> String { "/install.ps3\(escapedPath)" }

    /// Text for the user when the answer is there.
    static func resultText(_ title: String, _ reply: WebManReply) -> String {
        reply.text.isEmpty ? t("{0}: sent to the PS3.", title) : Texts.titled(title, Texts.listOf(reply.text.components(separatedBy: "\n")))
    }

    /// Text for the temperatures, also when there are none.
    static func statusText(_ status: WebManStatus?) -> String {
        guard let status else { return t("webMAN MOD answers, but sends no temperatures.") }
        return t("CPU {0} °C, RSX {1} °C", status.cpu, status.rsx)
    }
}

/// A page of the web interface.
enum WebManPage: CaseIterable {
    case start, celsius, fahrenheit, setup

    var title: String {
        switch self {
        case .start: t("Start page")
        case .celsius: t("Temperatures in °C")
        case .fahrenheit: t("Temperatures in °F")
        case .setup: t("Setup")
        }
    }

    var path: String {
        switch self {
        case .start: "/"
        case .celsius: "/tempc.html"
        case .fahrenheit: "/tempf.html"
        case .setup: "/setup.ps3"
        }
    }
}
