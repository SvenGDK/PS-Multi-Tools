import SwiftUI

/// Start page: the most common actions, the consoles and the tools used last.
struct HomePage: View {
    var body: some View {
        PageFrame("PS Multi Tools", isMain: false) { HomeContent() } actions: { BarAction(.settings, t("Settings")) { AppHost.shared.navigator.open(.settings) } }
            .toolbar { ToolbarItem(placement: .principal) { AppTitle() } }
    }
}

/// Logo and name of the app.
private struct AppTitle: View {
    var body: some View {
        HStack(spacing: 8) {
            Image("Logo").resizable().scaledToFit().frame(height: 20)
            Text("PS Multi Tools").font(.headline).foregroundStyle(palette.fg)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct HomeContent: View {
    @Environment(\.pageWidth) private var width
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let host = AppHost.shared
        let columns = width >= 560 ? 4 : 2
        let hasLargeText = textSize.isAccessibilitySize
        let recent = Array(host.settings.current.recentTools.compactMap(host.tools.find).prefix(6))
        ScrollContent(maxWidth: 1100) {
            Text(t("What do you want to do?")).font(.title.bold()).foregroundStyle(palette.fg).accessibilityAddTraits(.isHeader).padding(.top, 4)
            SearchField()
            TileGrid(HomeAction.all, columns: hasLargeText ? columns / 2 : columns) { action in
                ActionTile(title: action.title, text: action.text, icon: action.tool.icon, group: action.tool.group) { host.openTool(action.tool.id) }
            }
            OpenCard()
            if let library = host.tools.find("library") {
                ListCard { CardRow(library.name, t("Games, packages and disc images on this device"), library.icon) { host.openTool(library.id) } }
            }
            GroupTitle(t("Consoles")) { LinkButton(t("Find consoles"), icon: .satelliteDish) { host.openTool("net.find-consoles") } }
            TileGrid(ConsoleInfo.all, columns: hasLargeText ? columns / 2 : columns) { console in ConsoleTile(console: console, text: summaryOf(console)) { host.navigator.open(.console(console.id)) } }
            if !recent.isEmpty {
                GroupTitle(t("Recently used"))
                TileGrid(recent, columns: columns / 2) { tool in ToolTile(tool: tool, text: tool.consolesText) { host.openTool(tool.id) } }
            }
        }
    }

    private func summaryOf(_ console: ConsoleInfo) -> String {
        let tools = AppHost.shared.tools.of(console.id).count
        let downloads = AppHost.shared.catalog.of(console.id).count
        return Texts.listOf([t(tools, "{0} tool", "{0} tools", tools), t(downloads, "{0} download", "{0} downloads", downloads)])
    }
}

/// Leads to the search.
private struct SearchField: View {
    var body: some View {
        Button { AppHost.shared.navigator.open(.search) } label: {
            HStack(spacing: 12) {
                IconView(.search, size: 20)
                Text(t("Search tools, downloads and consoles")).font(.subheadline)
                Spacer(minLength: 0)
            }
            .foregroundStyle(palette.fgMuted)
            .padding(.horizontal, 14)
            .frame(minHeight: 50)
            .background(palette.bgSunken, in: .rect(cornerRadius: Metrics.controlCorner))
            .overlay { RoundedRectangle(cornerRadius: Metrics.controlCorner).strokeBorder(palette.line) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// Opens files with the matching tool.
private struct OpenCard: View {
    var body: some View {
        AppCard {
            HStack(alignment: .top, spacing: 14) {
                IconPlate(.fileInput, palette.accentText, palette.accentSoft, size: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Heading(t("Open a file or folder"))
                    Hint(t("PKG, ISO, BIN/CUE, CSO, PBP, PARAM.SFO, param.json, RCO, PUP, ELF and BPS are recognized."))
                }
            }
            FlowRow(spacing: 10) {
                PrimaryButton(t("Open file"), icon: .file) { open(isFolder: false) }
                SecondaryButton(t("Open folder"), icon: .folderOpen) { open(isFolder: true) }
            }
        }
    }

    private func open(isFolder: Bool) {
        Task {
            let entries = await AppHost.shared.pickers.entries(isFolder: isFolder)
            if !entries.isEmpty { FileOpener.open(entries) }
        }
    }
}
