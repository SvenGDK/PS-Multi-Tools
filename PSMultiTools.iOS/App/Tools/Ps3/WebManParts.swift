import SwiftUI

/// The page of webMAN MOD. Phones show games or commands below the console, wide screens show both next to each other.
struct RemotePage: View {
    @Bindable var tool: WebManTool

    var body: some View {
        PageFrame(tool.info.name) { RemoteHalves(tool: tool) }
            .window($tool.selected) { game in SlidingPage("") { RemoteGameDetails(tool: tool, game: game) } }
            .window($tool.form) { form in SlidingPage(form.command.label) { RemoteCommandForm(tool: tool, form: form) } }
    }
}

private struct RemoteHalves: View {
    let tool: WebManTool
    @State private var isSearching = false
    @Environment(\.pageWidth) private var width

    var body: some View {
        if width >= Metrics.widePage {
            let hasConsole = !tool.console.host.isEmpty, left = min(width * 0.46, 440)
            HStack(alignment: .top, spacing: 0) {
                RemoteScroll(tool: tool, trailing: Metrics.gap / 2) {
                    RemoteConsoleCard(tool: tool)
                    if hasConsole { RemoteCommandList(tool: tool, width: left - Metrics.edge - Metrics.gap / 2) }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) { JobDock(tool: tool) }
                .frame(width: left)
                RemoteGameScroll(tool: tool, isSearching: $isSearching, width: width - left - Metrics.gap / 2 - Metrics.edge, leading: Metrics.gap / 2) {
                    if !hasConsole { RemoteStart() }
                }
            }
        } else {
            RemoteColumn(tool: tool, isSearching: $isSearching)
        }
    }
}

/// The page of a phone.
private struct RemoteColumn: View {
    let tool: WebManTool
    @Binding var isSearching: Bool
    @Environment(\.pageWidth) private var width

    var body: some View {
        let hasConsole = !tool.console.host.isEmpty
        // The keyboard only leaves room for the results.
        let hasOnlyResults = isSearching && tool.games?.isEmpty == false
        VStack(spacing: 0) {
            if hasConsole && !hasOnlyResults {
                ChipChoice(
                    selected: Binding { tool.half } set: { tool.show($0) }, choices: WebManTool.Half.allCases, icon: { $0 == .games ? .gamepad2 : .slidersHorizontal },
                    text: nameOf
                )
                .padding(.horizontal, Metrics.edge)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if tool.half == .games {
                RemoteGameScroll(tool: tool, isSearching: $isSearching, width: width - 2 * Metrics.edge) {
                    if !hasOnlyResults { RemoteConsoleCard(tool: tool) }
                    if !hasConsole { RemoteStart() }
                }
            } else {
                RemoteScroll(tool: tool) {
                    RemoteConsoleCard(tool: tool)
                    if hasConsole { RemoteCommandList(tool: tool, width: width - 2 * Metrics.edge) } else { RemoteStart() }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { JobDock(tool: tool) }
        // An old message would take the room that the keyboard leaves for the results.
        .onChange(of: isSearching) { if isSearching && !tool.isBusy { tool.clearResult() } }
    }

    private func nameOf(_ half: WebManTool.Half) -> String {
        if half == .commands { return t("Commands") }
        let name = t("Games"), count = tool.games?.count ?? 0
        return count > 0 ? "\(name) (\(count))" : name
    }
}

/// The start of a part of the page. The games have texts as IDs. When the start has one as well, the list takes it for a game and never comes to rest.
private enum PartStart { case top }

/// A part of the page that scrolls. Pulling it down asks the console again.
private struct RemoteScroll<Content: View>: View {
    let tool: WebManTool
    var leading = Metrics.edge
    var trailing = Metrics.edge
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.gap) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(EdgeInsets(top: 6, leading: leading, bottom: 20, trailing: trailing))
                .id(PartStart.top)
        }
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await tool.refresh() }
    }
}

/// What the page is for, as long as there is no address.
private struct RemoteStart: View {
    var body: some View {
        EmptyState(
            .gamepad2, t("Control the PS3 from here"),
            t("Start games, eject discs, read temperatures and turn the console off. webMAN MOD has to be running on the PS3.")
        )
    }
}

// MARK: The console

private struct RemoteConsoleCard: View {
    let tool: WebManTool
    @State private var isEditing = false

