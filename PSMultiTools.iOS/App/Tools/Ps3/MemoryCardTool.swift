import SwiftUI

/// Opens, creates and changes images of PS2 memory cards.
@MainActor @Observable
final class MemoryCardTool: Tool {
    /// An image that was open before.
    struct Recent: Codable, Equatable, Identifiable {
        let address: String
        let name: String
        let place: String

        var id: String { address }
    }

    /// The inputs for a new image.
    @MainActor @Observable
    final class NewImage: Identifiable {
        private(set) var kind = CardKind.pcsx2
        var megabytes = CardKind.pcsx2.sizes[0]
        var name = t("Memory card")

        func choose(_ value: CardKind) {
            kind = value
            if !value.sizes.contains(megabytes) { megabytes = value.sizes[0] }
        }
    }

    private static let recentKey = "cards.recent"
    private static let mostRecent = 6

    /// Keeps each change until it is complete in the image, also when the app ends in the middle. So this folder has to stay.
    @ObservationIgnored private let changes = DiskFolder(AppFolders.support.appendingPathComponent("cards").path)

    private(set) var card: ImageCard?

    /// The open folder of the card.
    private(set) var folder: CardFolder?

    /// Paths of the selected entries.
    private(set) var selection: Set<String> = []
    private(set) var isReading = false
    private(set) var recent = (try? JSONDecoder().decode([Recent].self, from: Data((AppHost.shared.settings.value(recentKey) ?? "").utf8))) ?? []

    /// The inputs of the window for a new image, nil while it is closed.
    var draft: NewImage?
    /// The inputs that the user has confirmed. The work begins when the window is gone.
    @ObservationIgnored private var confirmed: NewImage?

    /// The entry at the upper edge of the list, nil at its start. So the list stands at the same place after the user has folded or turned the device.
    @ObservationIgnored private(set) var place: String?
    /// The places in the folders above.
    @ObservationIgnored private var places: [String: String] = [:]

    override var page: AnyView { AnyView(MemoryCardPage(tool: self)) }

    /// The selected entries that still exist.
    private var selected: [CardEntry] { (folder?.entries ?? []).filter { selection.contains($0.path) } }

    override func open(_ files: [StorageEntry]) {
        if isFree(), let file = files.onlyFiles.first { launch { await self.openImage(file) } }
    }

    func chooseImage() {
        launch { if let file = await AppHost.shared.pickers.file() { await self.openImage(file) } }
    }

    func openRecent(_ image: Recent) {
        launch {
            guard let file = await self.load(t("Reading the memory card"), work: { _ in try CardAddress.open(image.address, image.name) }) else { return }
            await self.openImage(file)
        }
    }

    private func openImage(_ file: StorageFile) async {
        let changes = changes
        let content = await load(t("Reading the memory card")) { operation in
            let card = try ImageCard.open(file, changes)
            return (card, try CardJobs.read(card, "", operation: operation))
        }
        if let (card, folder) = content { show(card, folder) }
    }

    private func show(_ card: ImageCard, _ content: CardFolder) {
        self.card = card
        folder = content
        selection = []
        place = nil
        places = [:]
        remember(card)
    }

    func close() {
        card = nil
        folder = nil
        selection = []
        clearResult()
    }

    // MARK: The images that were open before

    private func save(_ images: [Recent]) {
        recent = images
        AppHost.shared.settings.setValue(Self.recentKey, images.isEmpty ? nil : (try? JSONEncoder().encode(images)).map { String(decoding: $0, as: UTF8.self) })
    }

    private func remember(_ card: ImageCard) {
        let file = card.file
        Task {
            guard let address = await inBackground({ CardAddress.of(file) }) else { return }
            let image = Recent(address: address, name: file.name, place: file.location)
            // iOS can give the same file another address each time, so only the places can be compared.
            save(Array(([image] + recent.filter { $0.place != image.place }).prefix(Self.mostRecent)))
        }
    }

    func forget(_ image: Recent) { save(recent.filter { $0 != image }) }

    // MARK: Folders and selection

    func openFolder(_ path: String) {
        guard let card, let old = folder?.path, !isBusy, !isReading else { return }
        launch {
            guard let content = await self.read(card, path) else { return }
            self.places[old] = self.place
            // On the way back the list stands where it was. In a folder that was just opened it starts at the top.
            self.place = self.places.removeValue(forKey: content.path).flatMap { old.hasPrefix(content.path) ? $0 : nil }
            self.folder = content
            self.selection = []
        }
    }

    func openParent() {
        if let folder { openFolder(CardPath.parent(folder.path)) }
    }

