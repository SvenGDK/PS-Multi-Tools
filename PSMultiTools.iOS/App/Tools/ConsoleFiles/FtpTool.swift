import QuickLook
import SwiftUI

/// A file manager for the FTP server of a console. The list has its own connection, so the user can go on during a transfer.
@MainActor @Observable
final class FtpTool: Tool {
    /// The connection of the list.
    final class Session {
        let console: ConsoleId
        let address: FtpAddress
        let ftp: ConsoleFtp
        /// False for servers that do not tell the permissions of files.
        let offersRights: Bool
        let favorites: FtpFavorites

        @MainActor
        fileprivate init(_ console: ConsoleId, _ address: FtpAddress, _ ftp: ConsoleFtp, offersRights: Bool) {
            self.console = console
            self.address = address
            self.ftp = ftp
            self.offersRights = offersRights
            favorites = FtpFavorites(console)
        }
    }

    /// A copy that waits for its turn.
    struct Transfer: Identifiable {
        let id = UUID()
        let isUpload: Bool
        /// The files and folders in it.
        let names: String
        fileprivate let address: FtpAddress
        fileprivate let onEnd: @MainActor () -> Void
        fileprivate let work: (ConsoleFtp, Operation) throws -> ToolResult

        /// Title of the running job.
        fileprivate var title: String { isUpload ? t("Uploading {0}", names) : t("Downloading {0}", names) }
    }

    /// A text file of the console in the editor.
    final class OpenText: Identifiable {
        let entry: FtpEntry
        fileprivate var format: TextFormat
        let document: TextDocument

        fileprivate init(_ entry: FtpEntry, _ format: TextFormat, _ document: TextDocument) {
            self.entry = entry
            self.format = format
            self.document = document
        }
    }

    /// Something went wrong.
    struct Problem {
        let text: String
        /// The folder that the console did not show.
        var folder: String?
    }

    private enum Answer { case replace, merge, skip, keepBoth }

    /// A question to the console.
    private final class Question {
        /// The folder that the answer opens.
        let folder: String?
        let operation = Operation()

        init(_ folder: String?) { self.folder = folder }
    }

    private nonisolated static let lastFolder = "ftp.folder."
    private nonisolated static let lastCommand = "ftp.command"
    private nonisolated static let backups = "Backups"
    private nonisolated static let mostText = 1 << 20
    /// The app asks before it loads larger files only to open them.
    private nonisolated static let large = 200 << 20

    /// Files that are no text for sure. The page offers no editor for them.
    private nonisolated static let binary: Set<String> = [
        ".pkg", ".png", ".jpg", ".jpeg", ".gif", ".webp", ".dds", ".jxr", ".mp4", ".webm", ".mp3", ".at3", ".at9", ".wav", ".pam", ".pamf", ".zip", ".7z", ".rar", ".tar", ".gz", ".elf", ".bin", ".self",
        ".sprx", ".prx", ".rpl", ".dat", ".db", ".sfo", ".sfb", ".edat", ".sdat", ".rap", ".rif", ".iso", ".cso", ".pup", ".ucp", ".trp", ".ttf", ".otf", ".exe", ".dll", ".jar", ".gnf", ".p3t",
    ]

    /// Commands that would get the connection out of step.
    private nonisolated static let ownCommands: Set<String> = [
        "USER", "PASS", "PORT", "EPRT", "PASV", "EPSV", "LIST", "MLSD", "NLST", "RETR", "STOR", "STOU", "APPE", "REST", "ABOR", "REIN", "QUIT", "TYPE", "MODE", "STRU", "AUTH", "PROT",
    ]

    let console = ConsoleState(.ps5, .ps4, .ps3, port: .ftp)
    let folder = FtpFolder()

    /// Transfers run one after the other.
    private(set) var waiting: [Transfer] = []
    private(set) var isTransferring = false
    /// Jobs next to a transfer, for example deleting.
    private(set) var sideJobs: [Job] = []
    private(set) var session: Session?

    /// The answer that the page waits for. Another folder ends it.
    private var reading: Question?
    private var changes = 0
    /// The user has pulled down the list. It shows the progress itself then.
    private(set) var isPulled = false

    /// What went wrong with the list or a change.
    var problem: Problem?
    /// The entry whose details are open.
    var details: FtpEntry?
    /// A file that iOS shows in its own viewer.
    var preview: URL?
    private(set) var editor: OpenText?

