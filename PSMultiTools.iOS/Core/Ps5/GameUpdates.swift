import Foundation

/// Where a package of the list is on its way to this device.
enum UpdateState: Int, CaseIterable {
    case waiting
    case loading
    case loaded
    case failed

    var text: String {
        switch self {
        case .waiting: t("Not downloaded")
        case .loading: t("Downloading")
        case .loaded: t("Downloaded")
        case .failed: t("Failed")
        }
    }
}

/// The columns of the list with the packages.
enum UpdateColumn: CaseIterable, Hashable {
    case file
    case title
    case size
    case state
    case merge
}

/// A package of the list: found on the site, or in the download folder already.
final class UpdateItem {
    /// Stays the same while the item changes.
    let id: Int
    let fileName: String
    let titleId: String
    /// Nil for files that were in the folder before.
    let address: String?
    /// The file on this device.
    let file: StorageFile?
    /// The file as part of an update. Nil when its name is not the one of an update.
    let found: UpdateFile?
    /// 0 while it is not known.
    let size: Int
    let state: UpdateState
    /// True when all pieces are joined already.
    let isMerged: Bool
    /// True for a file that has to be merged with others.
    let isPiece: Bool
    let update: UpdatePackage?

    init(id: Int, fileName: String, titleId: String, address: String?, file: StorageFile? = nil, found: UpdateFile? = nil, size: Int = 0, state: UpdateState = .waiting,
         isMerged: Bool = false, isPiece: Bool? = nil) {
        self.id = id
        self.fileName = fileName
        self.titleId = titleId
        self.address = address
        self.file = file ?? found?.file
        self.found = found
        self.size = size
        self.state = state
        self.isMerged = isMerged
        update = UpdatePackage.parse(fileName)
        self.isPiece = isPiece ?? (update?.part.isEmpty == false)
    }

    var canLoad: Bool { address != nil && (state == .waiting || state == .failed) }

    var sizeText: String { size > 0 ? ByteSize.format(size) : "" }

    var mergeText: String { isMerged ? t("Merged") : isPiece ? t("Not merged") : "" }

    /// True for the last part of an update. Its server is known for certificates that the system does not trust.
    var mayHaveCertificateProblem: Bool { update?.isSource == true }

    /// The same item with other values.
    func with(file: StorageFile? = nil, found: UpdateFile? = nil, size: Int? = nil, state: UpdateState? = nil, isMerged: Bool? = nil, isPiece: Bool? = nil) -> UpdateItem {
        UpdateItem(id: id, fileName: fileName, titleId: titleId, address: address, file: file ?? self.file, found: found ?? self.found, size: size ?? self.size,
                   state: state ?? self.state, isMerged: isMerged ?? self.isMerged, isPiece: isPiece ?? self.isPiece)
    }
}

/// What the page of the game updates shows.
struct UpdatesState {
    /// Data of the title from the site.
    var title: UpdateTitle?
    /// The page for the web view.
    var page: String?
    var items: [UpdateItem] = []
    /// What happened last, shown below the site.
    var message = t("Click a download button on the page. Its package appears in the Downloads list.")
    var column = UpdateColumn.file
    var isDescending = false

    /// Name of the tab with the list.
    var downloadsLabel: String {
        let count = items.filter(\.canLoad).count
        return count > 0 ? t(count, "Downloads ({0} new)", "Downloads ({0} new)", count) : t("Downloads")
    }
}

/// Finds official game updates on prosperopatches.com, keeps the list of their packages and prepares them for the merger.
final class GameUpdates: @unchecked Sendable {
    private static let maxParam = 32 << 20
    private static let webAddress = Pattern("https?://[^\\s\"'<>]+", ignoreCase: true)
    private let lastId = Atomic(0)
    let state = StateValue(UpdatesState())

    /// Looks for the updates of a title. The found page is in ``UpdatesState/page``.
    @discardableResult
    func search(_ text: String, _ operation: Operation) throws -> UpdateTitle {
        let id = text.trim().uppercased()
        if !UpdateBlocker.isTitleId(id) { throw UserException(t("Enter a title ID with four letters and five digits, for example PPSA01650.")) }
        change { $0.title = nil }
        let found: UpdateTitle?
        do {
            found = try UpdateSite.find(id, operation: operation)
        } catch let error as IOException {
            try operation.throwIfCancelled()
            throw UserException(t("The site does not answer. {0}", describe(error)), cause: error)
        }
        guard let found else { throw UserException(t("The site does not know {0}. Only PS5 titles are listed there.", id)) }
        change {
            $0.title = found
            $0.page = UpdateSite.pageOf(id)
        }
        return found
    }

