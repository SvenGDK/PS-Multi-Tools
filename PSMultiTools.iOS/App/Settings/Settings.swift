import Foundation

/// Address and ports of one console.
struct ConsoleAddress: Codable, Equatable {
    var host = ""
    var ftpPort = 2121
    var payloadPort = 9021
    var user = "anonymous"
    var password = "anonymous"

    var ftp: FtpAddress { FtpAddress(host: host, port: ftpPort, user: user.isEmpty ? "anonymous" : user, password: password) }

    /// The usual ports of the services on a console.
    static func usual(_ console: ConsoleId) -> ConsoleAddress {
        switch console {
        case .ps3: ConsoleAddress(ftpPort: 21, payloadPort: 0)
        case .ps4: ConsoleAddress(payloadPort: 9090)
        default: ConsoleAddress()
        }
    }
}

/// A folder of the library.
struct LibraryFolder: Codable, Equatable, Hashable {
    /// The bookmark of the folder, see ``Bookmarks``.
    let address: String
    let name: String
}

/// What the app remembers.
struct Settings: Codable, Equatable {
    /// Code of a language, nil for the one of the system.
    var language: String?
    var theme = ThemeChoice.automatic
    /// Bookmark of the folder for results, nil for the folder of the app.
    var outputFolder: String?
    var consoles: [String: ConsoleAddress] = [:]
    /// The console the user works with most, chosen first by tools for several consoles.
    var lastConsole: ConsoleId?
    var recentTools: [String] = []
    var checksForUpdates = true
    var loadsCovers = true
    var libraryFolders: [LibraryFolder] = []
    /// Web address of the own download server, "" for the one of this version.
    var downloadServer = ""
    /// Values of single tools, for example "sender.port".
    var values: [String: String] = [:]

    init() {}

    /// Values that are missing or damaged get their usual content, so an older or newer file never costs all settings.
    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ usual: T) -> T { (try? box.decodeIfPresent(T.self, forKey: key)) ?? usual }
        language = read(.language, nil)
        theme = read(.theme, .automatic)
        outputFolder = read(.outputFolder, nil)
        consoles = read(.consoles, [:])
        lastConsole = read(.lastConsole, nil)
        recentTools = read(.recentTools, [])
        checksForUpdates = read(.checksForUpdates, true)
        loadsCovers = read(.loadsCovers, true)
        libraryFolders = read(.libraryFolders, [])
        downloadServer = read(.downloadServer, "")
        values = read(.values, [:])
    }

    func console(_ id: ConsoleId) -> ConsoleAddress { consoles[id.rawValue] ?? .usual(id) }
}

/// Keeps the settings in a file of the app.
@MainActor @Observable
final class SettingsStore {
    private let file: URL
    @ObservationIgnored private let writer = DispatchQueue(label: "settings")

    /// The current values. Views that read them are drawn again after a change.
    private(set) var current: Settings

    init(_ folder: URL) {
        file = folder.appendingPathComponent("settings.json")
        do {
            current = try JSONDecoder().decode(Settings.self, from: Data(contentsOf: file))
        } catch {
            if FileManager.default.fileExists(atPath: file.path) { AppLog.error("Settings", "The settings could not be read", error) }
            current = Settings()
        }
    }

    func update(_ change: (inout Settings) -> Void) {
        var next = current
        change(&next)
        if next == current { return }
        current = next
        let file = file
        writer.async {
            do { try JSONEncoder().encode(next).write(to: file, options: .atomic) } catch { AppLog.error("Settings", "The settings could not be saved", error) }
        }
    }

    func setConsole(_ id: ConsoleId, _ address: ConsoleAddress) { update { $0.consoles[id.rawValue] = address } }

    func value(_ key: String) -> String? { current.values[key] }

    func setValue(_ key: String, _ value: String?) { update { $0.values[key] = value } }
}