    /// Keeps the changes in the editor, because iOS can end an app in the background at any time.
    @ObservationIgnored private let drafts: DraftStore
    /// Changes from before the end of the app. The editor opens them with the next connection to their console.
    private(set) var draft: EditorDraft?

    override init(_ info: ToolInfo) {
        drafts = DraftStore(info.id)
        super.init(info)
        launch { [self] in draft = drafts.read() }
    }

    override var page: AnyView { AnyView(FtpPage(tool: self)) }

    override func onHidden() { keepDraft() }

    var isReading: Bool { reading != nil || changes > 0 }

    /// What the page waits for, in words. Nil when there is nothing that the user can stop.
    var readingText: String? { reading.map { $0.folder.map { t("Reading {0}", $0) } ?? t("Waiting") } }

    // MARK: The connection and the list

    func connect() {
        guard !isReading, let address = console.require()?.ftp else { return }
        problem = nil
        let target = console.console
        let last = AppHost.shared.settings.value(Self.lastFolder + target.rawValue) ?? "/"
        launch { [self] in
            changes += 1
            let isAllowed = await NetworkPermission.isAllowed()
            changes -= 1
            if !isAllowed {
                problem = Problem(text: describe(LocalNetworkException()))
                return
            }
            let made = Atomic<ConsoleFtp?>(nil)
            let found = await read { operation in
                let ftp = try ConsoleFtp.connectToAny(address, operation)
                made.value = ftp
                let offersRights = try ftp.list("/", operation, withRights: true).contains { $0.mode != nil }
                let (path, entries) = try Self.firstFolder(ftp, last, operation)
                return (offersRights, path, entries)
            }
            guard let ftp = made.value else { return }
            guard let (offersRights, path, entries) = found else {
                DispatchQueue.global().async { ftp.close() }
                return
            }
            var used = address
            used.port = ftp.port
            session = Session(target, used, ftp, offersRights: offersRights)
            folder.show(path, folder.sorting.sort(entries), [])
            if let draft, draft.address == target.rawValue { openDraft(draft) }
        }
    }

    /// The folder of the last visit, or the next one above it that still exists.
    private nonisolated static func firstFolder(_ ftp: ConsoleFtp, _ last: String, _ operation: Operation) throws -> (String, [FtpEntry]) {
        var path = RemotePath.clean(last)
        while path != "/" {
            do {
                return (path, try ftp.list(path, operation))
            } catch let error as UserException {
                if try !ftp.isAlive(operation) { throw error }
            }
            path = RemotePath.folderOf(path)
        }
        return (path, try ftp.list(path, operation))
    }

    /// Ends the connection of the list. Transfers go on.
    func disconnect() {
        guard let old = session else { return }
        stopReading()
        session = nil
        details = nil
        problem = nil
        folder.endSelection()
        let ftp = old.ftp
        DispatchQueue.global().async { ftp.close() }
    }

    func stopReading() {
        guard let old = reading else { return }
        reading = nil
        let operation = old.operation
        DispatchQueue.global().async { operation.cancel() }
    }

    /// Asks the console something next to the jobs. The newest question counts. Nil when it has failed or another one came.
    private func read<T>(_ folder: String? = nil, _ work: @escaping (Operation) throws -> T) async -> T? {
        stopReading()
        let question = Question(folder)
        reading = question
        defer { if reading === question { reading = nil } }
        do {
            let value = try await inBackgroundThrowing { try work(question.operation) }
            return reading === question ? value : nil
        } catch is CancellationException {
            return nil
        } catch {
            if reading === question { fail(error, folder) }
            return nil
        }
    }

    /// Shows an error that belongs to no job. The log file gets it, too.
    private func fail(_ error: Error, _ folder: String? = nil) {
        let message = describe(error)
        if let error = error as? UserException { AppLog.info(info.id, message, error.cause) } else { AppLog.error(info.id, message, error) }
        problem = Problem(text: message, folder: folder)
    }

    func go(_ path: String) {
        problem = nil
        launch { [self] in await show(path) }
    }

    func goUp() { go(RemotePath.folderOf(folder.path)) }

    func refresh() { go(folder.path) }

    /// Reads the folder again after the user has pulled down the list, and waits for the end.
    func pull() async {
        isPulled = true
        problem = nil
        await show(folder.path)
        isPulled = false
    }