    var body: some View {
        let isKnown = !tool.console.host.isEmpty && hasAnswer
        AppCard {
            if isKnown || isEditing {
                HStack(spacing: 12) {
                    ConsolePlate(console: ConsoleInfo.of(.ps3), size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Heading(ConsoleInfo.of(.ps3).name)
                        Hint(tool.console.host, maxLines: 1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if isKnown {
                        IconAction(isEditing ? .x : .pencil, isEditing ? t("Close") : t("Change"), enabled: !tool.isBusy) { isEditing.toggle() }
                        if tool.isRefreshing || tool.link == .asking {
                            ProgressView().frame(width: 44, height: 44)
                        } else {
                            IconAction(.refreshCw, t("Read temperatures"), enabled: !tool.isBusy) { tool.connect() }
                        }
                    }
                }
            }
            if !isKnown || isEditing { ConsoleField(state: tool.console, enabled: !tool.isBusy) { tool.forget() } }
            switch tool.link {
            case .unknown:
                if !tool.console.host.isEmpty {
                    PrimaryButton(t("Connect"), icon: .plugZap, isWide: true) {
                        isEditing = false
                        tool.connect()
                    }
                }
            case .asking: Hint(t("Asking the PS3"))
            case .away: Hint(t("The PS3 turns off or restarts. The page connects again when it is back."))
            case let .online(status): RemoteTemperatures(status: status)
            case let .problem(text):
                Notice(text, .unplug, palette.warn, palette.warnSoft) {
                    LinkButton(tool.isRefreshing ? t("Asking the PS3") : t("Try again"), icon: .rotateCw, enabled: !tool.isRefreshing) { tool.connect() }
                }
            }
        }
    }

    private var hasAnswer: Bool {
        switch tool.link {
        case .unknown, .problem: false
        default: true
        }
    }
}

private struct RemoteTemperatures: View {
    let status: WebManStatus?

    var body: some View {
        if let status {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Metrics.gap) { values(status) }
                VStack(spacing: Metrics.gap) { values(status) }
            }
        } else {
            Hint(WebManCommands.statusText(nil))
        }
    }

    @ViewBuilder
    private func values(_ status: WebManStatus) -> some View {
        RemoteTemperature(name: "CPU", degrees: status.cpu)
        RemoteTemperature(name: "RSX", degrees: status.rsx)
    }
}

private struct RemoteTemperature: View {
    let name: String
    let degrees: Int

    var body: some View {
        let color = degrees >= 80 ? palette.bad : degrees >= 72 ? palette.warn : palette.fg
        HStack(spacing: 10) {
            IconView(.thermometer, size: 20).foregroundStyle(palette.fgDim)
            VStack(alignment: .leading, spacing: 0) {
                Text(name).font(.caption).foregroundStyle(palette.fgDim)
                Text("\(degrees) °C").font(.title3.weight(.semibold).monospacedDigit()).foregroundStyle(color).environment(\.layoutDirection, .leftToRight)
            }
            .fixedSize()
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(palette.bgSunken, in: .rect(cornerRadius: Metrics.controlCorner))
        .accessibilityElement(children: .combine)
    }
}

// MARK: The games

/// The list of the games. It stands at the same place again after the user has folded or turned the device.
private struct RemoteGameScroll<Head: View>: View {
    let tool: WebManTool
    @Binding var isSearching: Bool
    /// The room for the games.
    let width: CGFloat
    var leading = Metrics.edge
    @ViewBuilder let head: Head

    var body: some View {
        let columns = max(1, Int((width + Metrics.gap) / (150 + Metrics.gap)))
        ScrollViewReader { reader in
            RemoteScroll(tool: tool, leading: leading) {
                head
                if !tool.console.host.isEmpty { RemoteGameList(tool: tool, isSearching: $isSearching, columns: columns) }
            }
            .scrollPosition(id: Binding { tool.place } set: { tool.keep($0, columns) }, anchor: .top)
            .onChange(of: tool.search) {
                tool.keep(nil, columns)
                reader.scrollTo(PartStart.top, anchor: .top)
            }
        }
    }
}

private struct RemoteGameList: View {
    @Bindable var tool: WebManTool
    @Binding var isSearching: Bool
    let columns: Int

