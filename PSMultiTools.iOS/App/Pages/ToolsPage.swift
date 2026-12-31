import SwiftUI

/// All tools by group, with a filter for one console.
struct ToolsPage: View {
    @SceneStorage("tools.console") private var chosen = ""

    var body: some View {
        let console = ConsoleId(rawValue: chosen)
        PageFrame(t("Tools"), isMain: true) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ConsoleFilter(selected: console) { chosen = $0?.rawValue ?? "" }
                    ToolGroups(tools: AppHost.shared.tools.all.filter { console == nil || $0.consoles.contains(console!) }).padding(.horizontal, Metrics.edge)
                }
                .padding(.top, 4)
                .padding(.bottom, 20)
                .frame(maxWidth: 1100)
                .frame(maxWidth: .infinity)
            }
        } actions: { BarAction(.search, t("Search")) { AppHost.shared.navigator.open(.search) } }
    }
}

/// Tools below the titles of their groups.
struct ToolGroups: View {
    let tools: [ToolInfo]
    @Environment(\.pageWidth) private var width

    var body: some View {
        ForEach(ToolGroup.allCases) { group in
            let list = tools.filter { $0.group == group }
            if !list.isEmpty {
                GroupTitle(group.label)
                TileGrid(list, columns: width >= 900 ? 3 : width >= 560 ? 2 : 1) { tool in ToolTile(tool: tool) { AppHost.shared.openTool(tool.id) } }
            }
        }
    }
}

/// A line of buttons that shows only the entries of one console.
struct ConsoleFilter: View {
    let selected: ConsoleId?
    var consoles = ConsoleInfo.all
    var hasAll = true
    let onSelect: (ConsoleId?) -> Void

    var body: some View {
        ChipLine {
            if hasAll { Chip(t("All"), isSelected: selected == nil) { onSelect(nil) } }
            ForEach(consoles) { console in Chip(console.name, isSelected: selected == console.id) { onSelect(console.id) } }
        }
    }
}