    private func show(_ path: String, _ changed: Set<ExactPath> = []) async {
        guard let session else { return }
        let ftp = session.ftp, sorting = folder.sorting
        guard let entries = await read(path, { sorting.sort(try ftp.list(path, $0)) }), self.session === session else { return }
        // The user can have chosen another order in the meantime.
        folder.show(path, folder.sorting == sorting ? entries : folder.sorting.sort(entries), changed)
        updateDetails(entries)
        AppHost.shared.settings.setValue(Self.lastFolder + session.console.rawValue, path)
    }

    /// Most lists come without permissions. The known ones stay until the app has asked for them again, because a command can have changed them.
    private func updateDetails(_ entries: [FtpEntry]) {
        guard let open = details else { return }
        guard let entry = entries.first(where: { $0.key == open.key }), entry.mode == nil else {
            details = entries.first { $0.key == open.key }
            return
        }
        var known = entry
        (known.mode, known.owner) = (open.mode, open.owner)
        details = known
        launch { [self] in await loadRights(entry) }
    }

    /// Opens a folder, or shows what can be done with a file.
    func tap(_ entry: FtpEntry) { if entry.isLink { follow(entry) } else if entry.isFolder { go(entry.path) } else { details = entry } }

    private func follow(_ link: FtpEntry) {
        guard let ftp = session?.ftp else { return }
        problem = nil
        launch { [self] in
            guard let isFolder = await read(nil, { try FtpTransfers.isFolder(ftp, link, $0) }) else { return }
            if isFolder { await show(link.path) } else { details = link }
        }
    }

    /// Some servers list no permissions. The app asks for them when somebody wants to see them.
    func loadRights(_ entry: FtpEntry) async {
        guard let session, entry.mode == nil, session.offersRights else { return }
        let ftp = session.ftp
        let full = await inBackground { Self.withRights(ftp, entry, Operation()) }
        if let full, details?.key == entry.key { details = full }
    }

    private nonisolated static func withRights(_ ftp: ConsoleFtp, _ entry: FtpEntry, _ operation: Operation) -> FtpEntry? {
        (try? ftp.list(RemotePath.folderOf(entry.path), operation, withRights: true))?.first { $0.key == entry.key }
    }

    // MARK: Small changes over the connection of the list

    /// Runs a change and reads the folder again. Nothing ends it, because half a change is worse than a short wait.
    @discardableResult
    private func change(_ changed: Set<ExactPath>, _ work: @escaping (ConsoleFtp, Operation) throws -> Void) async -> Bool {
        guard let session else { return false }
        let path = folder.path, ftp = session.ftp
        problem = nil
        changes += 1
        var isDone = false
        do {
            try await inBackgroundThrowing { try work(ftp, Operation()) }
            isDone = true
        } catch {
            fail(error)
        }
        changes -= 1
        // The console may have done a part of several changes.
        if self.session === session && ExactPath(folder.path) == ExactPath(path) { await show(path, isDone ? changed : []) }
        return isDone
    }

    private func checkName(_ name: String, own: String? = nil) -> String? {
        if name.isEmpty { return t("Enter a name.") }
        if name == "." || name == ".." { return t("This name is reserved.") }
        if name.unicodeScalars.contains(where: { ["/", "\r", "\n", "\0"].contains($0) }) { return t("The name cannot contain a slash.") }
        if own.map({ ExactPath($0) == ExactPath(name) }) != true && folder.has(name) { return t("{0} already exists.", name) }
        return nil
    }

    func addFolder() {
        let parent = folder.path
        launch { [self] in
            let text = t("Name of the new folder in {0}", parent)
            guard let name = await AppHost.shared.dialogs.prompt(t("New folder"), t("Name"), action: t("Create"), text: text, isCode: true, check: { self.checkName($0.trim()) })?.trim() else { return }
            let path = RemotePath.combine(parent, name)
            await change([ExactPath(path)]) { try $0.createFolder(path, $1) }
        }
    }

