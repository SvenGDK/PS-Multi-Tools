import SwiftUI

private struct PageWidthKey: EnvironmentKey { static let defaultValue: CGFloat = 0 }

extension EnvironmentValues {
    /// Width of the page. Pages choose the number of their columns with it.
    var pageWidth: CGFloat {
        get { self[PageWidthKey.self] }
        set { self[PageWidthKey.self] = newValue }
    }
}

/// Title bar and background of a page.
struct PageFrame<Content: View, Actions: View>: View {
    private let title: String
    private let isMain: Bool
    private let actions: Actions
    private let content: Content
    @State private var width: CGFloat = 0

    /// - Parameter isMain: A page of the main menu has a large title.
    init(_ title: String, isMain: Bool = false, @ViewBuilder content: () -> Content, @ViewBuilder actions: () -> Actions = { EmptyView() }) {
        self.title = title
        self.isMain = isMain
        self.actions = actions()
        self.content = content()
    }

    var body: some View {
        ZStack {
            palette.background.ignoresSafeArea()
            if width > 0 { content.environment(\.pageWidth, width) }
        }
        // With a lower limit, the size only depends on the window. Without it, content that needs more room would make the page wider, get another form with this width
        // and make the page smaller again, without an end.
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(isMain ? .large : .inline)
        .toolbar { ToolbarItemGroup(placement: .topBarTrailing) { actions } }
        .opensDroppedFiles()
    }
}

/// Content that scrolls as one piece, with the usual margins.
struct ScrollContent<Content: View>: View {
    private let maxWidth: CGFloat
    private let insets: EdgeInsets
    private let content: Content

    init(maxWidth: CGFloat = Metrics.column, leading: CGFloat = Metrics.edge, trailing: CGFloat = Metrics.edge, @ViewBuilder content: () -> Content) {
        self.maxWidth = maxWidth
        insets = EdgeInsets(top: 6, leading: leading, bottom: 20, trailing: trailing)
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.gap) { content }
                .frame(maxWidth: maxWidth, alignment: .leading)
                .padding(insets)
                .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
    }
}

/// The page of a tool. On wide screens the inputs stand on the left and the progress and result on the right, on narrow ones below each other.
///
///     ToolPage(tool) { cards with the inputs } side: { a preview or list } actions: { buttons of the title bar }
struct ToolPage<Content: View, Side: View, Actions: View>: View {
    private let tool: Tool
    private let hasPanel: Bool
    private let content: Content
    private let side: Side
    private let actions: Actions

    /// - Parameters:
    ///   - hasPanel: False when the page shows progress, result and log itself.
    ///   - side: More content for the right column, for example a preview or a list.
    init(_ tool: Tool, hasPanel: Bool = true, @ViewBuilder content: () -> Content, @ViewBuilder side: () -> Side = { EmptyView() }, @ViewBuilder actions: () -> Actions = { EmptyView() }) {
        self.tool = tool
        self.hasPanel = hasPanel
        self.content = content()
        self.side = side()
        self.actions = actions()
    }

    var body: some View {
        PageFrame(tool.info.name) { ToolColumns(tool: tool, hasPanel: hasPanel, hasSide: Side.self != EmptyView.self, content: content, side: side) } actions: { actions }
    }
}

private struct ToolColumns<Content: View, Side: View>: View {
    let tool: Tool
    let hasPanel: Bool
    let hasSide: Bool
    let content: Content
    let side: Side
    @Environment(\.pageWidth) private var width

    var body: some View {
        let isWide = width >= Metrics.widePage && ((hasPanel && tool.hasPanel) || hasSide)
        ScrollViewReader { reader in
            HStack(alignment: .top, spacing: 0) {
                // The inputs have the same place in both forms of the page, so an open card stays open when the user unfolds or turns the device.
                ScrollContent(maxWidth: isWide ? .infinity : Metrics.column, trailing: isWide ? Metrics.gap / 2 : Metrics.edge) {
                    Hint(tool.info.summary)
                    content
                    if !isWide { output }
                }
                if isWide { ScrollContent(maxWidth: .infinity, leading: Metrics.gap / 2) { output } }
            }
            .onChange(of: tool.job?.id) { if tool.job?.kind != .short { show(reader) } }
            .onChange(of: tool.result?.id) { if tool.result?.isEmpty == false { show(reader) } }
        }
    }

