import SwiftUI

private struct ShowsPanelInsideKey: EnvironmentKey { static let defaultValue = true }

private struct MoveToPartKey: EnvironmentKey { static let defaultValue: @MainActor (String) -> Void = { _ in } }

private extension EnvironmentValues {
    /// False on wide pages, where progress and result stand beside the inputs.
    var showsPanelInside: Bool {
        get { self[ShowsPanelInsideKey.self] }
        set { self[ShowsPanelInsideKey.self] = newValue }
    }
}

extension EnvironmentValues {
    /// Moves an ``InlinePanelPage`` to the part with this ID.
    var moveToPart: @MainActor (String) -> Void {
        get { self[MoveToPartKey.self] }
        set { self[MoveToPartKey.self] = newValue }
    }
}

/// The page of a tool that shows progress and result right below the button of the job, at its ``PanelPlace``. On wide screens they stand beside the inputs.
struct InlinePanelPage<Content: View>: View {
    private let tool: Tool
    private let content: Content

    init(_ tool: Tool, @ViewBuilder content: () -> Content) {
        self.tool = tool
        self.content = content()
    }

    var body: some View { PageFrame(tool.info.name) { InlinePanelColumns(tool: tool, content: content) } }
}

private struct InlinePanelColumns<Content: View>: View {
    let tool: Tool
    let content: Content
    @Environment(\.pageWidth) private var width

    var body: some View {
        let isWide = width >= Metrics.widePage && tool.hasPanel
        ScrollViewReader { reader in
            HStack(alignment: .top, spacing: 0) {
                // The inputs have the same place in both forms of the page, so an open card stays open when the user unfolds or turns the device.
                ScrollContent(maxWidth: isWide ? .infinity : Metrics.column, trailing: isWide ? Metrics.gap / 2 : Metrics.edge) {
                    Hint(tool.info.summary)
                    content.environment(\.showsPanelInside, !isWide)
                }
                if isWide { ScrollContent(maxWidth: .infinity, leading: Metrics.gap / 2) { JobPanel(tool: tool).id(PanelPlace.id) } }
            }
            .environment(\.moveToPart) { id in
                // The part gets its new size with the next frame.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { withAnimation(.snappy) { reader.scrollTo(id, anchor: .top) } }
            }
            .movesToPanel(of: tool, reader)
        }
    }
}

/// The place of progress and result in an ``InlinePanelPage``.
struct PanelPlace: View {
    static let id = "panel"

    let tool: Tool
    @Environment(\.showsPanelInside) private var isShown

    var body: some View { if isShown { JobPanel(tool: tool).id(Self.id) } }
}

extension View {
    /// The page moves to the progress of a longer job and to its result, but only as far as it is necessary.
    func movesToPanel(of tool: Tool, _ reader: ScrollViewProxy, isOn: Bool = true) -> some View {
        let show = {
            if !isOn { return }
            Keyboard.close()
            // The panel gets its size with the next frame.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { withAnimation(.snappy) { reader.scrollTo(PanelPlace.id) } }
        }
        return onChange(of: tool.job?.id) { if tool.job?.kind != .short { show() } }
            .onChange(of: tool.result?.id) { if tool.result?.isEmpty == false { show() } }
    }

    /// Pulling a list of the console down reads it again. Before the first visit there is no list, so nothing happens then.
    @ViewBuilder
    func pullToRefresh(_ isOn: Bool, _ read: @escaping @MainActor () async -> Void) -> some View { if isOn { refreshable { await read() } } else { self } }

    /// A list that reaches the usual margins of a page with one column.
    func listMargins(isWide: Bool = false, leading: CGFloat = Metrics.edge, trailing: CGFloat = Metrics.edge) -> some View {
        frame(maxWidth: isWide ? .infinity : Metrics.column, alignment: .leading)
            .padding(EdgeInsets(top: 6, leading: leading, bottom: 20, trailing: trailing))
            .frame(maxWidth: .infinity)
    }
}

/// Buttons that stay at the bottom of a page, for example to save changes. The text stands above them when there is no room beside them.
struct ChangesBar<Buttons: View>: View {
    private let text: String
    private let isShown: Bool
    private let buttons: Buttons
    @Environment(\.verticalSizeClass) private var height
    @State private var hasKeyboard = false

    /// - Parameter isShown: False while there is nothing to save. The bar is part of the page all the same, because it has to know about the keyboard before.
    init(_ text: String, isShown: Bool = true, @ViewBuilder buttons: () -> Buttons) {
        self.text = text
        self.isShown = isShown
        self.buttons = buttons()
    }

    var body: some View {
        VStack(spacing: 0) {
            // When a phone lies on its side, the keyboard leaves no room for the bar and the field together.
            if isShown && (height != .compact || !hasKeyboard) { bar }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in hasKeyboard = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in hasKeyboard = false }
    }

    private var bar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                message.frame(minWidth: 90, idealWidth: 100, maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 8) { buttons }
            }
            VStack(alignment: .trailing, spacing: 8) {
                message.frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 8) { buttons }
            }
        }
        .padding(.horizontal, Metrics.edge)
        .padding(.vertical, 10)
        .background { palette.solid.overlay(palette.bgCard).ignoresSafeArea(edges: .bottom) }
        .overlay(alignment: .top) { RowDivider() }
    }

    private var message: some View { Text(Texts.inOrder(text)).font(.subheadline).foregroundStyle(palette.fg).fixedSize(horizontal: false, vertical: true) }
}

/// Cards in columns of the same width. Every card goes to the column that ends first, because the cards have very different heights.
struct CardColumns: Layout {
    let columns: Int

    private func arrange(_ subviews: Subviews, _ width: CGFloat) -> (places: [CGPoint], column: CGFloat, height: CGFloat) {
        let column = max(0, (width - CGFloat(columns - 1) * Metrics.gap) / CGFloat(columns))
        var ends = [CGFloat](repeating: 0, count: columns)
        var places: [CGPoint] = []
        for view in subviews {
            let next = ends.indices.min { ends[$0] < ends[$1] } ?? 0
            places.append(CGPoint(x: CGFloat(next) * (column + Metrics.gap), y: ends[next]))
            ends[next] += view.sizeThatFits(ProposedViewSize(width: column, height: nil)).height + Metrics.gap
        }
        return (places, column, max(0, (ends.max() ?? 0) - Metrics.gap))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        return CGSize(width: width, height: arrange(subviews, width).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (places, column, _) = arrange(subviews, bounds.width)
        for (view, place) in zip(subviews, places) {
            view.place(at: CGPoint(x: bounds.minX + place.x, y: bounds.minY + place.y), proposal: ProposedViewSize(width: column, height: nil))
        }
    }
}
