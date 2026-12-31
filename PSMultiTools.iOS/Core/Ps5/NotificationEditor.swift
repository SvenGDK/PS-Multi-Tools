import Foundation

/// A user of the console, or all of them when `id` is nil.
struct NotificationUser: Hashable {
    let id: Int?

    /// The console names its user folders with the hexadecimal number.
    var label: String {
        guard let id else { return t("All users") }
        return t("User {0} ({1})", String(UInt(bitPattern: id), radix: 16).padStart(8, "0"), id)
    }
}

/// A change that is written with the next upload.
final class PendingChange {
    let text: String
    let detail: String
    /// The notification that goes away, nil for a new one.
    let entry: Int?
    let apply: (SqlDatabase) throws -> Void

    init(text: String, detail: String, entry: Int?, apply: @escaping (SqlDatabase) throws -> Void) {
        self.text = text
        self.detail = detail
        self.entry = entry
        self.apply = apply
    }

    var isRemoval: Bool { entry != nil }
}

/// What the page of the notifications shows.
struct NotificationState {
    /// True when the list of a console was read.
    var isLoaded = false
    var users: [NotificationUser] = []
    /// Whom new shortcuts are for.
    var user: NotificationUser?
    /// The notifications that are on the console, newest first.
    var entries: [NotificationEntry] = []
    /// Changes that are not written yet.
    var changes: [PendingChange] = []
    /// The pages that the notification with the web browser offers.
    var pages: [NotificationBookmark] = []

    var countText: String { t(entries.count, "{0} notification", "{0} notifications", entries.count) }
}

/// Adds shortcuts to the notification list of a PS5 and removes notifications.
final class NotificationEditor: @unchecked Sendable {
    private let backups: ConsoleBackups
    let state: StateValue<NotificationState>

    /// - Parameter host: Start page for exploits that the web browser offers first, nil when there is none.
    init(backups: ConsoleBackups, host: NotificationBookmark? = nil) {
        self.backups = backups
        let pages = [
            host,
            NotificationBookmark(name: "Al-Azif", url: "https://ithaqua.exploit.menu/"),
            NotificationBookmark(name: "@SvenGDK", url: "https://twitter.com/SvenGDK"),
        ]
        state = StateValue(NotificationState(pages: pages.compactMap { $0 }))
    }

    /// Reads the list of the console.
    func load(_ address: FtpAddress, _ operation: Operation) throws {
        try use(ConsoleFtp.connect(address, operation)) { ftp in
            let found = try ConsoleDatabase.readFrom(ftp, NotificationDatabase.remotePath, backups.cache, operation) {
                (users: try NotificationDatabase.users($0), entries: try NotificationDatabase.list($0))
            }
            guard let found else { throw UserException(t("The console has no {0}.", NotificationDatabase.remotePath)) }
            var users = found.users
            if users.isEmpty, let older = try ConsoleDatabase.readFrom(ftp, NotificationDatabase.oldRemotePath, backups.cache, operation, { try NotificationDatabase.users($0) }) {
                operation.log(t("The new list has no users yet. They are read from notification.db."))
                users = older
            }
            if users.isEmpty { throw UserException(t("No user has notifications yet. Take a screenshot on the console, which creates one, and load again.")) }
            let all = [NotificationUser(id: nil)] + users.map { NotificationUser(id: $0) }
            change {
                $0.isLoaded = true
                $0.users = all
                $0.user = all[0]
                $0.entries = found.entries
            }
        }
    }

    func choose(_ user: NotificationUser) { change { $0.user = user } }

    /// Adds one of ``NotificationDatabase/readyLinks``.
    func add(_ link: NotificationBookmark) { add(link.name, link.url) }

    /// Adds an own shortcut. Returns what is wrong with it, or nil when it was added.
    func addLink(_ name: String, _ address: String) -> String? {
        let title = name.trim()
        let target = address.trim()
        if title.isEmpty || target.isEmpty { return t("Enter a name and an address.") }
        if !target.contains(":") || target.contains(" ") { return t("The address needs a scheme such as pssettings: or https:, and no spaces.") }
        if target.hasSuffix("=") { return t("This address needs a value at its end, for example a title ID.") }
        add(title, target)
        return nil
    }

    /// Adds a notification that opens the web browser with the pages of the list.
    func addBrowser() {
        let now = state.value
        guard let user = now.user, !now.pages.isEmpty else { return }
        let targets = targets(user)
        let detail = Texts.sentences(Texts.sentence(Texts.listOf(now.pages.map(\.name))), user.label)
        add(PendingChange(text: t("Web browser"), detail: detail, entry: nil) { try NotificationDatabase.addBrowser($0, targets, now.pages) })
    }