    func rename(_ entry: FtpEntry) {
        launch { [self] in
            // An unchanged name stays as it is, also when it begins or ends with a space. A typed one loses these spaces, because keyboards add them.
            let isSame = { (text: String) in ExactPath(text) == ExactPath(entry.name) }
            let check = { (text: String) in isSame(text) ? nil : self.checkName(text.trim(), own: entry.name) }
            guard let typed = await AppHost.shared.dialogs.prompt(t("Rename"), t("New name"), value: entry.name, action: t("Rename"), text: t("New name of {0}", entry.name), isCode: true, check: check) else { return }
            let name = typed.trim()
            if isSame(typed) || isSame(name) { return }
            folder.endSelection()
            details = nil
            let path = RemotePath.combine(RemotePath.folderOf(entry.path), name)
            await change([ExactPath(path)]) { ftp, operation in
                // The console can have made a file with this name in the meantime. Renaming would replace it.
                if try !name.equalsIgnoreCase(entry.name) && ftp.exists(path, operation) { throw UserException(t("{0} already exists.", name)) }
                try ftp.rename(entry.path, path, operation)
            }
        }
    }

    func changeRights(_ entries: [FtpEntry]) {
        guard let ftp = session?.ftp, let first = entries.first else { return }
        launch { [self] in
            var present = first.mode
            if present == nil {
                guard let found = await read(nil, { Self.withRights(ftp, first, $0) ?? first }) else { return }
                present = found.mode
            }
            let digits = await AppHost.shared.dialogs.prompt(
                t("Change permissions"),
                t("Permissions"),
                value: String(present ?? 777).padStart(3, "0"),
                action: t("Change"),
                text: t("New permissions of {0} as an octal number: 777 allows everything, 755 lets only the owner write.", Texts.firstOf(entries.map(\.name))),
                isCode: true
            ) { text in
                let text = text.trim()
                return (3...4).contains(text.count) && text.allSatisfy { ("0"..."7").contains($0) } ? nil : t("Enter three or four digits from 0 to 7.")
            }
            guard let mode = digits?.trim() else { return }
            folder.endSelection()
            details = nil
            let isDone = await change(Set(entries.map(\.key))) { ftp, operation in for entry in entries { try ftp.sendCommand("SITE CHMOD \(mode) \(entry.path)", operation) } }
            if isDone { AppHost.shared.toast(Texts.titled(t("Permissions"), mode)) }
        }
    }

    func copyPath(_ entries: [FtpEntry]) {
        FileActions.copy(entries.map(\.path).joined(separator: "\n"))
        folder.endSelection()
    }

    func sendCommand() {
        launch { [self] in
            let settings = AppHost.shared.settings
            let help = t("For example \"SITE HELP\", \"FEAT\" or \"SITE CHMOD 777 /data/file\". The text is sent to the console as it is.")
            let check = { (text: String) in Self.checkCommand(text.trim()) }
            guard let command = await AppHost.shared.dialogs.prompt(t("Send FTP command"), t("Command"), value: settings.value(Self.lastCommand) ?? "", action: t("Send"), text: help, isCode: true, check: check)?.trim() else { return }
            settings.setValue(Self.lastCommand, command)
            await send(command)
        }
    }

    private nonisolated static func checkCommand(_ command: String) -> String? {
        if command.isEmpty { return t("Enter a command.") }
        return ownCommands.contains(command.substringBefore(" ").uppercased()) ? t("This command belongs to the connection. Use the buttons of the page instead.") : nil
    }

    /// System folders are read-only until the server mounts them again.
    func remount() {
        launch { [self] in
            let text = t("The FTP server mounts the system folders with write access (command MTRW). Wrong changes there can stop the console from starting.")
            if await AppHost.shared.dialogs.confirm(t("Make system folders writable"), text, t("Continue"), isDangerous: true) { await send("MTRW") }
        }
    }

    private func send(_ command: String) async {
        guard let ftp = session?.ftp else { return }
        problem = nil
        guard let answer = await read(nil, { try ftp.tryCommand(command, $0) }) else { return }
        let title = answer.isAccepted ? t("The console accepted the command") : t("The console refused the command")
        await AppHost.shared.dialogs.message(title, command + "\n\n" + (answer.text.nilIfEmpty ?? t("No text in the answer.")))
        await show(folder.path)
    }

    // MARK: Jobs

    /// Runs a job next to a transfer. Nil when it has failed or the user has canceled it.
    private func runAside<T>(_ title: String, _ work: @escaping (Operation) throws -> T) async -> T? {
        problem = nil
        let value = Atomic<T?>(nil)
        let ended: Job = await withCheckedContinuation { next in
            sideJobs.append(AppHost.shared.jobs.start(info.id, title, info.icon, .console, JobLog(), onEnd: { next.resume(returning: $0) }) { operation in
                value.value = try work(operation)
                return nil
            })
        }
        sideJobs.removeAll { $0 === ended }
        if ended.state == .failed {
            problem = Problem(text: ended.result?.message ?? "")
            AppHost.shared.onJobEnd(ended)
        }
        return ended.state == .done ? value.value : nil
    }

