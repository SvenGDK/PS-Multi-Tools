import SwiftUI

/// What the page with the downloads shows. It is kept while the user visits other pages.
@MainActor @Observable
final class DownloadsState {
    static let shared = DownloadsState()

    private(set) var console = ConsoleId.ps5
    var category: String?
    var search = ""
    /// The entry that the search or a job has led to.
    private(set) var target: DownloadEntry?

    func show(_ id: ConsoleId) {
        console = id
        category = nil
        search = ""
        target = nil
    }

    func show(_ entry: DownloadEntry) {
        show(entry.console)
        target = entry
    }
}

/// Homebrew, exploits, firmware and tools for each console.
struct DownloadsPage: View {
    var body: some View {
        @Bindable var state = DownloadsState.shared
        PageFrame(t("Downloads"), isMain: true) { DownloadsContent(state: state) } actions: { BarAction(.bookOpen, t("Guides")) { AppHost.shared.navigator.open(.guides(state.console)) } }
            .searchable(text: $state.search, prompt: t("Filter downloads"))
    }
}

private struct DownloadsContent: View {
    let state: DownloadsState
    @Environment(\.pageWidth) private var width

    var body: some View {
        let catalog = AppHost.shared.catalog
        let categories = catalog.categoriesOf(state.console)
        let shown = catalog.find(state.console, category: state.category, text: state.search)
        let columns = width >= 1000 ? 3 : width >= Metrics.widePage ? 2 : 1
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ConsoleFilter(selected: state.console, hasAll: false) { if let console = $0 { state.show(console) } }.id("top")
                    ChipLine {
                        Chip("\(t("All")) (\(categories.reduce(0) { $0 + $1.count }))", isSelected: state.category == nil) { state.category = nil }
                        ForEach(categories, id: \.name) { category in Chip(category.label, isSelected: state.category == category.name) { state.category = category.name } }
                    }
                    if shown.isEmpty { EmptyState(.download, t("No download matches the filter.")) }
                    ForEach(Array(stride(from: 0, to: shown.count, by: columns)), id: \.self) { start in
                        HStack(alignment: .top, spacing: 10) {
                            ForEach(start..<start + columns, id: \.self) { i in
                                if i < shown.count { DownloadCard(entry: shown[i], isHighlighted: shown[i] == state.target) } else { Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, Metrics.edge)
                        .id(start)
                    }
                }
                .padding(.top, 4)
                .padding(.bottom, 20)
            }
            .onChange(of: state.target, initial: true) {
                if let target = state.target, let index = shown.firstIndex(of: target) { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { reader.scrollTo(index - index % columns, anchor: .center) } }
            }
            .onChange(of: "\(state.console.rawValue) \(state.category ?? "")") { if state.target == nil { reader.scrollTo("top", anchor: .top) } }
        }
    }
}

private struct DownloadCard: View {
    let entry: DownloadEntry
    let isHighlighted: Bool

    var body: some View {
        let center = AppHost.shared.downloads
        let job = center.jobOf(entry)
        AppCard(insets: EdgeInsets(top: 14, leading: 16, bottom: 10, trailing: 10), spacing: 6) {
            Text(Texts.inOrder(t(entry.title))).font(.headline).foregroundStyle(isHighlighted ? palette.accentText : palette.fg).lineLimit(2)
            Hint(entry.author.isEmpty ? t(entry.category) : t("{0} by {1}", t(entry.category), entry.author))
            if let note = entry.note { Text(Texts.inOrder(t(note))).font(.subheadline).foregroundStyle(palette.fgDim).fixedSize(horizontal: false, vertical: true) }
            if let job, job.isActive {
                Hint(job.status)
                JobBar(fraction: job.progress.fraction)
                if !job.amount.isEmpty { Hint(job.amount) }
            } else if let result = job?.result {
                VStack(alignment: .leading, spacing: 8) { ResultContent(result: result) { center.close(entry) } }.padding(.vertical, 4)
            }
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                Hint(Texts.listOf([entry.version, entry.system, entry.size > 0 ? ByteSize.format(entry.size) : nil, entry.source])).frame(maxWidth: .infinity, alignment: .leading)
                if let page = entry.page { IconAction(.externalLink, t("Project page")) { FileActions.browse(page) } }
                if let job, job.isActive {
                    SecondaryButton(t("Cancel"), enabled: !job.isStopping) { AppHost.shared.jobs.cancel(job) }
                } else {
                    let hasFailed = job?.result?.state == .bad
                    SecondaryButton(hasFailed ? t("Try again") : t("Download"), icon: hasFailed ? .refreshCw : .download) { center.start(entry) }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