    /// Adds a page for the web browser. Returns what is wrong with it, or nil when it was added.
    func addPage(_ name: String, _ address: String) -> String? {
        if name.isBlank || !Web.isAddress(address) { return t("Enter a name and an address that starts with http:// or https://.") }
        change { $0.pages.append(NotificationBookmark(name: name.trim(), url: address.trim())) }
        return nil
    }

    func removePage(_ page: NotificationBookmark) {
        change { if let index = $0.pages.firstIndex(of: page) { $0.pages.remove(at: index) } }
    }

    /// Marks a notification of the console for removal.
    func remove(_ entry: NotificationEntry) {
        if state.value.changes.contains(where: { $0.entry == entry.id }) { return }
        let detail = Texts.sentences(t("Will be removed."), NotificationUser(id: entry.user).label)
        add(PendingChange(text: entry.text, detail: detail, entry: entry.id) { try NotificationDatabase.remove($0, entry.id) })
    }

    /// Leaves out a change that is not written yet.
    func takeBack(_ change: PendingChange) { self.change { $0.changes.removeAll { $0 === change } } }

    /// Question for the user before ``save(_:_:)``.
    func saveQuestion(_ host: String) -> String {
        let count = state.value.changes.count
        return t(count, "{0} change will be written to the PS5 at {1}. Notifications that arrive at that moment can be lost.",
                 "{0} changes will be written to the PS5 at {1}. Notifications that arrive at that moment can be lost.", count, host)
    }

    /// Loads the file again, changes it and writes it back at once, so the console has as little time as possible to write to it.
    func save(_ address: FtpAddress, _ operation: Operation) throws -> BackedUpChange {
        let changes = state.value.changes
        if changes.isEmpty { throw UserException(t("Nothing was changed.")) }
        return try use(ConsoleFtp.connect(address, operation)) { ftp in
            let reason = t(changes.count, "{0} notification changed", "{0} notifications changed", changes.count)
            let backup = try backups.create(address.host, NotificationDatabase.toolId, reason)
            try use(ConsoleDatabase.download(ftp, NotificationDatabase.remotePath, backup, operation)) { database in
                let known = Set(try database.read { try NotificationDatabase.list($0) }.map(\.id))
                try database.change { file in
                    for change in changes {
                        if let entry = change.entry, !known.contains(entry) {
                            operation.log(t("{0}: the notification is already gone.", change.text))
                            continue
                        }
                        try change.apply(file)
                        operation.log(change.isRemoval ? t("Removed: {0}", change.text) : t("Added: {0}", change.text))
                    }
                }
                try database.upload(ftp, operation)
                let entries = try database.read { try NotificationDatabase.list($0) }
                change {
                    $0.entries = entries
                    $0.changes.removeAll { change in changes.contains { $0 === change } }
                }
            }
            return BackedUpChange(message: Texts.sentences(t("The notifications were written."), lookText), backup: backup)
        }
    }

    /// Question for the user before ``restore(_:_:_:)``.
    func restoreQuestion(_ backup: ConsoleBackup, _ host: String) -> String {
        t("The notifications from the backup \"{0}\" will be written to the PS5 at {1}. Newer ones will be lost.", backup.title, host)
    }

    /// Writes the list of a backup to the console and returns a message for the user.
    func restore(_ backup: ConsoleBackup, _ address: FtpAddress, _ operation: Operation) throws -> String {
        try use(ConsoleFtp.connect(address, operation)) { try backup.restore($0, operation) }
        return Texts.sentences(t("The old notifications are back."), lookText)
    }

    /// The known addresses with this text.
    func addresses(filter: String = "") -> [String] { NotificationDatabase.actions.filter { $0.containsIgnoreCase(filter.trim()) } }

    /// The console reads the list again when it is opened. This was tried with firmware 10.01.
    private var lookText: String { t("Open the notifications on the PS5. If they have not changed, restart the console.") }

    private func add(_ name: String, _ address: String) {
        guard let user = state.value.user else { return }
        let targets = targets(user)
        let detail = Texts.sentences(Texts.sentence(address), user.label)
        add(PendingChange(text: name, detail: detail, entry: nil) { try NotificationDatabase.addLink($0, targets, name, address) })
    }

    private func add(_ change: PendingChange) { self.change { $0.changes.append(change) } }

    private func change(_ block: (inout NotificationState) -> Void) {
        state.update {
            var state = $0
            block(&state)
            return state
        }
    }

    private func targets(_ user: NotificationUser) -> [Int] { user.id.map { [$0] } ?? state.value.users.compactMap(\.id) }
}
