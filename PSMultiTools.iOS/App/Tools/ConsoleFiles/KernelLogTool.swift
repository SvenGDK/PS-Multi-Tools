import SwiftUI

/// Shows the kernel log of a PS5 live. The connection stays open until the user ends it, also while they look at other pages.
@MainActor @Observable
final class KernelLogTool: Tool {
    /// The programs of the console that send the log.
    enum Source: CaseIterable {
        case etaHen, klogsrv, other

        var port: Int? {
            switch self {
            case .etaHen: KernelLogReader.etahenPort
            case .klogsrv: KernelLogReader.klogsrvPort
            case .other: nil
            }
        }

        var label: String {
            switch self {
            case .etaHen: "etaHEN (\(KernelLogReader.etahenPort))"
            case .klogsrv: "klogsrv (\(KernelLogReader.klogsrvPort))"
            case .other: t("Other port")
            }
        }

        static func of(_ port: Int) -> Source { allCases.first { $0.port == port } ?? .other }
    }

    /// A line that the user has tapped.
    struct ChosenLine: Identifiable {
        let id = UUID()
        let text: String
    }

    nonisolated static let id = "ps5.log"
    private nonisolated static let portKey = "ps5.log.port"
    private nonisolated static let priorityKey = "ps5.log.priority"
    private nonisolated static let tag = Pattern("\\[[^\\[\\],]{2,40}\\]")

    let console = ConsoleState(.ps5)
    private(set) var port: Int
    private(set) var portError: String?
    private(set) var source: Source

    /// Host and port of the open connection.
    @ObservationIgnored private var connected: (host: String, port: Int)?
    /// The port of the next connection, when another page has asked for it during a connection.
    @ObservationIgnored private var nextPort: Int?

    @ObservationIgnored private let kernel: KernelLog
    /// The lines for the page.
    let feed: KernelLogFeed
    let style = KernelLogStyle()
    private(set) var connection = LogConnection.none
    /// The state of the connection in words.
    private(set) var stateText = ""
    @ObservationIgnored private var watchers: [Closeable] = []

    private(set) var showOnly = ""
    private(set) var hide = ""
    private(set) var hidesPriority: Bool
    @ObservationIgnored private var filterChange: Task<Void, Never>?

    var isFilterOpen = false
    /// The options stand beside the lines on very wide pages. Narrow ones open a window for them.
    private(set) var hasOptionsBeside = true
    var isOptionsOpen = false
    var isAddressOpen = false
    var chosen: ChosenLine?

    /// The list shows the newest lines until the user scrolls up.
    var follows = true
    /// Where the user has scrolled to. The page starts there when they come back.
    @ObservationIgnored var place: KernelLogPlace?
    @ObservationIgnored private var isVeryWide = false

    override init(_ info: ToolInfo) {
        let settings = AppHost.shared.settings
        let port = settings.value(Self.portKey)?.toInt() ?? KernelLogReader.etahenPort
        let hidesPriority = settings.value(Self.priorityKey) != "show"
        let kernel = KernelLog()
        kernel.filter = LogFilter(hidesPriority: hidesPriority)
        self.port = port
        source = .of(port)
        self.hidesPriority = hidesPriority
        self.kernel = kernel
        feed = KernelLogFeed(kernel)
        super.init(info)
        let read = { [weak self] in DispatchQueue.main.async { MainActor.assumeIsolated { self?.readState() } } }
        watchers = [kernel.connection.observe { _ in read() }, kernel.stateText.observe { _ in read() }]
        readState()
    }

    override var page: AnyView { AnyView(KernelLogPage(tool: self)) }

    /// Opens the page and connects.
    static func show(_ port: Int? = nil) {
        AppHost.shared.openTool(id)
        let tools = AppHost.shared.tools
        (tools.find(id).map(tools.page) as? KernelLogTool)?.connect(port: port)
    }

