import SwiftUI

/// One result of the search.
private struct Hit: Identifiable {
    enum Picture {
        case console(ConsoleInfo)
        case tool(ToolInfo)
        case download
    }

    let id: String
    let title: String
    let text: String
    let kind: String
    let picture: Picture
    let open: @MainActor () -> Void
}

/// Finds tools, downloads and consoles while the user types.
struct SearchPage: View {
    @State private var text = ""
    @State private var isActive = true

    var body: some View {
        let hits = text.isBlank ? suggestions : Array(SearchWords.find(text, find).prefix(60))
        PageFrame(t("Search")) {
            if hits.isEmpty {
                EmptyState(.search, t("Nothing found."))
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(hits) { hit in
                            ListRow(hit.title, text: hit.text, leading: { PictureView(picture: hit.picture) }, trailing: { Hint(hit.kind) }, action: { hit.open() })
                            RowDivider().padding(.leading, 74)
                        }
                    }
                    .frame(maxWidth: 760)
                    .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.immediately)
            }
        }
        .searchable(text: $text, isPresented: $isActive, placement: .navigationBarDrawer(displayMode: .always), prompt: t("Search tools, downloads and consoles"))
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
    }

    private var suggestions: [Hit] {
        let host = AppHost.shared
        return host.settings.current.recentTools.compactMap(host.tools.find).map(hitOf) + ConsoleInfo.all.map(hitOf)
    }

    private func find(_ words: SearchWords) -> [Hit] {
        let host = AppHost.shared
        let consoles = ConsoleInfo.all.filter { words.fitIn("\($0.name) \($0.fullName)") }.map(hitOf)
        // Tools with the words in their name come before the ones that only mention them.
        let tools = host.tools.all.filter { words.fitIn(textOf($0)) }.sortedBy { -words.hitsIn($0.name) }.map(hitOf)
        let downloads = host.catalog.search(words).enumerated().map { index, entry in
            Hit(id: "download \(index) \(entry.title)", title: t(entry.title), text: Texts.listOf([ConsoleInfo.of(entry.console).name, t(entry.category)]), kind: t(mark("a file that can be downloaded", "Download")), picture: .download) {
                DownloadsState.shared.show(entry)
                AppHost.shared.navigator.open(.downloads)
            }
        }
        return consoles + tools + downloads
    }

    private func textOf(_ tool: ToolInfo) -> String { "\(tool.name) \(tool.summary) \(tool.keywords) \(tool.consoles.map { ConsoleInfo.of($0).name }.joined(separator: " "))" }

    private func hitOf(_ tool: ToolInfo) -> Hit { Hit(id: tool.id, title: tool.name, text: tool.consolesText, kind: t("Tool"), picture: .tool(tool)) { AppHost.shared.openTool(tool.id) } }

    private func hitOf(_ console: ConsoleInfo) -> Hit { Hit(id: console.fullName, title: console.fullName, text: console.description, kind: t("Console"), picture: .console(console)) { AppHost.shared.navigator.open(.console(console.id)) } }

    private struct PictureView: View {
        let picture: Hit.Picture

        var body: some View {
            switch picture {
            case let .console(console): ConsolePlate(console: console, size: 44)
            case let .tool(tool): IconPlate(tool.icon, palette.tint(tool.group), palette.tintSoft(tool.group), size: 44)
            case .download: IconPlate(.download, palette.accentText, palette.accentSoft, size: 44)
            }
        }
    }
}