    func delete(_ entries: [FtpEntry]) {
        guard let session, let first = entries.first else { return }
        let parent = RemotePath.folderOf(first.path), ftp = session.ftp
        launch { [self] in
            let warning = Texts.sentences(entries.contains(where: \.isFolder) ? t("Folders are deleted with everything in them.") : nil, t("This cannot be undone."))
            let text: String
            if entries.count == 1 {
                text = Texts.sentences(t("Delete {0} on the console?", first.path), warning)
            } else {
                let question = t(entries.count, "Delete {0} entry of {1} on the console?", "Delete {0} entries of {1} on the console?", entries.count, parent)
                text = question + "\n\n" + Texts.firstOf(entries.map(\.name), most: 10) + "\n\n" + warning
            }
            if await !AppHost.shared.dialogs.confirm(t("Delete on the console"), text, t("Delete"), isDangerous: true) { return }
            folder.endSelection()
            details = nil
            let message = await runAside(t("Deleting {0}", Texts.firstOf(entries.map(\.name), most: 2))) { operation in
                for entry in entries { try FtpTransfers.delete(ftp, entry, operation) }
                return entries.count == 1 ? t("{0} was deleted.", first.name) : t(entries.count, "{0} entry was deleted.", "{0} entries were deleted.", entries.count)
            }
            if let message { AppHost.shared.toast(message) }
            if self.session === session && ExactPath(folder.path) == ExactPath(parent) { await show(parent) }
        }
    }

    /// Loads a file into the temporary folder of the app, for another app or tool.
    private func fetch(_ entry: FtpEntry) async -> StorageFile? {
        guard let address = session?.address else { return nil }
        if entry.size > Self.large {
            let text = t("The file is {0} large. The app downloads it completely and deletes its copy at the next start.", ByteSize.format(entry.size))
            if await !AppHost.shared.dialogs.confirm(t("Open {0}", entry.name), text, t("Continue")) { return nil }
        }
        // Files with the same name from other folders must not replace one that another app still shows.
        var hasher = Hasher()
        hasher.combine(address.host)
        hasher.combine(entry.key)
        hasher.combine(entry.size)
        hasher.combine(entry.modified)
        let place = String(UInt(bitPattern: hasher.finalize()), radix: 36)
        return await runAside(t("Opening {0}", entry.name)) { (operation: Operation) -> StorageFile in
            let target = try TemporaryFiles.folder.folder("ftp").folder(place)
            let name = FtpTransfers.nameOf(entry)
            if entry.modified > 0, let present = try target.find(name) as? StorageFile, present.size == entry.size { return present }
            return try use(ConsoleFtp.connect(address, operation)) { try $0.downloadFile(entry.path, target, name, operation) }
        }
    }

    /// Shows a file on this device: with a tool of the app, in the viewer of iOS or in another app.
    func open(_ entry: FtpEntry) {
        launch { [self] in
            guard let file = await fetch(entry) else { return }
            let tools = AppHost.shared.tools.accepting(await inBackground { FileInspector.identify(file) })
            let url = (file as? DiskFile).map { URL(fileURLWithPath: $0.path) }.flatMap { QLPreviewController.canPreview($0 as NSURL) ? $0 : nil }
            if tools.isEmpty {
                if let url { preview = url } else { FileActions.openWith(file) }
                return
            }
            var choices: [DialogChoice<@MainActor () -> Void>] = tools.map { tool in DialogChoice(value: { AppHost.shared.openTool(tool.id, [file]) }, title: tool.name, text: tool.summary, icon: tool.icon) }
            if let url { choices.append(DialogChoice(value: { self.preview = url }, title: t("Preview"), icon: .eye)) }
            choices.append(DialogChoice(value: { FileActions.openWith(file) }, title: t("Another app"), icon: .externalLink))
            guard let action = await AppHost.shared.dialogs.choose(t("Open with"), choices, text: entry.name) else { return }
            // The viewer of iOS can only open when the list of choices is gone.
            _ = await Screens.settledTop()
            action()
        }
    }

    func share(_ entry: FtpEntry) { launch { [self] in if let file = await fetch(entry) { FileActions.share([file]) } } }

