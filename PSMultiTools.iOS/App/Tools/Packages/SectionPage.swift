import SwiftUI

/// "Files (1,234)" for a section with rows.
func countedName(_ name: String, _ count: Int) -> String { "\(name) (\(Texts.number(count)))" }

/// The content of a page with a head and several sections. The names of the sections stay in sight while the rows of the open one scroll.
/// Tablets and phones that lie on their side show the head beside them.
///
///     SectionPage(tool, names: names, selected: $index) { cards at the start of the page } pinned: { the search of the open section } rows: { ForEach(rows) { ... } }
struct SectionPage<Head: View, Pinned: View, Rows: View>: View {
    /// The sections use the full width of an upright tablet: a head beside them would leave most of its column empty.
    private static var widePage: CGFloat { 840 }

    private let tool: Tool
    private let names: [String]
    @Binding private var selected: Int
    private let isSearching: Bool
    private let place: ListPlace
    private let head: Head
    private let pinned: Pinned
    private let rows: () -> Rows
    @Environment(\.pageWidth) private var width
    @Environment(\.verticalSizeClass) private var height
    /// The names stand at the upper end, and the rows go on behind them.
    @State private var isScrolled = false

    /// - Parameters:
    ///   - isSearching: The user has typed something into the search. The page moves the results into view, because the keyboard needs the lower half.
    ///   - place: Changes when the section shows other rows, for example the ones of another folder.
    ///   - pinned: A line that stays below the names, for example a search.
    ///   - rows: The rows of the open section. Only the visible ones are built, so give every row an ID that does not change.
    init(
        _ tool: Tool, names: [String], selected: Binding<Int>, isSearching: Bool = false, place: ListPlace = ListPlace(),
        @ViewBuilder head: () -> Head, @ViewBuilder pinned: () -> Pinned = { EmptyView() }, @ViewBuilder rows: @escaping () -> Rows
    ) {
        self.tool = tool
        self.names = names
        _selected = selected
        self.isSearching = isSearching
        self.place = place
        self.head = head()
        self.pinned = pinned()
        self.rows = rows
    }

    var body: some View {
        let isWide = width >= (height == .compact ? Metrics.widePage : Self.widePage)
        ScrollViewReader { reader in
            Group {
                if isWide { wide } else { narrow }
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: tool.job?.id) { if tool.job?.kind != .short { show(reader, "panel") } }
            .onChange(of: tool.result?.id) { if tool.result?.isEmpty == false { show(reader, "panel") } }
            // Another section starts at its first row.
            .onChange(of: selected) { if isScrolled { move(reader, "rows") } }
            .onChange(of: isSearching) { if isSearching && !isScrolled { move(reader, "rows") } }
            // The user has turned or folded the device while looking at the rows.
            .onChange(of: isWide) { if isScrolled { move(reader, "rows") } }
            .onChange(of: place) { old, new in
                if old.list != new.list { return }
                if let row = new.row { move(reader, row, .center) } else if isScrolled { move(reader, "rows") }
            }
        }
    }

    private var narrow: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                VStack(alignment: .leading, spacing: Metrics.gap) { head }.padding(.bottom, Metrics.gap)
                panel
                start
                Section { rows() } header: {
                    header(Metrics.edge)
                        .background { if isScrolled { PinnedBackground() } }
                        // The names reach the edges of the screen.
                        .padding(.horizontal, -Metrics.edge)
                }
            }
            .padding(EdgeInsets(top: 6, leading: Metrics.edge, bottom: 20, trailing: Metrics.edge))
        }
    }

    private var wide: some View {
        HStack(alignment: .top, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Metrics.gap) { head }.padding(EdgeInsets(top: 6, leading: Metrics.edge, bottom: 20, trailing: Metrics.gap / 2))
            }
            .frame(width: width / 2.2)
            VStack(spacing: 0) {
                header(Metrics.gap / 2).padding(.trailing, Metrics.edge - Metrics.gap / 2)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        panel
                        start
                        rows()
                    }
                    .padding(EdgeInsets(top: 0, leading: Metrics.gap / 2, bottom: 20, trailing: Metrics.edge))
                }
            }
        }
    }

    private var panel: some View { JobPanel(tool: tool).padding(.bottom, tool.hasPanel ? Metrics.gap : 0).id("panel") }

    /// The place above the first row.
    private var start: some View { Color.clear.frame(height: 0).id("rows").onGeometryChange(for: Bool.self) { $0.frame(in: .scrollView).minY < -1 } action: { isScrolled = $0 } }

    private func header(_ edge: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTabs(names: names, selected: $selected, edge: edge)
            pinned.padding(.horizontal, edge)
        }
        .padding(.top, 4)
        .padding(.bottom, 8)
    }

    private func show(_ reader: ScrollViewProxy, _ part: String) {
        Keyboard.close()
        // The panel gets its size with the next frame.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { withAnimation(.snappy) { reader.scrollTo(part, anchor: .top) } }
    }

    private func move(_ reader: ScrollViewProxy, _ part: some Hashable, _ anchor: UnitPoint = .top) { DispatchQueue.main.async { reader.scrollTo(part, anchor: anchor) } }
}

/// The names of the sections of a page. The line scrolls to the side when they need more room.
struct SectionTabs: View {
    let names: [String]
    @Binding var selected: Int
    /// Space at both ends.
    var edge: CGFloat = 0
    @Environment(\.pageWidth) private var width

    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) { ForEach(names.indices, id: \.self) { i in Chip(names[i], isSelected: i == selected) { selected = i }.id(i) } }.padding(.horizontal, edge)
            }
            .onChange(of: selected) { withAnimation(.snappy) { reader.scrollTo(selected, anchor: .center) } }
            // The name could be out of sight after the user has turned or folded the device.
            .onChange(of: width, initial: true) { reader.scrollTo(selected, anchor: .center) }
        }
        .frame(minHeight: 44)
    }
}