    private func readState() {
        connection = kernel.connection.value
        stateText = kernel.stateText.value
    }

    // MARK: The connection

    func setPort(_ value: Int) {
        port = value
        portError = nil
        AppHost.shared.settings.setValue(Self.portKey, value > 0 ? String(value) : nil)
    }

    func choose(_ value: Source) {
        if value != source { setPort(value.port ?? 0) }
        source = value
    }

    /// Connects, for example after the start of a payload. An open connection stays, unless it goes to another port than the wanted one.
    func connect(port: Int? = nil) {
        if isBusy {
            guard let port, connected?.host != console.host || connected?.port != port else { return }
            nextPort = port
            cancel()
            return
        }
        if let port {
            setPort(port)
            source = .of(port)
        }
        open()
    }

    private func open() {
        let address = console.require(), target = port
        portError = HostNames.isValidPort(target) ? nil : t("Enter a port from 1 to 65535.")
        guard let host = address?.host, portError == nil else {
            isAddressOpen = true
            return
        }
        isAddressOpen = false
        follows = true
        connected = (host, target)
        let kernel = kernel
        launch { [self] in
            await perform(info.name, kind: .console) { operation in
                try operation.begin(t("Connecting to {0}:{1}", host, String(target)))
                let status = kernel.stateText.observe { text in if kernel.connection.value == .connected { quietly { try operation.begin(text) } } }
                defer { status.close() }
                do {
                    try kernel.run(host, target, operation)
                    return ToolResult(t("The console closed the connection"), state: .warning)
                } catch is CancellationException {
                    // The user ends the log this way, so nothing went wrong.
                    return ToolResult(t("Disconnected"))
                }
            }
            if result?.state == .good { result = nil }
            if let port = nextPort {
                nextPort = nil
                connect(port: port)
            }
        }
    }

    /// What went wrong with the last connection.
    var problem: String? { result.flatMap { $0.state == .bad ? $0.message : nil } }

    func openAddress() {
        result = nil
        isAddressOpen = true
    }

    // MARK: The filter

    func setShowOnly(_ value: String) {
        showOnly = value
        changeFilter()
    }

    func setHide(_ value: String) {
        hide = value
        changeFilter()
    }

    func setHidesPriority(_ value: Bool) {
        hidesPriority = value
        AppHost.shared.settings.setValue(Self.priorityKey, value ? nil : "show")
        changeFilter()
    }

    func showAll() {
        showOnly = ""
        hide = ""
        changeFilter()
    }

    private func changeFilter() {
        filterChange?.cancel()
        let filter = LogFilter(showOnly: showOnly, hide: hide, hidesPriority: hidesPriority), kernel = kernel
        filterChange = Task { [self] in
            // Every change goes through all lines, so it waits until the user stops typing.
            try? await Task.sleep(for: .milliseconds(250))
            if Task.isCancelled { return }
            follows = true
            await inBackground { kernel.filter = filter }
        }
    }

    var isFiltered: Bool { showOnly.isNotBlank || hide.isNotBlank }

    private static func wordsOf(_ text: String) -> [String] { text.unicodeScalars.split { [",", "\u{060C}", "\u{3001}", "\u{FF0C}"].contains($0) }.map { String($0).trim() }.filter { !$0.isEmpty } }

    static func has(_ text: String, _ word: String) -> Bool { wordsOf(text).contains { $0.equalsIgnoreCase(word) } }

    /// Adds a word to a list with commas, or takes it out.
    static func toggled(_ text: String, _ word: String) -> String {
        let words = wordsOf(text)
        return (has(text, word) ? words.filter { !$0.equalsIgnoreCase(word) } : words + [word]).joined(separator: ", ")
    }

    /// The names in brackets at the start of most lines. A line without them offers its first word.
    static func tagsOf(_ line: String) -> [String] {
        let tags = Array(tag.findAll(line).map(\.value).distinct().prefix(6))
        if !tags.isEmpty { return tags }
        let first = line.split { " \t,".contains($0) }.first { word in word.count(where: \.isLetter) >= 3 }
        return first.map { [String($0).trimEnd(":.")] } ?? []
    }

