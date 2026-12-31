import SwiftUI

/// A backup from the list that webMAN MOD writes when it scans for games.
struct ConsoleGame: Identifiable {
    let path: String
    let title: String
    let titleId: String
    /// Path or web address of the picture, "" when there is none.
    let picture: String
    /// Drive or network server, for example "dev_hdd0" or "net0".
    let drive: String
    /// Nil for movies and games of other consoles.
    let console: ConsoleId?
    private let searched: String

    init(_ path: String, _ game: WebManGame) {
        let name = BackupNames.parse(game.title)
        let parts = path.trimStart("/").components(separatedBy: "/")
        self.path = path
        title = name.title
        titleId = name.id
        picture = game.icon
        drive = parts[0]
        console = switch parts.at(1)?.uppercased() {
        case "GAMES", "GAMEZ", "PS3ISO", "GAMEI": .ps3
        case "PS2ISO": .ps2
        case "PSXISO", "PSXGAMES": .ps1
        case "PSPISO", "ISO": .psp
        default: nil
        }
        searched = [name.title, name.id, path].joined(separator: "\n").lowercased()
    }

    var id: String { path }

    var isOnServer: Bool { drive.hasPrefixIgnoreCase("net") }

    /// - Parameter search: In small letters.
    func matches(_ search: String) -> Bool { searched.contains(search) }
}

/// Controls a PS3 with webMAN MOD: starts its games, shows its temperatures and sends commands.
@MainActor @Observable
final class WebManTool: Tool {
    /// What the page knows about the console.
    enum Link: Equatable {
        /// Nothing, for example because the address is new.
        case unknown

        case asking

        /// The status is nil when webMAN MOD sends no temperatures.
        case online(WebManStatus?)

        /// The console does not answer or refuses the connection.
        case problem(String)

        /// The user has turned it off or restarts it.
        case away
    }

    /// The two halves of the page. Wide screens show both.
    enum Half: String, CaseIterable { case games, commands }

    /// The values of a command before it is sent.
    @MainActor @Observable
    final class Form: Identifiable {
        @ObservationIgnored let command: WebManCommand
        private(set) var values: [String]
        private(set) var errors: [String?]

        init(_ command: WebManCommand, _ values: [String]) {
            self.command = command
            self.values = values
            errors = values.map { _ in nil }
        }

        func change(_ input: Int, _ value: String) {
            values[input] = value
            errors[input] = nil
        }

        func check() -> Bool {
            errors = zip(command.inputs, values).map { $0.check($1) }
            return errors.allSatisfy { $0 == nil }
        }
    }

    private static let halfKey = "webman.view"
    private static let scan = "refresh"

    /// Page with the temperatures.
    private nonisolated static let statusPage = "/cpursx_ps3"

    let console = ConsoleState(.ps3)
    private(set) var link = Link.unknown

    /// The user waits for the answer to a refresh.
    private(set) var isRefreshing = false

    /// Nil before the first answer.
    private(set) var games: [ConsoleGame]?
    private(set) var isReadingGames = false
    private(set) var pictures: GamePictures?
    var search = ""

    /// Shows only the games of one console, nil for all.
    var filter: ConsoleId?
    var selected: ConsoleGame?
    var form: Form?

    /// The game at the upper edge of the list, nil at its start.
    @ObservationIgnored private(set) var place: String?

    private var chosenHalf = AppHost.shared.settings.value(halfKey).flatMap { Half(rawValue: $0) }
    /// Without games the commands come first, until the user chooses.
    private var usualHalf = Half.commands

    @ObservationIgnored private var watcher: Task<Void, Never>?
    /// Questions in a row without an answer.
    @ObservationIgnored private var misses = 0

    override var page: AnyView { AnyView(RemotePage(tool: self)) }

    var isOnline: Bool { if case .online = link { true } else { false } }

    var half: Half { chosenHalf ?? usualHalf }

    func show(_ half: Half) {
        chosenHalf = half
        AppHost.shared.settings.setValue(Self.halfKey, half.rawValue)
    }