    // MARK: Transfers

    func download(_ entries: [FtpEntry]) {
        guard let session, !entries.isEmpty else { return }
        folder.endSelection()
        details = nil
        problem = nil
        launch { [self] in
            do {
                guard let work = try await chooseDownload(session, entries) else { return }
                start(Transfer(isUpload: false, names: Texts.firstOf(entries.map(\.name), most: 2), address: session.address, onEnd: {}, work: work))
            } catch {
                fail(error)
            }
        }
    }

    /// Asks what to do with files that exist on this device. Nil when the user cancels.
    private func chooseDownload(_ session: Session, _ entries: [FtpEntry]) async throws -> ((ConsoleFtp, Operation) throws -> ToolResult)? {
        let output = AppHost.shared.output
        let present = await inBackground { output.find() }
        let single = entries.count == 1 ? entries[0] : nil
        if let single, !single.isFolder, !single.isLink {
            guard let name = await AppHost.shared.dialogs.nameFor(present, FtpTransfers.nameOf(single)) else { return nil }
            return { try FtpTransfers.download($0, entries, output.open(), false, $1, other: name) }
        }
        let names = try await inBackgroundThrowing { Set(try present?.list().map { $0.name.lowercased() } ?? []) }
        let existing = entries.filter { names.contains(FtpTransfers.nameOf($0).lowercased()) }
        guard let present, !existing.isEmpty else { return { try FtpTransfers.download($0, entries, output.open(), false, $1) } }
        let text = t(
            existing.count,
            "{0} is already in {1}. \"Replace\" downloads everything again. \"Skip\" keeps files of the same size and downloads the rest.",
            "{0} are already in {1}. \"Replace\" downloads everything again. \"Skip\" keeps files of the same size and downloads the rest.",
            Texts.firstOf(existing.map(\.name)), output.label
        )
        // Several entries get a folder of their own next to the existing ones. It has the name of the folder on the console.
        let parent = FileNames.clean(RemotePath.nameOf(RemotePath.folderOf(entries[0].path)).nilIfEmpty ?? session.console.label, fallback: "_")
        let other = try await inBackgroundThrowing { try single.map { try present.uniqueName(FtpTransfers.nameOf($0), isFolder: $0.isFolder) } ?? present.uniqueName(parent, isFolder: true) }
        guard let answer = await ask(t("Files already exist"), text, [.skip, .replace, .keepBoth], free: other) else { return nil }
        return { ftp, operation in
            let target = try output.open()
            if answer != .keepBoth { return try FtpTransfers.download(ftp, entries, target, answer == .skip, operation) }
            if single == nil { return try FtpTransfers.download(ftp, entries, target.folder(other), false, operation) }
            return try FtpTransfers.download(ftp, entries, target, false, operation, other: other)
        }
    }

    func chooseUpload(isFolder: Bool) {
        // The folder that is open at this moment.
        let target = folder.path
        launch { [self] in
            if isFolder {
                if let entry = await AppHost.shared.pickers.folder() { upload([entry], to: target) }
            } else {
                let files = await AppHost.shared.pickers.files()
                if !files.isEmpty { upload(files, to: target) }
            }
        }
    }

    /// Uploads files and folders that the user has dropped on the list.
    func upload(dropped: [NSItemProvider], to target: String) {
        problem = nil
        changes += 1
        DroppedFiles.load(dropped) { [self] entries, error in
            changes -= 1
            if let error { fail(error) }
            if !entries.isEmpty { upload(entries, to: target, keepsProblem: true) }
        }
    }

