import Foundation

/// The jobs around the YouTube app with Y2JB.
enum YouTubeTask: CaseIterable, Hashable {
    case replaceData
    case saveUpdate
    case reinstall
    case sendLapse
    case sendEtaHen
    case sendOwn

    var label: String {
        switch self {
        case .replaceData: t("Replace download0.dat")
        case .saveUpdate: t("Save y2jb_update.zip to a USB drive")
        case .reinstall: t("Install YouTube again")
        case .sendLapse: t("Send Lapse")
        case .sendEtaHen: t("Send etaHEN")
        case .sendOwn: t("Send your own payload")
        }
    }

    var help: String {
        switch self {
        case .replaceData: t("Copies the data file with Y2JB into the YouTube app. Close YouTube on the PS5 first.")
        case .saveUpdate: t("Downloads the newest update of the Y2JB autoloader. Put the drive into the PS5 and start YouTube, which installs it.")
        case .reinstall: t("Needs etaHEN with the Direct Package Installer V2 (toolbox, Services).")
        case .sendLapse: t("Start YouTube with Y2JB on the PS5 first and wait until it shows that it is waiting for a payload, and on which port.")
        case .sendEtaHen: t("Downloads the newest version from GitHub and sends it to the ELF loader. It is kept for the next time.")
        case .sendOwn: t("Sends a file to the ELF loader.")
        }
    }

    /// Text of the button that starts the job.
    var button: String {
        switch self {
        case .replaceData: t("Replace")
        case .saveUpdate: t("Save")
        case .reinstall: t("Install")
        case .sendLapse, .sendEtaHen, .sendOwn: t("Send")
        }
    }

    /// Name of the running job.
    var jobName: String {
        switch self {
        case .replaceData: t(mark("name of a running job", "Replace download0.dat"))
        case .saveUpdate: t(mark("name of a running job", "Save y2jb_update.zip to a USB drive"))
        case .reinstall: t(mark("name of a running job", "Install YouTube again"))
        case .sendLapse: t(mark("name of a running job", "Send Lapse"))
        case .sendEtaHen: t(mark("name of a running job", "Send etaHEN"))
        case .sendOwn: t(mark("name of a running job", "Send your own payload"))
        }
    }
}

/// Where the data file for the YouTube app comes from.
enum YouTubeData: CaseIterable, Hashable {
    case autoloader
    case y2jb
    case ownFile

    var label: String {
        switch self {
        case .autoloader: t("Newest Y2JB autoloader (itsPLK)")
        case .y2jb: t("Newest Y2JB (Gezine)")
        case .ownFile: t("Your own file")
        }
    }

    /// Explanation, "" when none is needed.
    var help: String {
        switch self {
        case .autoloader: t("About 320 MB. It is downloaded once and kept.")
        case .y2jb: t("About 300 MB. It is downloaded once and kept. This version does not block YouTube updates.")
        case .ownFile: ""
        }
    }

    /// The project on GitHub.
    var repo: String {
        switch self {
        case .autoloader: "itsPLK/ps5-y2jb-autoloader"
        case .y2jb: "Gezine/Y2JB"
        case .ownFile: ""
        }
    }

    /// The file on its release page.
    var asset: String {
        switch self {
        case .autoloader: "download0.dat"
        case .y2jb: "Y2JB_download0_*.zip"
        case .ownFile: ""
        }
    }
}

/// Everything around the YouTube app with Y2JB: its data file, the update for USB, installing the app again and sending payloads.
final class YouTubeToolbox {
    /// The package on the download server of the project. The address of the server is not part of the source code.
    private static let packagePath = "/ps5/hb/UP4381-PPSA01650_00-YOUTUBESIEA00000.pkg"
    private static let dataName = "download0.dat"
    private static let updateName = "y2jb_update.zip"

    private let store: PayloadStore
    private let releases: ReleaseSource

    init(store: PayloadStore, releases: ReleaseSource) {
        self.store = store
        self.releases = releases
    }

    /// Question before ``replaceData(_:_:_:_:_:)``.
    func replaceQuestion(_ titleId: String, _ host: String) -> String { t("The data file of {0} on the PS5 at {1} will be replaced. YouTube must be closed.", titleId, host) }