    // MARK: The visible lines

    func copy() {
        let kernel = kernel
        launch {
            // Other apps get slow with a very long text, so of a long log only the newest lines are copied.
            let text = await inBackground { kernel.text() }
            FileActions.copy(text)
            let all = kernel.view.value.size, copied = text.utf8.count { $0 == 10 }
            if copied < all { AppHost.shared.toast(t("Copied: {0}", t(all, "{0} of {1} line", "{0} of {1} lines", copied, all))) }
        }
    }

    func save() {
        let output = AppHost.shared.output
        launch { [self] in
            if let file = await write({ try output.open().folder("Logs") }) { AppHost.shared.toast(t("The visible lines were saved."), t("Open folder")) { FileActions.showFolder(file) } }
        }
    }

    func share() { launch { [self] in if let file = await write({ TemporaryFiles.folder }) { FileActions.share([file]) } } }

    private func write(_ folder: @escaping () throws -> StorageFolder) async -> StorageFile? {
        let kernel = kernel
        do {
            return try await inBackgroundThrowing {
                let target = try folder()
                return try target.write(target.uniqueName(KernelLog.fileName())) { try kernel.save($0) }
            }
        } catch {
            AppHost.shared.toast(t("The log could not be saved. {0}", describe(error)))
            return nil
        }
    }

    func clear() {
        follows = true
        kernel.clear()
    }

    // MARK: The form of the page

    /// On a very wide page there is room for the fields of the filter from the beginning.
    func setVeryWide(_ value: Bool) {
        if value && !isVeryWide && feed.isEmpty { isFilterOpen = true }
        isVeryWide = value
        if value { isOptionsOpen = false }
    }

    func toggleOptions() { if isVeryWide { hasOptionsBeside.toggle() } else { isOptionsOpen = true } }
}

private struct KernelLogPage: View {
    let tool: KernelLogTool

    var body: some View { if tool.feed.isEmpty && tool.connection != .connected { AddressPage(tool: tool) } else { LogPage(tool: tool) } }
}

private struct AddressPage: View {
    let tool: KernelLogTool

    var body: some View { ToolPage(tool) { AppCard { AddressForm(tool: tool) } } }
}

private struct AddressForm: View {
    let tool: KernelLogTool

    var body: some View {
        ConsoleField(state: tool.console, enabled: !tool.isBusy)
        ChipChoice(selected: Binding { tool.source } set: { tool.choose($0) }, choices: KernelLogTool.Source.allCases, enabled: !tool.isBusy) { $0.label }
        if tool.source == .other { PortInput(t("Log port"), port: Binding { tool.port } set: { tool.setPort($0) }, error: tool.portError, enabled: !tool.isBusy) }
        Hint(t("Turn on Klog in the etaHEN toolbox under Services (port 9081), or send the klogsrv payload (port 3232). Then connect."))
        PrimaryButton(t("Connect"), icon: .plug, enabled: !tool.isBusy, isWide: true) { tool.connect() }
    }
}

private struct LogPage: View {
    @Bindable var tool: KernelLogTool

    var body: some View {
        PageFrame(tool.info.name) {
            LogContent(tool: tool)
        } actions: {
            BarAction(.listFilter, t("Filter")) { withAnimation(.snappy) { tool.isFilterOpen.toggle() } }.tint(tool.isFiltered || tool.isFilterOpen ? palette.accentText : palette.fgDim)
            BarAction(.slidersHorizontal, t("Options")) { withAnimation(.snappy) { tool.toggleOptions() } }
            LogMenu(tool: tool)
        }
        .window($tool.chosen) { LineSheet(tool: tool, line: $0.text).themed }
        .window(isPresented: $tool.isOptionsOpen) { SheetPage(title: t("Options")) { Options(tool: tool) }.themed }
        .window(isPresented: $tool.isAddressOpen) { SheetPage(title: t("IP address")) { AppCard { AddressForm(tool: tool) } }.themed }
    }
}

