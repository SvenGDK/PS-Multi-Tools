import SwiftUI

/// Work on many files, where a damaged one does not stop the others.
enum MediaJobs {
    /// The result of a job lists at most so many files. For more it names their folder.
    static let mostListed = 100

    /// Runs one step for each file and returns the names of the ones that failed. The log names the reasons. A single file reports its error itself.
    static func forEach<T>(_ files: [T], _ operation: Operation, name: (T) -> String, _ step: (T, Operation) throws -> Void) throws -> [String] {
        var failed: [String] = []
        for (index, file) in files.enumerated() {
            let part = operation.part(Double(index) / Double(files.count), Double(index + 1) / Double(files.count))
            do {
                if files.count > 1 { try part.report(0, 1, text: name(file)) }
                try autoreleasepool { try step(file, part) }
            } catch where !(error is CancellationException) && files.count > 1 {
                // Many messages name the file already.
                let reason = describe(error)
                operation.log(reason.contains(name(file)) ? reason : Texts.titled(name(file), reason))
                failed.append(name(file))
            }
        }
        return failed
    }

    /// The result of ``forEach(_:_:name:_:)``. It names the first files that failed.
    static func result(_ text: String, _ files: [StorageEntry], failed: [String]) -> ToolResult {
        if failed.isEmpty { return ToolResult(text, files: files) }
        let problem = t(failed.count, "{0} file failed: {1}. The log shows the reasons.", "{0} files failed: {1}. The log shows the reasons.", failed.count, Texts.firstOf(failed, most: 3))
        return files.isEmpty ? ToolResult(problem, state: .bad) : ToolResult(Texts.sentences(text, problem), state: .warning, files: files)
    }
}

/// Free names for many new files in one folder. This reads its content once, because that can take long on network drives.
final class FreeNames {
    private let folder: StorageFolder
    private var taken: Set<String>?

    init(_ folder: StorageFolder) { self.folder = folder }

    /// The name itself, or "name (2).ext" when the folder has a file with this name.
    func next(_ name: String) throws -> String {
        if taken == nil { taken = Set(try folder.list().map { $0.name.lowercased() }) }
        let (stem, ending) = FileNames.split(name)
        var number = 1
        while true {
            let next = number == 1 ? name : "\(stem) (\(number))\(ending)"
            if taken?.insert(next.lowercased()).inserted == true { return next }
            number += 1
        }
    }
}

/// A form with two parts. Wide pages show the second one next to the first, with the progress and the result below it.
struct FormPage<First: View, Second: View, Panel: View>: View {
    private static var panelId: String { "form-panel" }
    private let tool: Tool
    private let first: First
    private let second: Second
    private let panel: Panel

    /// - Parameter panel: Progress and result of the last job, when the page does not show them in the usual way.
    init(_ tool: Tool, @ViewBuilder first: () -> First, @ViewBuilder second: () -> Second, @ViewBuilder panel: () -> Panel) {
        self.tool = tool
        self.first = first()
        self.second = second()
        self.panel = panel()
    }

    var body: some View {
        ScrollViewReader { reader in
            ToolPage(tool, hasPanel: false) {
                first
                FormPart(isWide: false) { second }
            } side: {
                FormPart(isWide: true) { second }
                VStack(spacing: 0) { panel }.id(Self.panelId)
            }
            .onChange(of: tool.job?.id) { if tool.job?.kind != .short { show(reader) } }
            .onChange(of: tool.result?.id) { if tool.result?.isEmpty == false { show(reader) } }
        }
    }

    /// The page moves to a new job and to its result.
    private func show(_ reader: ScrollViewProxy) {
        Keyboard.close()
        // The panel gets its size with the next frame.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { withAnimation(.snappy) { reader.scrollTo(Self.panelId, anchor: .bottom) } }
    }
}

extension FormPage where Panel == JobPanel {
    init(_ tool: Tool, @ViewBuilder first: () -> First, @ViewBuilder second: () -> Second) { self.init(tool, first: first, second: second) { JobPanel(tool: tool) } }
}

/// Shows its content only on wide pages, or only on narrow ones.
private struct FormPart<Content: View>: View {
    let isWide: Bool
    @ViewBuilder let content: Content
    @Environment(\.pageWidth) private var width

    var body: some View { if (width >= Metrics.widePage) == isWide { content } }
}

/// A window that slides up from below, as high as its content, with a title and a button to close it.
struct MediaSheet<Content: View>: View {
    private let title: String
    private let content: Content
    @Environment(\.dismiss) private var dismiss
    @State private var height: CGFloat = 300

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) { content }
                    .padding(EdgeInsets(top: 8, leading: Metrics.edge, bottom: 20, trailing: Metrics.edge))
                    .frame(maxWidth: Metrics.column)
                    .frame(maxWidth: .infinity)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .background(palette.solid)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(t("Close")) { dismiss() } } }
        }
        // The short messages of the app would be hidden behind this window.
        .overlay(alignment: .bottom) { ToastView() }
        .themed
        // The title has 56 points.
        .presentationDetents([.height(height + 56), .large])
        .presentationDragIndicator(.visible)
    }
}

/// iOS opens no window while the last one is still closing.
@MainActor
enum MediaWindows {
    /// Waits until no window stands above the page, at most two seconds.
    static func waitForEnd() async {
        for _ in 0..<40 {
            if Screens.window?.rootViewController?.presentedViewController == nil { return }
            try? await Task.sleep(for: .milliseconds(50))
        }
    }
}

/// The main actions of a page with a long list. They stay at the lower edge.
struct MediaBar<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            RowDivider()
            HStack(spacing: 6) { content }.padding(.horizontal, 12).padding(.vertical, 8)
        }
        .background { palette.solid.overlay(palette.bgCard).ignoresSafeArea(edges: .bottom) }
    }
}

/// Reads files on worker threads, only a few at the same time. Work whose view is gone gives up its place in the queue.
final class ReadQueue: @unchecked Sendable {
    private let queue = OperationQueue()

    init(_ most: Int) {
        queue.maxConcurrentOperationCount = most
        queue.qualityOfService = .userInitiated
    }

    /// Nil when the task was cancelled before it was its turn.
    func run<T>(_ work: @escaping () -> T) async -> T? {
        let result = Atomic<T?>(nil)
        let job = BlockOperation { autoreleasepool { result.value = work() } }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { next in
                job.completionBlock = { next.resume(returning: result.value) }
                queue.addOperation(job)
            }
        } onCancel: {
            job.cancel()
        }
    }
}

/// The address of a file for the frameworks of iOS. Nil for files that only exist inside of others.
func addressOf(_ file: StorageFile) -> URL? {
    switch file {
    case let file as DiskFile: URL(fileURLWithPath: file.path)
    case let file as PickedFile: file.url
    default: nil
    }
}