    /// Remembers where the list of a folder stands. At its start the space of the card stands above the entries, so there is nothing to remember.
    func keep(_ entry: String?, _ list: CardFolder) {
        // The list of the folder before can still report its end.
        if list.path == folder?.path { place = list.entries.prefix(2).contains { $0.path == entry } ? nil : entry }
    }

    func readAgain() async {
        if isBusy || isReading { return }
        clearResult()
        await reload()
    }

    private func reload() async {
        guard let card, let content = await read(card, folder?.path ?? "") else { return }
        folder = content
        selection.formIntersection(content.entries.map(\.path))
    }

    private func read(_ card: ImageCard, _ path: String) async -> CardFolder? {
        isReading = true
        defer { isReading = false }
        do {
            return try await inBackgroundThrowing { try CardJobs.read(card, path) }
        } catch {
            // The reason why a job has failed is more useful than the errors that follow from it.
            if result == nil { showError(error) }
            return nil
        }
    }

    func toggle(_ entry: CardEntry) { selection.formSymmetricDifference([entry.path]) }

    func selectAll() {
        let all = Set((folder?.entries ?? []).map(\.path))
        selection = selection.isSuperset(of: all) ? [] : all
    }

    func selectNone() { selection = [] }

    // MARK: Jobs

    /// Runs a job with the open card. The page shows the new content afterwards, also when the job has failed in the middle.
    private func run(_ title: String, _ kind: JobKind, _ work: @escaping (ImageCard, Operation) throws -> ToolResult?) async {
        guard let card, !isBusy, !isReading else { return }
        // A result without a message comes from a question that the user has cancelled. Then the selection stays.
        if let done = await perform(title, kind: kind, work: { try work(card, $0) }), !done.isEmpty { selection = [] }
        await reload()
    }

    func addFiles() {
        launch { await self.add(await AppHost.shared.pickers.files()) }
    }

    func addFolder() {
        launch { if let folder = await AppHost.shared.pickers.folder() { await self.add([folder]) } }
    }

    /// Copies files and folders of the device into the open folder of the card.
    func add(_ sources: [StorageEntry]) async {
        guard let folder, !sources.isEmpty, isFree() else { return }
        let names = folder.find(sources.map(\.name))
        if !names.isEmpty, await !AppHost.shared.dialogs.confirm(t("Replace files on the memory card?"), CardJobs.replaceQuestion(names, nil), t("Replace")) { return }
        await run(t("Adding files"), .work) { ToolResult(try CardJobs.add($0, sources, folder.path, $1)) }
    }

    /// Copies entries to the device. Nil stands for the selected ones.
    func extract(_ entries: [CardEntry]? = nil) {
        let entries = entries ?? selected, output = AppHost.shared.output, dialogs = AppHost.shared.dialogs
        launch {
            await self.run(t("Extracting files"), .work) { card, operation in
                let images = try Self.images(output)
                let usual = FileNames.clean(FileNames.stem(card.name))
                guard let name = try Self.folderFor(entries, images, usual, dialogs, operation) else { return nil }
                return ToolResult(try images.fill(name) { try CardJobs.extract(card, entries, $0, operation) })
            }
        }
    }

    /// Name of the folder for entries: the usual one, or a new one when some of them were extracted before and the user keeps both. Nil when the user cancels.
    private nonisolated static func folderFor(_ entries: [CardEntry], _ images: StorageFolder, _ name: String, _ dialogs: Dialogs, _ operation: Operation) throws -> String? {
        guard let folder = try images.find(name) as? StorageFolder else { return name }
        let existing = try CardJobs.existing(entries, folder)
        if existing.isEmpty { return name }
        let count = existing.count, place = folder.location
        let several = t(count, "{0} of these names is already in {1}.", "{0} of these names are already in {1}.", count, place)
        let text = count == 1 ? t("{0} is already in {1}.", existing[0], place) : several
        let other = try images.uniqueName(name, isFolder: true)
        return switch try dialogs.ask(operation, { await $0.askToReplace(t("Replace files?"), text, free: other) }) {
        case .replace: name
        case .keepBoth: other
        case nil: nil
        }
    }

    /// Deletes entries from the card. Nil stands for the selected ones.
    func delete(_ entries: [CardEntry]? = nil) {
        let entries = entries ?? selected
        launch {
            let question = CardJobs.deleteQuestion(entries)
            guard await AppHost.shared.dialogs.confirm(t("Delete from the memory card?"), question, t("Delete"), isDangerous: true) else { return }
            await self.run(t("Deleting"), .short) { ToolResult(try CardJobs.delete($0, entries, $1)) }
        }
    }