    var body: some View {
        if let all = tool.games {
            if all.isEmpty {
                EmptyState(.gamepad2, t("Nothing here yet"), t("webMAN MOD writes the list when it scans the drives and network folders for games.")) {
                    SecondaryButton(t("Scan for games"), icon: .folderSync, enabled: !tool.isBusy) { tool.choose(WebManCommands.find("refresh")) }
                }
            } else {
                let shown = tool.shownGames
                VStack(alignment: .leading, spacing: Metrics.gap) {
                    RemoteGameChips(tool: tool, all: all)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Metrics.gap, alignment: .top), count: columns), spacing: Metrics.gap) {
                        ForEach(shown) { RemoteGameTile(tool: tool, game: $0) }
                    }
                    .scrollTargetLayout()
                    if shown.isEmpty {
                        EmptyState(.listFilter, t("Nothing matches the filter.")) {
                            SecondaryButton(t("Show all")) {
                                tool.search = ""
                                tool.filter = nil
                            }
                        }
                    }
                }
                .searchable(text: $tool.search, isPresented: $isSearching, prompt: t("Filter by title or ID"))
            }
        } else if tool.isOnline || tool.isReadingGames {
            VStack(alignment: .leading, spacing: 10) {
                Hint(t("Reading the game list from webMAN MOD"))
                JobBar(fraction: nil)
            }
            .padding(.vertical, 24)
        } else if tool.link != .asking {
            EmptyState(.gamepad2, t("Nothing here yet"))
        }
    }
}

/// Shows only the games of one console. Not visible when all games belong to the same one.
private struct RemoteGameChips: View {
    let tool: WebManTool
    let all: [ConsoleGame]

    var body: some View {
        let groups = all.groupedBy(\.console)
        if groups.count > 1 {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip(nil, all.count)
                    ForEach([ConsoleId.ps3, .ps2, .ps1, .psp], id: \.self) { console in
                        if let group = groups.first(where: { $0.key == console }) { chip(console, group.values.count) }
                    }
                }
            }
            // This line has nothing to do with the place of the list around it.
            .scrollPosition(id: .constant(String?.none))
        }
    }

    private func chip(_ console: ConsoleId?, _ count: Int) -> some View {
        let name = console?.label ?? t("All")
        return Chip("\(name) (\(count))", isSelected: tool.filter == console) { tool.filter = console }
    }
}

private struct RemoteGameTile: View {
    let tool: WebManTool
    let game: ConsoleGame

    var body: some View {
        Button {
            Keyboard.close()
            tool.selected = game
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                RemoteGamePicture(pictures: tool.pictures, game: game)
                Text(Texts.inOrder(game.title)).font(.subheadline).foregroundStyle(palette.fg).lineLimit(2).padding(.top, 4)
                Hint(Texts.listOf([game.console?.label, game.drive]), maxLines: 1)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu {
            IconMenuItem(t("Mount and play"), .play) { tool.mount(game, plays: true) }.disabled(tool.isBusy)
            IconMenuItem(t("Mount"), .disc3) { tool.mount(game, plays: false) }.disabled(tool.isBusy)
            IconMenuItem(t("Copy path"), .copy) { FileActions.copy(game.path) }
        }
    }
}

/// The picture in the format of the XMB, or a symbol.
private struct RemoteGamePicture: View {
    let pictures: GamePictures?
    let game: ConsoleGame
    @State private var loaded: CGImage?

    var body: some View {
        let picture = loaded ?? pictures?.find(game)
        ZStack {
            palette.plate
            if let picture {
                Image(decorative: picture, scale: 1).resizable().interpolation(.high).scaledToFit()
            } else {
                IconView(game.console == nil ? .disc3 : .gamepad2, size: 30).foregroundStyle(palette.fgMuted)
            }
        }
        .aspectRatio(320 / 176, contentMode: .fit)
        .clipShape(.rect(cornerRadius: Metrics.controlCorner))
        .accessibilityHidden(true)
        .task(id: "\(pictures?.round ?? -1) \(game.picture)") { if let picture = await pictures?.load(game) { loaded = picture } }
    }
}

private struct RemoteGameDetails: View {
    let tool: WebManTool
    let game: ConsoleGame
    @State private var isCopied = false