    /// The title ID of a game folder or package on this device, for ``search(_:_:)``.
    /// - Parameter folder: The folder of a package, when it is known. A split package needs its other parts.
    func titleIdOf(_ source: StorageEntry, folder: StorageFolder? = nil) throws -> String {
        var id: String?
        quietly {
            if let game = source as? StorageFolder {
                id = try game.fileAt("sce_sys/param.json").map { try Ps5ParamInfo.parse($0.readAll(maxSize: Self.maxParam).text()).titleId }
            } else if let file = source as? StorageFile {
                id = try use(Ps5Package.open(file, folder: folder)) { $0.titleId }
            }
        }
        guard let id, UpdateBlocker.isTitleId(id) else { throw UserException(t("{0} has no PS5 title ID.", source.name)) }
        return id
    }

    /// Page for the web browser: the one of the title that the user has typed, or the start page.
    func browserPage(_ text: String) -> String {
        let id = text.trim().uppercased()
        return UpdateBlocker.isTitleId(id) ? UpdateSite.pageOf(id) : UpdateSite.address
    }

    /// Takes over a package address from the web view, the clipboard or another app. Returns its item, or nil when the address leads to no package.
    @discardableResult
    func addAddress(_ address: String) -> UpdateItem? {
        guard let name = UpdateSite.packageName(address) else { return nil }
        var added: UpdateItem?
        change { state in
            if let known = state.items.first(where: { $0.fileName.equalsIgnoreCase(name) }) {
                state.message = t("{0} is already in the list.", name)
                added = known
                return
            }
            let titleId = UpdatePackage.parse(name)?.titleId ?? state.title?.titleId ?? ""
            let item = UpdateItem(id: nextId(), fileName: name, titleId: titleId, address: address.trim())
            Self.insert(&state, item)
            state.message = t("{0} is in the Downloads list now.", name)
            added = item
        }
        return added
    }

    /// Adds all package addresses of a text. Fails with a message for the user when it has none.
    @discardableResult
    func addText(_ text: String) throws -> [UpdateItem] {
        let added = Self.webAddress.findAll(text).compactMap { addAddress($0.value.trimEnd(".,;:)]")) }
        if added.isEmpty { throw UserException(t("The text contains no address of a .pkg file.")) }
        return added
    }

    /// The packages that a button for all downloads has to load: the chosen ones, or all new ones when nothing is chosen.
    func toLoad(_ chosen: some Collection<Int>) throws -> [UpdateItem] {
        let items = state.value.items.filter { (chosen.isEmpty || chosen.contains($0.id)) && $0.canLoad }
        if items.isEmpty { throw loadedAlready() }
        return items
    }

    private func loadedAlready() -> UserException { UserException(t("The selected packages are already downloaded.")) }

    /// Question before a package is loaded from a server with an unknown certificate.
    func certificateQuestion(_ item: UpdateItem, _ server: String) -> String {
        t(
            "{0} comes from {1}. The system cannot check who runs this server, so the file could be changed on its way. This is a known problem of the server for the last part of an update.",
            item.fileName, server
        )
    }

    /// Loads a package and keeps track of its state.
    /// - Parameters:
    ///   - folder: The download folder.
    ///   - download: Loads the file of an address into the folder under a name.
    @discardableResult
    func load(_ id: Int, _ folder: StorageFolder, _ download: (_ address: String, _ name: String) throws -> StorageFile) throws -> StorageFile {
        guard let item = find(id), item.canLoad, let address = item.address else { throw loadedAlready() }
        change(id) { $0.with(state: .loading) }
        do {
            let file = try download(address, item.fileName)
            let found = item.update.map { UpdateFile(update: $0, file: file, folder: folder) }
            let size = file.size
            let isPiece = found?.isPiece
            change(id) { $0.with(file: file, found: found, size: size, state: .loaded, isPiece: isPiece) }
            return file
        } catch {
            change(id) { $0.with(state: error is CancellationException ? .waiting : .failed) }
            throw error
        }
    }

    /// Notes the size that the server tells, so it is known before the download.
    func setSize(_ id: Int, _ size: Int) { change(id) { $0.size == 0 ? $0.with(size: size) : $0 } }

    /// Lists the update packages of the download folder and looks which updates are merged.
    func scan(_ folder: StorageFolder, _ operation: Operation) throws {
        let files = try UpdatePackage.find(folder, operation).map { (found: $0, place: $0.file.identity, size: $0.file.size, isPiece: $0.isPiece) }
        let merged = Set(files.filter { $0.found.update.isMerged }.map { $0.found.update.set.lowercased() })
        let places = Set(files.map { $0.place })
        change { state in
            // Files that were deleted with another app leave the list, new ones come in.
            state.items.removeAll { item in item.state == .loaded && item.found.map { !places.contains($0.file.identity) } == true }
            for (found, place, size, isPiece) in files {
                let name = found.file.name
                let index = state.items.firstIndex { $0.file?.identity == place }
                    ?? state.items.firstIndex { $0.file == nil && $0.state != .loading && $0.fileName.equalsIgnoreCase(name) }
                if let index {
                    let known = state.items[index]
                    if known.file == nil {
                        state.items[index] = known.with(file: found.file, found: found, size: size, state: .loaded, isPiece: isPiece)
                    } else {
                        state.items[index] = known.with(size: size, isPiece: isPiece)
                    }
                } else {
                    let titleId = found.update.titleId
                    Self.insert(&state, UpdateItem(id: nextId(), fileName: name, titleId: titleId, address: nil, found: found, size: size, state: .loaded, isPiece: isPiece))
                }
            }
            state.items = state.items.map { item in item.with(isMerged: item.update.map { merged.contains($0.set.lowercased()) } ?? false) }
        }
    }

