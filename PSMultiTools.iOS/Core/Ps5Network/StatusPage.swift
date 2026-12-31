import Foundation

/// A payload that a button of the app sends. The user chooses its file once, or the app loads it from the release page of the project.
enum BundledPayload: CaseIterable, Hashable {
    case kstuffToggle, spoofer, lapse

    var fileName: String {
        switch self {
        case .kstuffToggle: "kstuff-toggle.elf"
        case .spoofer: "spoof.elf"
        case .lapse: "lapse.js"
        }
    }

    /// The project on GitHub, nil when it has no release page.
    var repo: String? { self == .kstuffToggle ? "EchoStretch/kstuff-toggle" : nil }

    /// The file on the release page.
    var asset: String { self == .kstuffToggle ? "kstuff-toggle.zip" : "" }

    /// Where the app remembers the file that the user has chosen.
    var settingsKey: String { "payload.file.\(fileName)" }

    /// Title of the question where to get the file.
    var missingTitle: String { t("{0} is missing", fileName) }

    /// What the user can do when no file was chosen yet. Without a release page there is only one way.
    var missingText: String {
        guard let repo else { return t("The file {0} does not exist. It was part of PS Multi Tools 16.", fileName) }
        return t("Download the newest version from github.com/{0} or choose the file.", repo)
    }

    /// Sends the payload. Without a file of the user the newest version is loaded, which needs a release page.
    func send(_ own: StorageFile?, _ host: String, _ port: Int, _ store: PayloadStore, _ operation: Operation) throws {
        let file: StorageFile
        if let own { file = own } else if let repo { file = try store.get(repo, asset, operation) } else { throw UserException(missingText) }
        try PayloadFiles.send(file, host, port, operation)
    }
}

/// The buttons of the page with the console data.
enum QuickAction: CaseIterable, Hashable {
    case toggleKstuff, spoofFirmware, clearErrors, openStartPage, openFileBrowser

    var title: String {
        switch self {
        case .toggleKstuff: t("Turn kstuff off or on")
        case .spoofFirmware: t("Show the highest firmware version")
        case .clearErrors: t("Clear the error history")
        case .openStartPage: t("websrv start page")
        case .openFileBrowser: t("websrv file browser")
        }
    }

    var help: String {
        switch self {
        case .toggleKstuff: t("Sends kstuff-toggle.elf to the ELF loader. Send it again to change back.")
        case .spoofFirmware:
            t("Sends spoof.elf to the ELF loader, so discs that ask for newer firmware can be installed. Then eject the disc and insert it again. Send spoof.elf again to change back.")
        case .clearErrors: t("Deletes the list in Settings, System, System Software, Error History over FTP.")
        case .openStartPage: t("Opens the page of the websrv payload that starts homebrew and games.")
        case .openFileBrowser: t("Shows the files of the PS5 in your browser, read-only.")
        }
    }

    var button: String {
        switch self {
        case .toggleKstuff, .spoofFirmware: t("Send")
        case .clearErrors: t("Clear")
        case .openStartPage, .openFileBrowser: t("Open")
        }
    }

    /// The payload that the button sends.
    var payload: BundledPayload? {
        switch self {
        case .toggleKstuff: .kstuffToggle
        case .spoofFirmware: .spoofer
        default: nil
        }
    }

    /// The page of websrv that the button opens, see ``WebSrv``.
    var page: String? {
        switch self {
        case .openStartPage: WebSrv.startPage
        case .openFileBrowser: WebSrv.fileBrowser
        default: nil
        }
    }

    /// Sends the payload of this action to the ELF loader and returns a message for the user.
    /// - Parameter file: The file that the user has chosen, nil to load it from the release page.
    func send(_ file: StorageFile?, _ host: String, _ port: Int, _ store: PayloadStore, _ operation: Operation) throws -> String {
        guard let payload else { preconditionFailure("\(self) sends nothing.") }
        try payload.send(file, host, port, store, operation)
        return self == .toggleKstuff
            ? t("kstuff was turned off or on. Send the payload again to change back.")
            : t("The PS5 shows the highest firmware version now. Eject the disc and insert it again to install it. Send the payload again to change back.")
    }
}

/// Reads the data of a PS5 and its disc.
enum StatusReader {
    /// Model, serial number, versions and temperatures. Needs the payload shsrv.
    static func readConsole(_ host: String, _ operation: Operation, port: Int = ShellClient.port) throws -> [DetailRow] {
        try operation.begin(t("Connecting to the shell server"))
        return try use(ShellClient.connect(host, operation, port: port)) { shell in
            let status = try ShellClient.parseStatus(shell.greeting)
            try operation.begin(t("Reading the AuthID"))
            let authId = try shell.run("authid", operation)
            let details = Details()
            details.add(t("Model"), status.model)
            details.add(t("Serial number"), status.serial)
            details.add(t("System software"), status.software)
            details.add(t("Temperature of the chip"), status.socTemperature)
            details.add(t("Temperature of the processor"), status.cpuTemperature)
            details.add(t("Processor clock"), status.cpuFrequency)
            details.add(t("AuthID of the shell"), authId)
            return details.rows
        }
    }

    /// What the disc in the drive tells about itself.
    static func readDisc(_ address: FtpAddress, _ operation: Operation) throws -> [DetailRow] {
        try use(ConsoleFtp.connectToAny(address, operation)) { ftp in
            try operation.begin(t("Reading the disc information"))
            return try DiscInfo.read(ftp, operation).toRows()
        }
    }
}

/// The list of errors that the PS5 shows in its settings.
enum ErrorHistory {
    static let remoteFolder = "/system_data/priv/error/history"

    /// Counts the entries.
    static func count(_ address: FtpAddress, _ operation: Operation) throws -> Int {
        try use(ConsoleFtp.connectToAny(address, operation)) { try list($0, operation).count }
    }

    /// Question before ``clear(_:_:)``, nil when the list is empty.
    static func question(_ count: Int, _ host: String) -> String? {
        if count == 0 { return nil }
        return t(count, "{0} file in {1} on the PS5 at {2} will be deleted.", "{0} files in {1} on the PS5 at {2} will be deleted.", count, remoteFolder, host)
    }

    static var emptyText: String { t("The error history is already empty.") }

    /// Deletes all entries and returns a message for the user.
    static func clear(_ address: FtpAddress, _ operation: Operation) throws -> String {
        try use(ConsoleFtp.connectToAny(address, operation)) { ftp in
            let files = try list(ftp, operation)
            for file in files { try ftp.deleteFile(file.path, operation) }
            return t(files.count, "The error history was cleared. {0} entry was deleted.", "The error history was cleared. {0} entries were deleted.", files.count)
        }
    }

    /// The files of the list. Folders are left alone.
    private static func list(_ ftp: ConsoleFtp, _ operation: Operation) throws -> [FtpEntry] { try ftp.list(remoteFolder, operation).filter { !$0.isFolder } }
}