    func createFolder() {
        guard let folder else { return }
        launch {
            let help = t("Name of the folder. Saved games use names such as BASLUS-20062.")
            let name = await AppHost.shared.dialogs.prompt(t("New folder"), t("Name"), action: t("Create folder"), text: help, isCode: true) { folder.problem($0.trim()) }
            guard let name = name?.trim() else { return }
            await self.run(t("Creating the folder"), .short) { ToolResult(try CardJobs.createFolder($0, folder.path, name, $1)) }
        }
    }

    func format() {
        guard let card else { return }
        launch {
            let question = CardJobs.formatQuestion(card)
            guard await AppHost.shared.dialogs.confirm(t("Format the memory card?"), question, t("Format card"), isDangerous: true) else { return }
            await self.run(t("Formatting the memory card"), .short) { ToolResult(try CardJobs.format($0, $1)) }
        }
    }

    /// Saves a copy for one of the programs. The PS3 only takes 8 MB.
    func saveImage() {
        guard let megabytes = folder.map({ $0.info.size >> 20 }) else { return }
        let fitting = CardKind.allCases.filter { $0.sizes.contains(megabytes) }
        let choices = (fitting.isEmpty ? [CardKind.pcsx2, .openPs2Loader] : fitting).map { DialogChoice(value: $0, title: $0.label) }
        launch { if let kind = await AppHost.shared.dialogs.choose(t("Save card as image"), choices) { await self.saveImage(for: kind) } }
    }

    func saveImage(for kind: CardKind) async {
        let output = AppHost.shared.output, dialogs = AppHost.shared.dialogs
        await run(t("Saving the memory card"), .work) { card, operation in
            let folder = try Self.images(output)
            let name = FileNames.stem(card.name) + kind.extension
            // The open card must not replace itself.
            let free: String? = try name == card.name ? folder.uniqueName(name) : dialogs.ask(operation) { await $0.nameFor(folder, name) }
            return try free.map { ToolResult(try CardJobs.saveImage(card, folder, $0, operation)) }
        }
    }

    func share() {
        if let card { FileActions.share([card.file]) }
    }

    func showDetails() {
        guard let card, let folder else { return }
        launch { await AppHost.shared.dialogs.message(card.name, ([card.file.location] + folder.facts).joined(separator: "\n")) }
    }

    // MARK: New images

    func startDraft() { draft = NewImage() }

    /// Closes the window for a new image. ``createConfirmed()`` goes on when it is gone, because the work can have a question of its own.
    func confirmDraft() {
        confirmed = draft
        draft = nil
    }

    func createConfirmed() {
        guard let image = confirmed else { return }
        confirmed = nil
        let megabytes = image.megabytes, ending = image.kind.extension, changes = changes, output = AppHost.shared.output, dialogs = AppHost.shared.dialogs
        let name = FileNames.clean(image.name, fallback: t("Memory card")).removeSuffix(ending) + ending
        launch {
            let new = Atomic<(ImageCard, CardFolder)?>(nil)
            let end = await self.perform(t("Creating {0}", name), kind: .short) { operation in
                let folder = try Self.images(output)
                guard let free = try dialogs.ask(operation, { await $0.nameFor(folder, name) }) else { return nil }
                let card = try ImageCard.create(folder, free, megabytes, changes, operation)
                new.value = (card, try CardJobs.read(card, "", operation: operation))
                return ToolResult(t("{0} was saved.", card.name), files: [card.file])
            }
            if end != nil, let (card, content) = new.value { self.show(card, content) }
        }
    }

    private nonisolated static func images(_ output: OutputFolder) throws -> StorageFolder { try output.open().folder("Memory cards") }
}

/// The address of an image for the next start of the app.
private enum CardAddress {
    /// iOS moves the folder of the app with each update. So for the files in it only the part below the folder counts.
    private static let own = "app:"

    /// Nil when iOS only lends the file to the app.
    static func of(_ file: StorageFile) -> String? {
        let url: URL
        switch file {
        case let file as PickedFile: url = file.url
        case let file as DiskFile: url = URL(fileURLWithPath: file.path)
        default: return nil
        }
        let path = AppFolders.clean(url.path), documents = AppFolders.clean(AppFolders.documents.path) + "/"
        if path.hasPrefix(documents) { return own + path.dropFirst(documents.count) }
        return AppFolders.isOwn(url) ? nil : try? Bookmarks.save(url)
    }

    static func open(_ address: String, _ name: String) throws -> StorageFile {
        do {
            if address.hasPrefix(own) { return try PickedFiles.file(AppFolders.documents.appendingPathComponent(String(address.dropFirst(own.count)))) }
            var isOld = false
            return try PickedFiles.file(URL(resolvingBookmarkData: Data(base64Encoded: address) ?? Data(), bookmarkDataIsStale: &isOld))
        } catch {
            throw UserException(t("{0} does not exist anymore.", name), cause: error)
        }
    }
}