    /// Copies a data file into the app on the console and returns a message for the user.
    /// - Parameter ownFile: Only needed for ``YouTubeData/ownFile``.
    func replaceData(_ source: YouTubeData, _ ownFile: StorageFile?, _ titleId: String, _ address: FtpAddress, _ operation: Operation) throws -> String {
        if let problem = UpdateBlocker.checkTitleId(titleId) { throw UserException(problem) }
        let id = titleId.trim().uppercased()
        let isOwn = source == .ownFile
        guard let file = isOwn ? ownFile : try store.get(source.repo, source.asset, operation.part(0, 0.5)) else { throw UserException(t("Choose a file.")) }
        try use(ConsoleFtp.connect(address, operation)) { ftp in
            if try !ftp.exists("/user/appmeta/" + id, operation) {
                throw UserException(t("The app {0} is not installed on the PS5. Check the title ID, or install YouTube first.", id))
            }
            let remote = "/user/download/\(id)/\(Self.dataName)"
            try use(file.open()) { try ftp.uploadFile($0, remote, isOwn ? operation : operation.part(0.5, 1)) }
            operation.log(t("{0} was replaced.", remote))
        }
        return t("download0.dat was replaced. Start YouTube on the PS5.")
    }

    /// Question before ``saveUpdate(_:_:)``, nil when the drive has no update yet.
    func saveQuestion(_ drive: StorageFolder) throws -> String? { try drive.find(Self.updateName).map { t("{0} already exists.", $0.location) } }

    /// Loads the newest update to a USB drive. Returns a message for the user and the file.
    func saveUpdate(_ drive: StorageFolder, _ operation: Operation) throws -> (message: String, file: StorageFile) {
        guard let release = try releases.find(YouTubeData.autoloader.repo, Self.updateName, operation) else {
            throw UserException(t("The project has no y2jb_update.zip at the moment."))
        }
        let file = try releases.load(release, drive, Self.updateName, operation)
        return (t("y2jb_update.zip {0} was saved.", release.version), file)
    }

    /// Question before ``reinstall(_:_:_:port:)``.
    func reinstallQuestion(_ host: String) -> String { t("The PS5 at {0} will download and install the YouTube package.", host) }

    /// Lets etaHEN install the package of the app and returns a message for the user.
    /// - Parameter address: Result of ``packageAddress(_:_:)``.
    func reinstall(_ address: String, _ host: String, _ operation: Operation, port: Int = InstallerKind.etaHen2.port) throws -> String {
        let installer = PackageInstallers.create(host.trim(), FoundInstaller(kind: .etaHen2, port: port), "")
        defer { installer.close() }
        _ = try installer.install(InstallRequest(url: address, name: "YouTube"), operation)
        return t("The PS5 is installing YouTube. The download list of the console shows the progress.")
    }

    /// Sends the newest etaHEN to the ELF loader and returns a message for the user.
    func sendEtaHen(_ host: String, _ port: Int, _ operation: Operation) throws -> String {
        try send(store.get("etaHEN/etaHEN", "etaHEN-*.bin", operation), host, port, operation)
    }

    /// Sends a payload and returns a message for the user. Lapse needs the port that YouTube shows, usually ``PayloadFiles/y2jbPort``.
    func send(_ file: StorageFile, _ host: String, _ port: Int, _ operation: Operation) throws -> String {
        try PayloadFiles.send(file, host, port, operation)
        return t("{0} was sent to port {1}.", file.name, port)
    }

    /// Address of the YouTube package. Fails with a message for the user when there is none.
    /// - Parameters:
    ///   - typed: What the user has entered, "" for the package on the own download server.
    ///   - server: Address of the own download server, nil or "" when this build has none.
    static func packageAddress(_ typed: String, _ server: String?) throws -> String {
        let address = typed.trim()
        if address.isEmpty {
            guard let server = server?.nilIfEmpty else { throw UserException(t("Enter the address of the YouTube package.")) }
            return server.trimEnd("/") + packagePath
        }
        // The console loads the package itself, so the address has to be ready for a request.
        guard let clean = WebAddress.clean(address) else { throw UserException(t("Enter an address that starts with http:// or https://.")) }
        return clean
    }

    /// Explanation below the field with the address of the package.
    static func packageHelp(_ server: String?) -> String {
        server?.nilIfEmpty == nil
            ? t("This build has no address for the download server. Enter the address of the package.")
            : t("Empty: the package on the download server of PS Multi Tools (US version PPSA01650).")
    }

    /// Note for ``YouTubeTask/sendEtaHen`` and ``YouTubeTask/sendOwn``.
    static var loaderNote: String {
        t("The ELF loader that the Y2JB autoloader starts only takes payloads from the PS5 itself. To send from this device, add your own elfldr.elf to its autoload.txt.")
    }

    /// Why the updates of the app should be blocked with ``UpdateBlocker``.
    static var updateNote: String { t("YouTube must not update itself. Otherwise Y2JB is lost.") }
}