    /// The games that match the search and the filter.
    var shownGames: [ConsoleGame] {
        let text = search.trim().lowercased()
        return (games ?? []).filter { (filter == nil || $0.console == filter) && (text.isEmpty || $0.matches(text)) }
    }

    /// Remembers where the list stands. At its start the console stands above the games, so there is nothing to remember. The results of a search always start at the top.
    /// - Parameter columns: Number of the games in the first row.
    func keep(_ game: String?, _ columns: Int) { place = !search.isEmpty || shownGames.prefix(columns).contains { $0.path == game } ? nil : game }

    override func onShown() {
        if link == .unknown && canAsk { change(.asking) }
        watch()
    }

    override func onHidden() {
        watcher?.cancel()
        isRefreshing = false
    }

    /// The app only asks by itself when the address is complete.
    private var canAsk: Bool { HostNames.isValid(console.host) }

    /// Forgets everything about the console, because the address has changed. The page keeps its half: a change would close the keyboard while the user types.
    func forget() {
        watcher?.cancel()
        link = .unknown
        isRefreshing = false
        games = nil
        pictures = nil
        selected = nil
        filter = nil
        search = ""
        place = nil
        misses = 0
    }

    private func change(_ next: Link) {
        link = next
        chooseHalf()
    }

    private func chooseHalf() {
        let isWaiting = games == nil && (isOnline || link == .asking)
        usualHalf = isWaiting || games?.isEmpty == false ? .games : .commands
    }

    /// Asks the console at once.
    func connect() {
        if console.require() == nil { return }
        Keyboard.close()
        if !isOnline { change(.asking) }
        isRefreshing = true
        // The user waits, so a missing answer is shown at once.
        misses = 1
        watch()
    }

    /// Asks the console at once and reads its games again. Ends with the answer.
    func refresh() async {
        if isBusy || console.require() == nil { return }
        watcher?.cancel()
        misses = 1
        isRefreshing = true
        // The question has a task of its own, because the page can end the one that calls this function when it draws its list again.
        let question = Task { await ask(readsGames: true) }
        watcher = question
        await question.value
        if !question.isCancelled { watch(after: pause) }
    }

    // MARK: Quiet questions

    /// Asks the console again and again while the page is visible.
    private func watch(after wait: Duration = .zero) {
        watcher?.cancel()
        if !canAsk { return }
        watcher = Task { [weak self] in
            try? await Task.sleep(for: wait)
            while !Task.isCancelled, let self {
                // During a command the console is busy, and its answer tells enough.
                if !isBusy { await ask() }
                try? await Task.sleep(for: pause)
            }
        }
    }

    /// The time until the next question.
    private var pause: Duration {
        // A console that restarts is back after a minute or two. One that is off stays off.
        if link == .away && misses < 20 { return .seconds(8) }
        return misses == 0 ? .seconds(15) : misses == 1 ? .seconds(5) : .seconds(20)
    }

    private func ask(readsGames: Bool = false) async {
        let host = console.host
        do {
            if await !NetworkPermission.isAllowed() { throw LocalNetworkException() }
            if Task.isCancelled { return }
            let next = try await askQuietly { try Self.statusOf(Ps3Web.client(host), $0) }
            if Task.isCancelled || console.host != host { return }
            misses = 0
            change(next)
            pictures?.retry()
            if isOnline && (games == nil || readsGames) { await readGames(host) }
            if !Task.isCancelled { isRefreshing = false }
        } catch {
            if Task.isCancelled || console.host != host { return }
            misses += 1
            // A console that mounts a game can miss one question. After a restart it needs its time.
            if link != .away && (!isOnline || misses > 1) { change(.problem(describe(error))) }
            isRefreshing = false
            // The user has to change the settings of iOS first. The page asks again when they come back.
            if error is LocalNetworkException { watcher?.cancel() }
        }
    }

