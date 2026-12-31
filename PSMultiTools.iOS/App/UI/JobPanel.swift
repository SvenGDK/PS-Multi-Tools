import SwiftUI

/// Progress, result and log of the last job of a tool. Nothing is shown before the first job.
struct JobPanel: View {
    let tool: Tool

    var body: some View {
        if tool.hasPanel {
            VStack(alignment: .leading, spacing: Metrics.gap) {
                if tool.isBusy, let job = tool.job { ProgressCard(job: job) { tool.cancel() } }
                if let result = tool.result, !result.isEmpty { ResultCard(result: result) { tool.result = nil } }
                if tool.hasLog { LogCard(log: tool.log) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("job-panel")
        }
    }
}

/// Title, progress and the button that cancels.
struct ProgressCard: View {
    let job: Job
    let onCancel: () -> Void

    var body: some View {
        if job.isShown {
            AppCard {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Heading(job.title)
                        if job.status != job.title && !job.status.isEmpty { Hint(job.status, maxLines: 3) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if !job.isStopping { SecondaryButton(t("Cancel"), action: onCancel) }
                }
                JobBar(fraction: job.progress.fraction)
                if !job.amount.isEmpty && !job.isStopping { Hint(job.amount).monospacedDigit() }
            }
        }
    }
}

/// A progress bar. Nil means that the end is not known.
struct JobBar: View {
    let fraction: Double?
    var color: Color?
    @State private var isMoving = false

    var body: some View {
        GeometryReader { area in
            Capsule().fill(palette.line)
            if let fraction {
                Capsule().fill(color ?? palette.accent).frame(width: max(6, area.size.width * min(max(fraction, 0), 1))).animation(.linear(duration: 0.15), value: fraction)
            } else {
                Capsule().fill(color ?? palette.accent).frame(width: area.size.width * 0.3)
                    .offset(x: isMoving ? area.size.width : -area.size.width * 0.3)
                    .animation(.easeInOut(duration: 1.3).repeatForever(autoreverses: false), value: isMoving)
                    .onAppear { isMoving = true }
                    .onDisappear { isMoving = false }
            }
        }
        .frame(height: 6)
        .clipShape(.capsule)
        .accessibilityElement()
        .accessibilityLabel(t("Progress"))
        .accessibilityValue(fraction.map { "\(Int($0 * 100)) %" } ?? "")
    }
}

struct ResultCard: View {
    let result: ToolResult
    var onClose: (() -> Void)?

    var body: some View { AppCard { ResultContent(result: result, onClose: onClose) } }
}

/// Message, files, report and buttons of a result, for a card that has other content, too.
struct ResultContent: View {
    let result: ToolResult
    var onClose: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            IconView(result.state.icon, size: 22).foregroundStyle(result.state.color)
            Text(Texts.inOrder(result.message)).font(.body).foregroundStyle(palette.fg).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("result")
            if let onClose { IconAction(.x, t("Close"), action: onClose).frame(width: 28, height: 28) }
        }
        if !result.files.isEmpty { ForEach(Self.placesOf(result.files), id: \.self) { Hint($0).textSelection(.enabled) } }
        ReportLines(lines: result.lines)
        if !result.actions.isEmpty || !result.files.isEmpty {
            FlowRow {
                ForEach(result.actions) { action in SecondaryButton(action.label, icon: action.icon) { action.run() } }
                if let first = result.files.first { SecondaryButton(t("Open folder"), icon: .folderOpen) { FileActions.showFolder(first) } }
                if result.files.contains(where: FileActions.canShare) { SecondaryButton(t(mark("button", "Share")), icon: .share2) { FileActions.share(result.files) } }
            }
        }
    }

    /// The place of a file. For several files the folder that they have in common, and the first names.
    private static func placesOf(_ files: [StorageEntry]) -> [String] {
        let paths = files.map { $0.location.components(separatedBy: "/") }
        if paths.count == 1 { return [files[0].location] }
        var same = 0
        while paths.allSatisfy({ $0.count > same + 1 && $0[same] == paths[0][same] }) { same += 1 }
        let names = Texts.firstOf(paths.map { $0.dropFirst(same).joined(separator: "/") }, most: 3)
        return same == 0 ? [names] : [paths[0].prefix(same).joined(separator: "/"), names]
    }
}

/// The lines of a check with their icons.
struct ReportLines: View {
    let lines: [ResultLine]

    var body: some View {
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(lines) { line in
                    HStack(alignment: .top, spacing: 10) {
                        IconView(line.state.icon, size: 18).foregroundStyle(line.state.color)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(Texts.inOrder(line.text)).font(.subheadline).foregroundStyle(palette.fg).fixedSize(horizontal: false, vertical: true)
                            if !line.detail.isEmpty { Hint(line.detail) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// The log of a tool. It opens with a tap on its title.
struct LogCard: View {
    let log: JobLog
    @State private var isOpen = false

    var body: some View {
        if let last = log.lines.last {
            AppCard(spacing: 8) {
                HStack(spacing: 4) {
                    Button { withAnimation(.snappy) { isOpen.toggle() } } label: {
                        HStack {
                            Heading(t(mark("the messages of a tool", "Log"))).frame(maxWidth: .infinity, alignment: .leading)
                            IconView(.chevronDown, size: 20).foregroundStyle(palette.fgDim).rotationEffect(.degrees(isOpen ? 180 : 0))
                        }
                        .frame(minHeight: 32)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    if isOpen { CopyAction { log.text } }
                }
                if isOpen { LogLines(log: log).frame(height: min(320, CGFloat(log.lines.count) * 17 + 24)) } else { Text(last.text).font(.footnote).foregroundStyle(palette.fgMuted).lineLimit(1) }
            }
        }
    }
}

/// The lines of a log. The list follows new lines as long as the user has not scrolled up.
struct LogLines: View {
    let log: JobLog

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) { ForEach(log.lines) { CodeText($0.text) } }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .defaultScrollAnchor(.bottom)
        .background(palette.bgSunken, in: .rect(cornerRadius: 10))
        .environment(\.layoutDirection, .leftToRight)
    }
}

struct CodeText: View {
    private let text: String
    private let color: Color?

    init(_ text: String, color: Color? = nil) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text).font(.system(.caption, design: .monospaced)).foregroundStyle(color ?? palette.fgDim).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).environment(\.layoutDirection, .leftToRight)
    }
}

/// Copies a text to the clipboard.
struct CopyAction: View {
    let text: () -> String

    init(_ text: @escaping () -> String) { self.text = text }

    var body: some View { IconAction(.copy, t("Copy")) { FileActions.copy(text()) } }
}

/// Names and values, for example the details of a package. A value can be copied after a long press.
struct DetailList: View {
    let rows: [DetailRow]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                VStack(alignment: .leading, spacing: 1) {
                    Text(row.label).font(.caption).foregroundStyle(palette.fgMuted)
                    Text(Texts.inOrder(row.value)).font(.subheadline).foregroundStyle(palette.fg).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}