    private func upload(_ chosen: [StorageEntry], to target: String, keepsProblem: Bool = false) {
        guard let session else { return }
        if !keepsProblem { problem = nil }
        let ftp = session.ftp
        launch { [self] in
            guard let entries = await read(nil, { try ftp.list(target, $0) }) else { return }
            let present = Dictionary(entries.map { (ExactPath($0.name), $0) }, uniquingKeysWith: { $1 })
            func entryFor(_ item: StorageEntry) -> FtpEntry? { present[ExactPath(item.name)] }
            var removed: [FtpEntry] = []
            var items = chosen
            let files = items.filter { entryFor($0)?.isFolder == false }
            if !files.isEmpty {
                let text = t(files.count, "{0} is already in {1} on the console.", "{0} are already in {1} on the console.", Texts.firstOf(files.map(\.name)), target)
                switch await ask(t("Files already exist"), text, [.skip, .replace]) {
                case nil: return
                case .skip: items.removeAll { entryFor($0)?.isFolder == false }
                // A folder cannot have the place of a file, so the file has to go first.
                default: removed += files.filter { $0 is StorageFolder }.compactMap(entryFor)
                }
            }
            let folders = items.filter { $0 is StorageFolder && entryFor($0)?.isFolder == true }
            if !folders.isEmpty {
                let text = t(
                    folders.count,
                    "{0} is already in {1} on the console. \"Merge\" adds the files and replaces those with the same name. \"Replace\" deletes the folder on the console first.",
                    "{0} are already in {1} on the console. \"Merge\" adds the files and replaces those with the same name. \"Replace\" deletes the folders on the console first.",
                    Texts.firstOf(folders.map(\.name)), target
                )
                guard let answer = await ask(t("Folders already exist"), text, [.merge, .replace]) else { return }
                if answer == .replace { removed += folders.compactMap(entryFor) }
            }
            if items.isEmpty { return }
            let left = items, old = removed, paths = Set(items.map { ExactPath(RemotePath.combine(target, $0.name)) })
            start(Transfer(isUpload: true, names: Texts.firstOf(items.map(\.name), most: 2), address: session.address, onEnd: { [weak self] in self?.showNew(session, target, paths) }) { ftp, operation in
                try FtpTransfers.upload(ftp, left, target, old, operation)
            })
        }
    }

    /// Reads the folder of an upload again when it is still the open one.
    private func showNew(_ from: Session, _ path: String, _ changed: Set<ExactPath>) {
        if session === from && ExactPath(folder.path) == ExactPath(path) { launch { [self] in await show(path, changed) } }
    }

    /// - Parameter free: The other name for ``Answer/keepBoth``.
    private func ask(_ title: String, _ text: String, _ answers: [Answer], free: String = "") async -> Answer? {
        await AppHost.shared.dialogs.choose(title, answers.map { answer in
            switch answer {
            case .replace: DialogChoice(value: answer, title: t("Replace"), icon: .replace)
            case .merge: DialogChoice(value: answer, title: t("Merge"), icon: .merge)
            case .skip: DialogChoice(value: answer, title: t("Skip"), icon: .fileCheck)
            case .keepBoth: DialogChoice(value: answer, title: t("Keep both"), text: free, icon: .copy)
            }
        }, text: text)
    }

    private func start(_ transfer: Transfer) {
        waiting.append(transfer)
        runTransfers()
    }

    func remove(_ transfer: Transfer) { waiting.removeAll { $0.id == transfer.id } }

    /// Runs the waiting transfers. After an error or a stop, the others wait until the user goes on.
    func runTransfers() {
        if isTransferring { return }
        isTransferring = true
        launch { [self] in
            var done: [ToolResult] = []
            while !waiting.isEmpty {
                let transfer = waiting.removeFirst()
                let address = transfer.address, work = transfer.work
                let outcome = await perform(transfer.title, kind: .console, keepLog: !done.isEmpty) { operation in
                    // After "Cancel", an upload needs the connection once more to delete its partial file, so the job must not close it.
                    try use(ConsoleFtp.connect(address, operation)) { try work($0, operation) }
                }
                transfer.onEnd()
                guard let outcome else { break }
                done.append(outcome)
            }
            isTransferring = false
            guard let last = result else { return }
            let earlier = done.filter { $0.id != last.id }
            if earlier.isEmpty { return }
            result = ToolResult(last.message, state: last.state, files: last.files + earlier.flatMap(\.files), lines: earlier.map { ResultLine(state: $0.state, text: $0.message) }, actions: last.actions)
        }
    }

    // MARK: The editor

    func canEdit(_ entry: FtpEntry) -> Bool { !entry.isFolder && entry.size <= Self.mostText && !Self.binary.contains(FileNames.ending(entry.name)) }

    func edit(_ entry: FtpEntry) {
        guard let ftp = session?.ftp else { return }
        launch { [self] in
            // The app keeps the changes of one file. There can still be some for another console.
            if await !dropDraft() { return }
            details = nil
            problem = nil
            let found = await read(nil) { operation in
                guard let data = try ftp.read(entry.path, operation, maxSize: Self.mostText) else { throw UserException(t("{0} does not exist on the console.", entry.path)) }
                guard let content = TextFormat.read(data) else { throw UserException(t("{0} is not a text file.", entry.name)) }
                return content
            }
            guard let found else { return }
            editor = OpenText(entry, found.format, TextDocument(found.text))
        }
    }