    var body: some View {
        HStack(spacing: 14) {
            RemoteGamePicture(pictures: tool.pictures, game: game).frame(width: 132)
            VStack(alignment: .leading, spacing: 3) {
                Text(Texts.inOrder(game.title)).font(.headline).foregroundStyle(palette.fg)
                Hint(Texts.listOf([game.console?.label, game.titleId]))
            }
        }
        PrimaryButton(t("Mount and play"), icon: .play, enabled: !tool.isBusy, isWide: true) { tool.mount(game, plays: true) }
        SecondaryButton(t("Mount"), icon: .disc3, enabled: !tool.isBusy, isWide: true) { tool.mount(game, plays: false) }
        HStack(spacing: 4) {
            DetailList(rows: [DetailRow(label: t("Path"), value: game.path)]).frame(maxWidth: .infinity, alignment: .leading)
            // The message of the app about the copy lies behind this window.
            IconAction(isCopied ? .check : .copy, t("Copy path"), tint: isCopied ? palette.ok : nil) {
                FileActions.copy(game.path)
                isCopied = true
            }
        }
    }
}

// MARK: The commands

private struct RemoteCommandList: View {
    let tool: WebManTool
    let width: CGFloat
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.gap) {
            GroupTitle(t("Quick commands"))
            TileGrid(WebManCommands.mostUsed, columns: columns) { RemoteCommandTile(tool: tool, command: $0) }
            ForEach(WebManTopic.allCases, id: \.self) { topic in
                GroupTitle(topic.title)
                ListCard {
                    ForEach(Array(WebManCommands.all.filter { $0.topic == topic }.enumerated()), id: \.element.id) { i, command in
                        if i > 0 { RowDivider() }
                        RemoteCommandRow(command: command) { tool.choose(command) }
                    }
                }
            }
        }
        .disabled(tool.isBusy)
        .opacity(tool.isBusy ? 0.5 : 1)
        GroupTitle(t("Web interface"))
        ListCard {
            ForEach(WebManPage.allCases, id: \.self) { page in
                if page != WebManPage.allCases.first { RowDivider() }
                CardRow(page.title, "", iconOf(page), trailing: .externalLink) { tool.open(page) }
            }
        }
    }

    /// Three columns, or less when the words are long.
    private var columns: Int {
        let tile = WordWidth.longest(WebManCommands.mostUsed.map(\.label), .subheadline, textSize) + 2 * RemoteCommandTile.margin
        return min(3, max(1, Int((width + Metrics.gap) / (tile + Metrics.gap))))
    }

    private func iconOf(_ page: WebManPage) -> AppIcon {
        switch page {
        case .setup: .settings2
        case .start: .globe
        case .celsius, .fahrenheit: .thermometer
        }
    }
}

private struct RemoteCommandTile: View {
    /// Room at both sides of the text.
    static let margin: CGFloat = 6

    let tool: WebManTool
    let command: WebManCommand

    var body: some View {
        Button { tool.choose(command) } label: {
            VStack(spacing: 8) {
                RemoteCommandIcon(command: command, size: 24)
                Text(command.label).font(.subheadline.weight(.medium)).foregroundStyle(palette.fg).multilineTextAlignment(.center).lineLimit(3)
            }
            .padding(.horizontal, Self.margin)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 84, maxHeight: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(RowButtonStyle())
        .cardFrame()
    }
}

private struct RemoteCommandRow: View {
    let command: WebManCommand
    let action: () -> Void

    var body: some View {
        ListRow(
            command.label, text: command.description, maxTextLines: 4, leading: { RemoteCommandIcon(command: command, size: 22) },
            trailing: { if !command.inputs.isEmpty { IconView(.chevronRight, size: 18).foregroundStyle(palette.fgMuted) } }, action: action
        )
    }
}

/// Commands that ask first have their own color, because they end games or turn the console off.
private struct RemoteCommandIcon: View {
    let command: WebManCommand
    let size: CGFloat

    var body: some View { IconView(command.icon, size: size).foregroundStyle(command.question == nil ? palette.accentText : palette.warn) }
}

private struct RemoteCommandForm: View {
    let tool: WebManTool
    let form: WebManTool.Form

    var body: some View {
        let command = form.command
        Hint(command.description)
        ForEach(command.inputs.indices, id: \.self) { i in
            let input = command.inputs[i]
            TextInput(
                input.label, text: Binding { form.values[i] } set: { form.change(i, $0) }, placeholder: input.placeholder, error: form.errors[i], isCode: true,
                keyboard: input.kind == .consolePath ? .asciiCapable : .URL
            )
        }
        PrimaryButton(command.sendLabel, icon: command.icon, enabled: !tool.isBusy, isWide: true) { tool.submit(form) }
    }
}

private extension WebManCommand {
    var icon: AppIcon {
        switch id {
        case "play": .play
        case "unmount": .circleX
        case "eject": .eject
        case "insert": .disc3
        case "exit": .logOut
        case "reload": .rotateCcw
        case "record": .film
        case "music": .volume2
        case "refresh", "restart-scan": .folderSync
        case "info": .tv
        case "browser": .globe
        case "download-package", "download-file": .download
        case "install-address": .cloudDownload
        case "install-package": .packagePlus
        case "install-theme": .palette
        case "shutdown": .powerOff
        case "restart", "reboot-hard": .power
        case "restart-version": .info
        default: .refreshCw
        }
    }
}