private struct LogMenu: View {
    let tool: KernelLogTool

    var body: some View {
        Menu { LogCommands(tool: tool) } label: { Image(icon: .ellipsisVertical) }.accessibilityLabel(t("More options"))
    }
}

private struct LogCommands: View {
    let tool: KernelLogTool

    var body: some View {
        // The filter can hide all lines, but they are still there.
        let hasLines = tool.feed.hasVisibleLines
        Section {
            command(t("Copy"), .copy) { tool.copy() }.disabled(!hasLines)
            command(t("Save"), .save) { tool.save() }.disabled(!hasLines)
            command(t(mark("button", "Share")), .share2) { tool.share() }.disabled(!hasLines)
            command(t("Clear"), .trash) { tool.clear() }.disabled(tool.feed.isEmpty)
        }
        if tool.connection == .none { command(t("IP address"), .router) { tool.openAddress() } }
    }

    private func command(_ text: String, _ icon: AppIcon, action: @escaping () -> Void) -> some View { Button(action: action) { Label { Text(text) } icon: { Image(icon: icon) } } }
}

private struct LogContent: View {
    /// From this width on, the options have room beside the lines.
    private static let veryWide: CGFloat = 960

    let tool: KernelLogTool
    @Environment(\.pageWidth) private var width

    var body: some View {
        let isVeryWide = width >= Self.veryWide
        VStack(spacing: 0) {
            StateRow(tool: tool)
            if tool.isFilterOpen { Filters(tool: tool, isWide: width >= Metrics.widePage) }
            HStack(spacing: 0) {
                Lines(tool: tool)
                if isVeryWide && tool.hasOptionsBeside {
                    ScrollView { VStack(alignment: .leading, spacing: Metrics.gap) { Options(tool: tool) }.padding(Metrics.gap) }.scrollDismissesKeyboard(.interactively).frame(width: 360)
                }
            }
        }
        .onChange(of: isVeryWide, initial: true) { tool.setVeryWide(isVeryWide) }
    }
}

/// The state of the connection, the number of lines and the button for the connection.
private struct StateRow: View {
    let tool: KernelLogTool

    var body: some View {
        let problem = tool.problem
        HStack(spacing: 10) {
            if tool.connection == .connecting {
                ProgressView().controlSize(.small).tint(palette.accent)
            } else {
                Circle().fill(tool.connection == .connected ? palette.ok : problem == nil ? palette.fgMuted : palette.bad).frame(width: 10, height: 10)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(Texts.inOrder(problem ?? tool.stateText)).font(.footnote).foregroundStyle(problem == nil ? palette.fg : palette.bad).fixedSize(horizontal: false, vertical: true)
                Hint(tool.feed.rows.lines.countText).monospacedDigit()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            if tool.connection == .none {
                LinkButton(t("Connect"), icon: .plug, enabled: !tool.isBusy) { tool.connect() }
            } else {
                LinkButton(t("Disconnect"), icon: .unplug, enabled: tool.job?.isStopping != true) { tool.cancel() }
            }
        }
        .padding(.horizontal, Metrics.edge)
        .padding(.vertical, 4)
        .frame(minHeight: 48)
    }
}

private struct Filters: View {
    let tool: KernelLogTool
    let isWide: Bool

    var body: some View {
        let layout = isWide ? AnyLayout(HStackLayout(alignment: .top, spacing: 10)) : AnyLayout(VStackLayout(spacing: 8))
        layout {
            input(t("Show only lines with"), t("Separate several words with commas"), Binding { tool.showOnly } set: { tool.setShowOnly($0) })
            input(t("Hide lines with"), "", Binding { tool.hide } set: { tool.setHide($0) })
        }
        .padding(EdgeInsets(top: 2, leading: Metrics.edge, bottom: 10, trailing: Metrics.edge))
    }