    private nonisolated static func statusOf(_ client: WebManClient, _ operation: Operation) throws -> Link {
        if let status = try client.readStatus(operation) { return .online(status) }
        // The page has no temperatures. A second look tells whether webMAN MOD refuses the connection.
        let reply = try client.send(statusPage, operation)
        return reply.isAccepted ? .online(nil) : .problem(reply.text)
    }

    private func readGames(_ host: String) async {
        isReadingGames = true
        defer { isReadingGames = false }
        let client = Ps3Web.client(host)
        let found = try? await askQuietly { try client.readGames($0).map { ConsoleGame($0.key, $0.value) }.sorted { Texts.isBefore($0.title, $1.title) } }
        // After an error the next question tells whether the console is still there.
        guard let found, console.host == host else { return }
        games = found
        if let pictures { pictures.readAgain() } else { pictures = GamePictures(client) }
        if !found.contains(where: { $0.console == filter }) { filter = nil }
        chooseHalf()
    }

    // MARK: Commands

    /// Sends a command, or opens its form when it needs an address or a path.
    func choose(_ command: WebManCommand) {
        if command.inputs.isEmpty {
            send(command, [])
        } else {
            form = Form(command, command.inputs.enumerated().map { AppHost.shared.settings.value(keyOf(command, $0)) ?? $1.preset })
        }
    }

    func submit(_ form: Form) {
        if !form.check() { return }
        let values = form.values.map { $0.trim() }
        for (i, value) in values.enumerated() { AppHost.shared.settings.setValue(keyOf(form.command, i), value) }
        self.form = nil
        send(form.command, values)
    }

    private func keyOf(_ command: WebManCommand, _ input: Int) -> String { "webman.\(command.id).\(input)" }

    private func send(_ command: WebManCommand, _ values: [String]) {
        launch {
            guard let host = self.console.require()?.host else { return }
            if command.question != nil, await !AppHost.shared.dialogs.confirm(command.label, command.confirmation.orEmpty, command.label) { return }
            let title = command.label
            if await !self.talk(command.jobName, { try Self.accepted(title, Ps3Web.client(host).send(command, values, $0)) }) { return }
            if command.endsConnection {
                self.change(.away)
                // The console needs some seconds until it is off.
                self.watch(after: .seconds(12))
            }
            if command.id == Self.scan { await self.readGames(host) }
        }
    }

    func mount(_ game: ConsoleGame, plays: Bool) {
        guard let host = console.require()?.host else { return }
        selected = nil
        let path = WebManPath.escape(game.path)
        let title = plays ? t("Start {0}", game.title) : t("Mount {0}", game.title)
        launch {
            _ = await self.talk(plays ? t("Starting {0}", game.title) : t("Mounting {0}", game.title)) { operation in
                let client = Ps3Web.client(host)
                // The PS3 cannot mount a backup of a network server and start it with the same command.
                let command = plays && !game.isOnServer ? WebManCommands.mountAndPlay(path) : WebManCommands.mount(path)
                let answer = try Self.accepted(title, client.send(command, operation, takesLong: true))
                return plays && game.isOnServer ? try Self.accepted(title, client.send(WebManCommands.play, operation)) : answer
            }
        }
    }

    /// Sends commands as a job. The answer of the console is the result. False when there was none.
    private func talk(_ title: String, _ work: @escaping (Operation) throws -> String) async -> Bool {
        await perform(title, kind: .console) { operation in
            try operation.begin(t("Waiting for the PS3"))
            return ToolResult(try work(operation))
        } != nil
    }

    /// The answer for the user. A refused command is an error.
    private nonisolated static func accepted(_ title: String, _ reply: WebManReply) throws -> String {
        let text = WebManCommands.resultText(title, reply)
        if !reply.isAccepted { throw UserException(text) }
        return text
    }

    /// Opens a page of the web interface in the browser.
    func open(_ page: WebManPage) {
        if let address = console.require() { FileActions.browse(Ps3Web.client(address.host).addressOf(page.path)) }
    }
}
