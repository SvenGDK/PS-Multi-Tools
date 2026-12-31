import Foundation

/// A folder that webMAN MOD looks for on a ps3netsrv server.
struct NetServerContent {
    let name: String
    private let text: String

    fileprivate init(_ name: String, _ text: String) {
        self.name = name
        self.text = text
    }

    var description: String { t(text) }
}

/// The folders of a ps3netsrv server.
enum NetServerFolders {
    /// All folders webMAN MOD knows.
    static let contents = [
        NetServerContent("GAMES", mark("PS3 games as folders")),
        NetServerContent("PS3ISO", mark("PS3 disc images")),
        NetServerContent("PS2ISO", mark("PS2 disc images")),
        NetServerContent("PSXISO", mark("PS1 disc images")),
        NetServerContent("PSPISO", mark("PSP disc images")),
        NetServerContent("ROMS", mark("Games for emulators")),
        NetServerContent("GAMEI", mark("Installed PS3 games")),
        NetServerContent("PKG", mark("Packages")),
        NetServerContent("REDKEY", mark("Keys for encrypted PS3 images")),
        NetServerContent("BDISO", mark("Blu-ray movies")),
        NetServerContent("DVDISO", mark("DVD movies")),
        NetServerContent("PICTURE", mark("Pictures")),
        NetServerContent("MOVIES", mark("Movies")),
        NetServerContent("MUSIC", mark("Music")),
    ]

    /// Creates the folders that webMAN MOD looks for. Returns the names of the folders that did not exist.
    static func createStructure(_ folder: StorageFolder) throws -> [String] {
        var present: [String: StorageEntry] = [:]
        for entry in try folder.list() { present[entry.name.uppercased()] = entry }
        return try contents.map(\.name).filter { name in
            guard let entry = present[name] else {
                _ = try folder.folder(name)
                return true
            }
            if entry is StorageFile { throw UserException(t("{0} is a file, not a folder.", name)) }
            return false
        }
    }

    /// What to tell the user after ``createStructure(_:)``.
    static func structureText(_ created: [String]) -> String {
        created.isEmpty ? t("All subfolders already exist.") : t(created.count, "{0} subfolder was created.", "{0} subfolders were created.", created.count)
    }
}

/// The folder lists of the user. With them, folders from different drives appear as one folder on the PS3.
struct NetServerLists: Equatable {
    /// The folders of each list, for example of "PS3ISO", in the form in which the app saves them.
    let folders: [String: [String]]

    init(folders: [String: [String]] = [:]) { self.folders = folders }

    var isEmpty: Bool { folders.values.allSatisfy(\.isEmpty) }

    func of(_ name: String) -> [String] { folders[name] ?? [] }

    /// The lists with one more folder. `shown` is the place of the folder for the user.
    func plus(_ name: String, _ folder: String, shown: String? = nil) throws -> NetServerLists {
        if of(name).contains(folder) { throw UserException(t("{0} is already on the list.", shown ?? folder)) }
        return changed(name, of(name) + [folder])
    }

    func minus(_ name: String, _ folder: String) -> NetServerLists { changed(name, of(name).filter { $0 != folder }) }

    private func changed(_ name: String, _ list: [String]) -> NetServerLists {
        var folders = folders
        folders[name] = list
        return NetServerLists(folders: folders)
    }

    /// Which lists are used, for the page of the server.
    func summary() -> String {
        let used = NetServerFolders.contents.map { ($0.name, of($0.name).count) }.filter { $0.1 > 0 }.map { "\($0.0) (\($0.1))" }
        if used.isEmpty { return t("The lists are empty. With them, folders from different drives appear as one folder on the PS3.") }
        return t("These folders are on the lists: {0}.", Texts.listOf(used))
    }

    /// Opens the folders for the server. Folders that `open` cannot open are left out, for example when their drive is not connected, and `missing` gets them.
    /// Fails when no folder is left.
    func open(_ open: (String) throws -> StorageFolder, missing: (String, Error) -> Void = { _, _ in }) throws -> NetServerShare {
        if isEmpty { throw UserException(t("The folder lists are empty. Add folders to them first.")) }
        var problem: Error?
        var lists: [String: [StorageFolder]] = [:]
        for content in NetServerFolders.contents {
            for folder in of(content.name) {
                do {
                    lists[content.name, default: []].append(try open(folder))
                } catch {
                    problem = error
                    missing(folder, error)
                }
            }
        }
        if lists.isEmpty { throw problem ?? UserException(t("The folder lists are empty. Add folders to them first.")) }
        return NetServerShare(lists: lists)
    }

    /// Text for the settings of the app.
    func toJson() -> String {
        Json.object(JsonObject(NetServerFolders.contents.map(\.name).filter { !of($0).isEmpty }.map { ($0, .list(of($0).map { .text($0) })) })).written
    }

    /// Reads the text of ``toJson()``. Damaged texts and unknown names give empty lists.
    static func parse(_ json: String?) -> NetServerLists {
        guard let root = json.flatMap({ JsonText.objectOf($0) }) else { return NetServerLists() }
        var folders: [String: [String]] = [:]
        for content in NetServerFolders.contents {
            let list = root.list(content.name).compactMap(\.asText).distinct()
            if !list.isEmpty { folders[content.name] = list }
        }
        return NetServerLists(folders: folders)
    }
}

/// What a server shares.
struct NetServerShare {
    /// A folder with the subfolders of ``NetServerFolders``, nil when only lists are shared.
    let folder: StorageFolder?
    /// Folders whose content appears together in a subfolder such as "PS3ISO".
    let lists: [String: [StorageFolder]]

    init(folder: StorageFolder? = nil, lists: [String: [StorageFolder]] = [:]) {
        self.folder = folder
        self.lists = lists.filter { !$0.value.isEmpty }
    }

    /// The lists in the order of ``NetServerFolders/contents``.
    var sortedLists: [(name: String, folders: [StorageFolder])] {
        let order = NetServerFolders.contents.map(\.name)
        return lists.map { (name: $0.key, folders: $0.value) }.sortedBy { order.firstIndex(of: $0.name) ?? order.count }
    }

    /// The place for the user: the shared folder, or the names of the lists.
    var location: String { folder?.location ?? Texts.listOf(sortedLists.map(\.name)) }

    /// The path of a shared file or folder on the server, for example "/PS3ISO/game.iso". Nil when it is not shared.
    func pathOf(_ entry: StorageEntry) -> String? {
        if let folder, let path = below(folder, entry) { return path }
        for list in sortedLists { for folder in list.folders { if let path = below(folder, entry) { return "/\(list.name)\(path)" } } }
        return nil
    }

    private func below(_ folder: StorageFolder, _ entry: StorageEntry) -> String? {
        let root = folder.identity.trimEnd("/") + "/"
        let path = entry.identity
        return path.hasPrefixIgnoreCase(root) ? String(path.dropFirst(root.count - 1)) : nil
    }
}