    private func input(_ label: String, _ help: String, _ text: Binding<String>) -> some View {
        TextInput(label, text: text, help: help, isCode: true) { if !text.wrappedValue.isEmpty { IconAction(.x, t("Clear")) { text.wrappedValue = "" } } }
    }
}

private struct Lines: View {
    let tool: KernelLogTool

    var body: some View {
        let rows = tool.feed.rows
        ZStack {
            KernelLogLines(
                rows: rows, look: tool.style.look, follows: tool.follows, place: tool.place, onColumns: { tool.feed.setColumns($0) }, onFollow: { tool.follows = $0 },
                onPlace: { tool.place = $0 }, onTap: { tool.chosen = KernelLogTool.ChosenLine(text: $0) }
            )
            .ignoresSafeArea(.container, edges: .bottom)
            if rows.lines.isEmpty { NoLines(tool: tool, lines: rows.lines) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { tool.style.background.ignoresSafeArea(.container, edges: .bottom) }
        .overlay(alignment: .bottomTrailing) {
            if !tool.follows && !rows.lines.isEmpty {
                Button { tool.follows = true } label: {
                    IconView(.arrowDown, size: 22).foregroundStyle(palette.fgOnAccent).frame(width: 50, height: 50).background(palette.accent, in: .circle).contentShape(.circle)
                }
                .buttonStyle(.plain)
                .shadow(color: .black.opacity(0.25), radius: 8, y: 3)
                .padding(Metrics.edge)
                .accessibilityLabel(t("Scrolls to the newest line"))
                .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.snappy, value: tool.follows)
    }
}

private struct NoLines: View {
    let tool: KernelLogTool
    let lines: LogView

    var body: some View {
        VStack {
            if lines.total == 0 {
                EmptyState(.scrollText, t("Waiting for the first data"))
            } else {
                EmptyState(.listFilter, lines.countText) { SecondaryButton(t("Show all"), icon: .list) { tool.showAll() } }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { palette.background.ignoresSafeArea(.container, edges: .bottom) }
    }
}

private struct Options: View {
    let tool: KernelLogTool

    var body: some View { KernelLogOptions(style: tool.style, hidesPriority: Binding { tool.hidesPriority } set: { tool.setHidesPriority($0) }) }
}

/// A whole line, and its words for the filter and the colors. That is easier than typing them.
private struct LineSheet: View {
    let tool: KernelLogTool
    let line: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let words = KernelLogTool.tagsOf(line)
        SheetPage(title: t("Kernel log")) {
            CodeText(line, color: palette.fg).padding(12).background(palette.bgSunken, in: .rect(cornerRadius: 10))
            SecondaryButton(t("Copy"), icon: .copy, isWide: true) {
                FileActions.copy(line)
                dismiss()
            }
            if !words.isEmpty {
                choice(t("Show only lines with"), words, { KernelLogTool.has(tool.showOnly, $0) }) { tool.setShowOnly(KernelLogTool.toggled(tool.showOnly, $0)) }
                choice(t("Hide lines with"), words, { KernelLogTool.has(tool.hide, $0) }) { tool.setHide(KernelLogTool.toggled(tool.hide, $0)) }
                choice(t("Colored words"), words, tool.style.hasColor, tool.style.toggle)
            }
        }
    }

    private func choice(_ title: String, _ words: [String], _ isOn: @escaping (String) -> Bool, _ onToggle: @escaping (String) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Hint(title)
            FlowRow { ForEach(words, id: \.self) { word in Chip(word, isSelected: isOn(word), icon: isOn(word) ? .check : nil) { onToggle(word) } } }.environment(\.layoutDirection, .leftToRight)
        }
    }
}