    @ViewBuilder
    private var output: some View {
        if hasPanel { JobPanel(tool: tool).id("panel") }
        side
    }

    /// The page moves to a new job and to its result.
    private func show(_ reader: ScrollViewProxy) {
        guard hasPanel else { return }
        Keyboard.close()
        // The panel gets its size with the next frame.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { withAnimation(.snappy) { reader.scrollTo("panel", anchor: .bottom) } }
    }
}

@MainActor
enum Keyboard {
    static func close() { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
}

/// The page of a tool with a list that can have very many rows. Wide screens show it beside the cards, narrow ones below them.
///
///     ListPage(tool, hasList: !rows.isEmpty) { cards } list: { ForEach(rows) { ... } } bar: { buttons at the bottom } actions: { ... }
struct ListPage<Content: View, Rows: View, Bar: View, Actions: View>: View {
    private let tool: Tool
    private let hasList: Bool
    private let content: Content
    private let rows: () -> Rows
    private let bar: Bar
    private let actions: Actions

    /// - Parameter list: The rows. Only the visible ones are built, so give every row an ID that does not change.
    init(_ tool: Tool, hasList: Bool, @ViewBuilder content: () -> Content, @ViewBuilder list: @escaping () -> Rows, @ViewBuilder bar: () -> Bar = { EmptyView() }, @ViewBuilder actions: () -> Actions = { EmptyView() }) {
        self.tool = tool
        self.hasList = hasList
        self.content = content()
        rows = list
        self.bar = bar()
        self.actions = actions()
    }

    var body: some View {
        PageFrame(tool.info.name) { ListColumns(tool: tool, hasList: hasList, content: content, rows: rows).safeAreaInset(edge: .bottom, spacing: 0) { bar } } actions: { actions }
    }
}

private struct ListColumns<Content: View, Rows: View>: View {
    let tool: Tool
    let hasList: Bool
    let content: Content
    let rows: () -> Rows
    @Environment(\.pageWidth) private var width

    var body: some View {
        let isWide = width >= Metrics.widePage && (hasList || tool.hasPanel)
        ScrollViewReader { reader in
            HStack(alignment: .top, spacing: 0) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        VStack(alignment: .leading, spacing: Metrics.gap) {
                            Hint(tool.info.summary)
                            content
                        }
                        .padding(.bottom, Metrics.gap)
                        if !isWide { list }
                    }
                    .frame(maxWidth: isWide ? .infinity : Metrics.column)
                    .padding(EdgeInsets(top: 6, leading: Metrics.edge, bottom: 20, trailing: isWide ? Metrics.gap / 2 : Metrics.edge))
                    .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
                if isWide {
                    ScrollView { LazyVStack(alignment: .leading, spacing: 0) { list }.padding(EdgeInsets(top: 6, leading: Metrics.gap / 2, bottom: 20, trailing: Metrics.edge)) }
                        .scrollDismissesKeyboard(.interactively)
                }
            }
            .onChange(of: tool.job?.id) { if tool.job?.kind != .short { show(reader, "panel") } }
            .onChange(of: tool.result?.id) { if tool.result?.isEmpty == false { show(reader, "panel") } }
            .onChange(of: hasList) { if hasList { show(reader, "list") } }
        }
    }

    @ViewBuilder
    private var list: some View {
        JobPanel(tool: tool).padding(.bottom, tool.hasPanel ? Metrics.gap : 0).id("panel")
        if hasList {
            Color.clear.frame(height: 0).id("list")
            rows()
        }
    }

    private func show(_ reader: ScrollViewProxy, _ part: String) {
        Keyboard.close()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { withAnimation(.snappy) { reader.scrollTo(part, anchor: .top) } }
    }
}

extension View {
    /// Draws one card behind several rows of a long list, so only the visible rows are built.
    func cardPart(isFirst: Bool, isLast: Bool) -> some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: isFirst ? Metrics.corner : 0, bottomLeadingRadius: isLast ? Metrics.corner : 0, bottomTrailingRadius: isLast ? Metrics.corner : 0, topTrailingRadius: isFirst ? Metrics.corner : 0)
        return frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.bgCard, in: shape)
            .clipShape(shape)
            .overlay(alignment: .bottom) { if !isLast { RowDivider() } }
            .overlay { shape.strokeBorder(palette.line) }
            // The borders of two rows lie on each other.
            .padding(.top, isFirst ? 0 : -1)
    }
}
