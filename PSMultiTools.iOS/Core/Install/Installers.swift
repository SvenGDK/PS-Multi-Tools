import Foundation

/// The services on consoles that install a package from an address.
enum InstallerKind: CaseIterable, Hashable {
    /// App of the PS4 with a web service.
    case remoteInstaller
    /// GoldHEN runs a small program that this app sends.
    case goldHen
    /// Web form of etaHEN.
    case etaHen2
    /// JSON message to etaHEN.
    case etaHen1
    /// Payload of the project pkg-sender.
    case receiver
    /// Service of the ezRemote client.
    case ezRemote

    var console: ConsoleId {
        switch self {
        case .remoteInstaller, .goldHen: .ps4
        case .etaHen2, .etaHen1, .receiver, .ezRemote: .ps5
        }
    }

    /// The usual port of the service.
    var port: Int {
        switch self {
        case .remoteInstaller, .etaHen2, .receiver: 12800
        case .goldHen, .etaHen1: 9090
        case .ezRemote: 9040
        }
    }

    var label: String {
        switch self {
        case .remoteInstaller: t("Remote Package Installer")
        case .goldHen: t("GoldHEN (BinLoader Server)")
        case .etaHen2: t("etaHEN (Direct Package Installer V2)")
        case .etaHen1: t("etaHEN (Direct Package Installer V1)")
        case .receiver: t("pkg-sender receiver")
        case .ezRemote: t("ezRemote")
        }
    }

    /// What the user has to do on the console before it works.
    var help: String {
        switch self {
        case .remoteInstaller: t("Open the app Remote Package Installer on the PS4 and keep it open.")
        case .goldHen: t("Turn on \"BinLoader Server\" in the settings of GoldHEN.")
        case .etaHen2: t("Turn on the Direct Package Installer V2 in the etaHEN toolbox under Services.")
        case .etaHen1: t("Turn on the Direct Package Installer in the etaHEN toolbox under Services.")
        case .receiver: t("Start pkg-receiver.elf on the PS5.")
        case .ezRemote: t("Start the package installer of ezRemote on the PS5.")
        }
    }

    /// The installers of a console, the most convenient one first.
    static func of(_ console: ConsoleId) -> [InstallerKind] { allCases.filter { $0.console == console } }
}

/// An installer that answers on a console.
struct FoundInstaller: Hashable {
    let kind: InstallerKind
    let port: Int

    /// - Parameter port: Nil for the usual port of the service.
    init(kind: InstallerKind, port: Int? = nil) {
        self.kind = kind
        self.port = port ?? kind.port
    }
}

/// What an installer needs to know about a package.
struct InstallRequest {
    let url: String
    let name: String
    var contentId = ""
    /// GD, AC, AL or DP, as the header of the package says.
    var contentType = "GD"
    var size = 0
    /// Checksum in the header of PS4 packages as hex text.
    var digest = ""
    var icon: [UInt8]?
    var iconUrl: String?
    /// Address of the description of a package on the own web server. Only the way through GoldHEN needs it.
    var manifestUrl: String?
    /// Tells whether the console has loaded something from the own web server.
    var hasStarted: () -> Bool = { false }
}

/// Progress that the console itself reports.
struct TaskState: Equatable {
    let done: Int
    let total: Int
    let secondsLeft: Int
    let isFinished: Bool
    let error: Int
}

/// An installation that the console reports about.
protocol InstallTask: AnyObject {
    func read(_ operation: Operation) throws -> TaskState

    func pause(_ operation: Operation) throws

    func resume(_ operation: Operation) throws

    /// Removes the download from the list of the console.
    func remove(_ operation: Operation) throws
}

/// A connection to an installer. It is used for one package after the other.
protocol PackageInstaller: Closeable {
    /// Asks the console to load and install a package. Fails with the reason of the console. Returns nil when the console gives no progress.
    func install(_ request: InstallRequest, _ operation: Operation) throws -> InstallTask?
}

extension PackageInstaller {
    func close() {}
}

enum PackageInstallers {
    /// - Parameter ownAddress: Address of this device in the network of the console.
    static func create(_ host: String, _ installer: FoundInstaller, _ ownAddress: String) -> PackageInstaller {
        switch installer.kind {
        case .remoteInstaller: RemoteInstaller(host: host, port: installer.port)
        case .goldHen: GoldHenInstaller(host: host, ownAddress: ownAddress)
        case .etaHen2: EtaHenInstaller(host: host, port: installer.port)
        case .etaHen1: EtaHenMessageInstaller(host: host, port: installer.port)
        case .receiver: ReceiverInstaller(host: host, port: installer.port)
        case .ezRemote: EzRemoteInstaller(host: host, port: installer.port)
        }
    }
}

/// Texts for the error codes of the install services.
enum InstallErrors {
    /// The console has no more information than the code, so the text names the usual reason, if there is one.
    static func describe(_ code: Int) -> String {
        let text = t("The console did not install the package, error {0} (0x{1}).", Int(Int32(truncatingIfNeeded: code)), hex(code & 0xFFFF_FFFF, digits: 8))
        return Texts.sentences(text, reasonOf(code))
    }

    static func failure(_ code: Int) -> UserException { UserException(describe(code)) }

    /// The error for a console that explains itself in words. The reason can be empty.
    static func refusal(_ reason: String) -> UserException {
        UserException(reason.isEmpty ? t("The console did not install the package and gave no reason.") : t("The console did not install the package. Its reason: {0}", reason))
    }

    /// - Parameter code: The services write the same number with or without a sign.
    static func reasonOf(_ code: Int) -> String? {
        switch UInt32(truncatingIfNeeded: code) {
        // Background downloads of the PS4.
        case 0x8099_0033: t("The console could not load the package. It has to be in the same network as this device.")
        case 0x8099_0015, 0x8099_0086: t("An older download of this package is still in the list of the console. Delete it there first.")
        case 0x8099_0088: t("The console has this package already.")
        case 0x8099_0006: t("The installer on the console does not support this package.")
        case 0x8099_0039, 0x8099_0085: t("The console does not have enough free space.")
        // Installer of the PS4 and PS5.
        case 0x80A3_0002, 0x80A3_0010, 0x80A3_0026, 0x80A3_002E, 0x80A3_002F: t("The console does not have enough free space.")
        case 0x80A3_0004, 0x80A3_000A: t("The main game is missing. Install it first.")
        case 0x80A3_0006, 0x80A3_0009: t("The console does not accept this kind of package.")
        case 0x80A3_0008, 0x80A3_000B, 0x80A3_0014: t("The package is damaged or incomplete.")
        case 0x80A3_000C: t("The game is running. Close it on the console first.")
        case 0x80A3_000D: t("The package needs a newer system version.")
        case 0x80A3_0015, 0x80A3_0021: t("The console is installing something else. Wait until it finishes.")
        case 0x80A3_0016, 0x80A3_0022: t("The console has this package already.")
        case 0x80A3_0019: t("The update does not fit the installed game.")
        default: nil
        }
    }
}