    func save(_ open: OpenText) {
        guard let session else { return }
        let document = open.document, version = document.version, text = document.text, path = open.entry.path
        launch { [self] in
            let dialogs = AppHost.shared.dialogs
            var format = open.format
            if let letter = format.missingIn(text) {
                let question = t("The file uses {0}, which does not include the character \"{1}\". Save it as UTF-8 instead?", format.name, letter)
                if await !dialogs.confirm(t("Unsupported characters"), question, t("Save as UTF-8")) { return }
                format = format.toUtf8()
            }
            let output = AppHost.shared.output, kept = AppHost.shared.backups, tool = info
            let question = t("This replaces {0} on the console. The app saves the original in the folder {1} on this device first.", path, output.label + "/" + Self.backups)
            if await !dialogs.confirm(t("Replace the file?"), question, t("Replace")) { return }
            let data = format.write(text)
            let isDone = await change([ExactPath(path)]) { ftp, operation in
                // The console can have changed the file in the meantime, so this is the version to keep.
                if let original = try ftp.read(path, operation) { try Self.keepOriginal(session, tool, output, kept, open.entry, original) }
                try ftp.write(path, data, operation)
            }
            if !isDone { return }
            open.format = format
            document.savedVersion = version
            keepDraft()
            AppHost.shared.toast(t("{0} was saved.", open.entry.name))
        }
    }

    /// Backups of the app belong to a PS5. The other consoles get the same folders without the list for restoring.
    private nonisolated static func keepOriginal(_ session: Session, _ tool: ToolInfo, _ output: OutputFolder, _ kept: ConsoleBackups, _ entry: FtpEntry, _ data: [UInt8]) throws {
        if session.console == .ps5 {
            try kept.create(session.address.host, tool.id, Texts.titled(tool.name, entry.name)).add(entry.name, entry.path, data)
            return
        }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.calendar = Calendar(identifier: .gregorian)
        format.dateFormat = "yyyy-MM-dd HH-mm-ss"
        let parent = try output.open().folder(backups).folder("\(session.console.rawValue) \(FileNames.clean(session.address.host, fallback: "console"))")
        try parent.folder(parent.uniqueName(format.string(from: Date()), isFolder: true)).write(FtpTransfers.nameOf(entry), data)
    }

    func closeEditor() {
        guard let open = editor else { return }
        launch { [self] in
            if open.document.hasChanges, await !mayDiscard(open.entry.name) { return }
            problem = nil
            editor = nil
            drafts.write(nil)
        }
    }

    private func mayDiscard(_ name: String) async -> Bool {
        await AppHost.shared.dialogs.confirm(t("Discard changes"), t("The changes to {0} are not saved.", name), t("Discard"), isDangerous: true)
    }

    /// Writes the changes of the open text into the folder of the app.
    func keepDraft() {
        guard let open = editor, let session else { return }
        if !open.document.hasChanges {
            drafts.write(nil)
            return
        }
        let text = open.document.text, format = open.format
        launch { [self] in
            // A character that the file cannot hold must not get lost here either.
            let content = await inBackground { EditorDraft.encode((format.missingIn(text) == nil ? format : format.toUtf8()).write(text)) }
            if editor === open && open.document.hasChanges { drafts.write(EditorDraft(content: content, name: open.entry.name, address: session.console.rawValue, consolePath: open.entry.path)) }
        }
    }

    private func openDraft(_ kept: EditorDraft) {
        draft = nil
        guard let path = kept.consolePath, let (text, format) = EditorDraft.decode(kept.content).flatMap(TextFormat.read) else { return }
        let document = TextDocument(text)
        document.version += 1
        editor = OpenText(FtpEntry(path: path, name: kept.name, isFolder: false), format, document)
        AppHost.shared.toast(t("The changes to {0} are not saved.", kept.name))
    }

    func discardDraft() { launch { [self] in _ = await dropDraft() } }

    /// Removes the changes from before the end of the app. False when the user wants to keep them.
    private func dropDraft() async -> Bool {
        guard let draft else { return true }
        if await !mayDiscard(draft.name) { return false }
        self.draft = nil
        drafts.write(nil)
        return true
    }
}
