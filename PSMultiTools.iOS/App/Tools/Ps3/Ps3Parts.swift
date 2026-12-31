import SwiftUI

extension StorageFolder {
    /// Runs a job that fills the folder with this name. When the job fails or is cancelled, nothing is left of a folder that is new.
    func fill<T>(_ name: String, _ work: (StorageFolder) throws -> T) throws -> T {
        let isNew = try find(name) == nil
        let target = try folder(name)
        do {
            return try work(target)
        } catch {
            if isNew { quietly { try target.delete() } }
            throw error
        }
    }
}

extension Tool {
    /// Takes away what the last job has left on the page.
    func clearResult() {
        result = nil
        log.clear()
    }
}

/// The way to webMAN MOD, for both tools that talk to it.
enum Ps3Web {
    /// Only tests change it.
    static var port = WebManClient.defaultPort

    static func client(_ host: String) -> WebManClient { WebManClient(host: host, port: port) }
}

/// Runs blocking work without a job, for questions to a console that the user has not asked for. It ends when the task is cancelled.
func askQuietly<T>(_ work: @escaping (Operation) throws -> T) async throws -> T {
    let operation = Operation()
    return try await withTaskCancellationHandler {
        try await inBackgroundThrowing { try work(operation) }
    } onCancel: {
        DispatchQueue.global().async { operation.cancel() }
    }
}

/// Progress and result at the lower edge of a page that is one long list, so they are visible at every position of the list. The log comes along when it tells more
/// than the result.
struct JobDock: View {
    let tool: Tool
    @State private var height: CGFloat = 0
    @Environment(\.verticalSizeClass) private var heightClass

    var body: some View {
        let job = tool.job.flatMap { $0.isActive ? $0 : nil }
        let result = tool.result.flatMap { $0.isEmpty ? nil : $0 }
        if job != nil || result != nil {
            // A phone that lies on its side has little room for the list.
            let most: CGFloat = heightClass == .compact ? 150 : 300
            // A short job shows nothing at first, so the dock does not appear for a moment only.
            let isVisible = height > 1
            ScrollView {
                VStack(alignment: .leading, spacing: Metrics.gap) {
                    if let job { ProgressCard(job: job) { tool.cancel() } }
                    if let result { ResultCard(result: result) { tool.result = nil } }
                    if tool.log.lines.count > 1 { LogCard(log: tool.log) }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
                .frame(maxWidth: Metrics.column)
                .padding(.horizontal, Metrics.edge)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: isVisible ? min(height + 20, most) : 0)
            .background(palette.bgSunken, ignoresSafeAreaEdges: isVisible ? .bottom : [])
            .overlay(alignment: .top) { if isVisible { RowDivider() } }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("job-panel")
        }
    }
}

/// The content of a window that slides up, with a title and a button that closes it.
struct SlidingPage<Content: View>: View {
    private let title: String
    private let content: Content
    @Environment(\.dismiss) private var dismiss

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Metrics.gap) { content }.padding(Metrics.edge)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(palette.solid)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(t("Close")) { dismiss() } } }
        }
        .themed
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

/// An entry of a menu with an icon of the app.
struct IconMenuItem: View {
    private let text: String
    private let icon: AppIcon
    private let isDangerous: Bool
    private let action: () -> Void

    init(_ text: String, _ icon: AppIcon, isDangerous: Bool = false, action: @escaping () -> Void) {
        self.text = text
        self.icon = icon
        self.isDangerous = isDangerous
        self.action = action
    }

    var body: some View {
        Button(role: isDangerous ? .destructive : nil, action: action) { Label { Text(text) } icon: { Image(icon: icon) } }
    }
}

/// Tells how much room texts need, so a page can choose its columns and no word breaks in the middle.
enum WordWidth {
    /// The width of the longest word in the bold letters of buttons.
    static func longest(_ texts: [String], _ style: UIFont.TextStyle, _ size: DynamicTypeSize) -> CGFloat {
        let usual = UIFont.preferredFont(forTextStyle: style, compatibleWith: UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(size)))
        let font = UIFont.systemFont(ofSize: usual.pointSize, weight: .semibold)
        return texts.flatMap { $0.components(separatedBy: " ") }.map { ($0 as NSString).size(withAttributes: [.font: font]).width.rounded(.up) }.max() ?? 0
    }
}