    /// Sorts the list. The same column a second time turns the order around.
    func sort(_ column: UpdateColumn) {
        change { state in
            state.isDescending = column == state.column && !state.isDescending
            state.column = column
            state.items = Self.sorted(state.items, state)
        }
    }

    /// Question before an update is merged a second time, nil when it was not merged yet.
    func mergeQuestion(_ id: Int) -> String? {
        guard let item = find(id), item.isMerged, let update = item.update else { return nil }
        return t("{0} already exists.", update.mergedName)
    }

    /// All pieces of the update that a file belongs to, in the order and with the names that the merger expects.
    func pieces(_ id: Int) throws -> [StorageFile] {
        let item = find(id)
        guard let file = item?.found, file.isPiece else {
            if let item, item.isMerged { throw UserException(t("{0} is already merged.", item.fileName)) }
            throw noPart()
        }
        if state.value.items.contains(where: { $0.state == .loading && $0.update?.set == file.update.set }) {
            throw UserException(t("Wait until all parts of this update are downloaded."))
        }
        return try file.pieces()
    }

    private func noPart() -> UserException { UserException(t("Choose a downloaded part of the update, for example the last one with _sc.pkg.")) }

    /// Joins all pieces of an update to one package in a folder. Ask ``mergeQuestion(_:)`` first.
    func merge(_ id: Int, _ target: StorageFolder, _ operation: Operation) throws -> Outcome {
        guard let set = try PackageMerger.find(pieces(id)).sets.first else { throw noPart() }
        if let problem = set.problem { throw UserException(t("{0} cannot be merged. {1}", set.name, problem)) }
        let file = try PackageMerger.merge(set, target, operation)
        change { state in state.items = state.items.map { $0.update?.set.equalsIgnoreCase(set.name) == true ? $0.with(isMerged: true) : $0 } }
        return Outcome(message: t(set.parts.count, "{0} part was merged into {1}.", "{0} parts were merged into {1}.", set.parts.count, set.outputName), files: [file])
    }

    /// Question before ``delete(_:)``, nil when none of the items has a file on this device.
    func deleteQuestion(_ ids: some Collection<Int>) -> String? {
        let files = state.value.items.filter { ids.contains($0.id) }.compactMap(\.file)
        switch files.count {
        case 0: return nil
        case 1: return t("This deletes {0} from this device.", files[0].location)
        default: return t(files.count, "This deletes {0} file from this device.", "This deletes {0} files from this device.", files.count)
        }
    }

    /// Takes items out of the list and deletes their files. Returns the problems in words, empty when all went well.
    @discardableResult
    func delete(_ ids: some Collection<Int>) -> [String] {
        var problems: [String] = []
        for item in state.value.items where ids.contains(item.id) {
            if item.state == .loading {
                problems.append(t("{0} is being downloaded. Cancel it on the Activity page first.", item.fileName))
                continue
            }
            do {
                try item.file?.delete()
                change { $0.items.removeAll { $0.id == item.id } }
            } catch {
                problems.append(t("{0} could not be deleted. {1}", item.fileName, describe(error)))
            }
        }
        return problems
    }

    private func find(_ id: Int) -> UpdateItem? { state.value.items.first { $0.id == id } }

    private func change(_ block: (inout UpdatesState) -> Void) {
        state.update {
            var state = $0
            block(&state)
            return state
        }
    }

    private func change(_ id: Int, _ block: (UpdateItem) -> UpdateItem) { change { state in state.items = state.items.map { $0.id == id ? block($0) : $0 } } }

    /// Puts an item to its place. The others stay where they are, also when their state has changed since they were sorted.
    private static func insert(_ state: inout UpdatesState, _ item: UpdateItem) {
        state.items.insert(item, at: sorted(state.items + [item], state).firstIndex { $0 === item } ?? state.items.count)
    }

    /// Items with the same value are in the order of their names.
    private static func sorted(_ items: [UpdateItem], _ state: UpdatesState) -> [UpdateItem] {
        let byName = items.sortedBy { $0.fileName.lowercased() }
        func by<K: Comparable>(_ key: (UpdateItem) -> K) -> [UpdateItem] {
            // Two turns keep the names in their order.
            state.isDescending ? byName.reversed().sortedBy(key).reversed() : byName.sortedBy(key)
        }
        switch state.column {
        case .file: return state.isDescending ? byName.reversed() : byName
        case .title: return by(\.titleId)
        case .size: return by(\.size)
        case .state: return by(\.state.rawValue)
        case .merge: return by(\.mergeText)
        }
    }

    private func nextId() -> Int { lastId.add(1) }
}
