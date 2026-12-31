import SwiftUI

/// One console: its address, tools, downloads and guides.
struct ConsolePage: View {
    let id: ConsoleId

    var body: some View {
        let console = ConsoleInfo.of(id)
        PageFrame(console.name) {
            ScrollContent(maxWidth: 1100) {
                HStack(spacing: 16) {
                    ConsoleImage(console: console).padding(10).frame(width: 104, height: 80).background(palette.plate, in: .rect(cornerRadius: Metrics.corner))
                    VStack(alignment: .leading, spacing: 3) {
                        Heading(console.fullName)
                        Hint(console.description)
                    }
                }
                if ConsoleInfo.connected.contains(id) { AppCard { ConsoleAddressFields(console: id) } }
                MoreCard(id: id)
                // The card above the tools opens the library with the games of this console.
                ToolGroups(tools: AppHost.shared.tools.of(id).filter { $0.id != "library" })
            }
        }
    }
}

/// Ways to the downloads and guides of the console.
private struct MoreCard: View {
    let id: ConsoleId

    var body: some View {
        let host = AppHost.shared
        let downloads = host.catalog.of(id).count
        ListCard {
            CardRow(t("Library"), t("Games, packages and disc images on this device"), .layoutGrid) { host.openLibrary(id) }
            if downloads > 0 {
                RowDivider()
                CardRow(t("Downloads"), t(downloads, "{0} download", "{0} downloads", downloads), .download) {
                    DownloadsState.shared.show(id)
                    host.navigator.open(.downloads)
                }
            }
            if !host.guides.of(id, host.downloadServer).isEmpty {
                RowDivider()
                CardRow(t("Guides"), t("Exploit pages, host addresses and DNS values"), .bookOpen) { host.navigator.open(.guides(id)) }
            }
        }
    }
}

/// Exploit pages, host addresses and DNS values of a console.
struct GuidesPage: View {
    let id: ConsoleId

    var body: some View {
        PageFrame(Texts.titled(t("Guides"), ConsoleInfo.of(id).name)) { GuidesContent(sections: AppHost.shared.guides.of(id, AppHost.shared.downloadServer)) }
    }
}

private struct GuidesContent: View {
    let sections: [GuideSection]
    @Environment(\.pageWidth) private var width

    var body: some View {
        if sections.isEmpty {
            EmptyState(.bookOpen, t("Nothing found."))
        } else {
            ScrollContent(maxWidth: 1100) {
                ForEach(Array(sections.enumerated()), id: \.offset) { _, section in
                    GroupTitle(section.name)
                    TileGrid(section.items, columns: width >= Metrics.widePage ? 2 : 1) { GuideCard(item: $0) }
                }
            }
        }
    }
}

private struct GuideCard: View {
    let item: GuideItem

    var body: some View {
        AppCard {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title).font(.headline).foregroundStyle(palette.fg)
                    if !item.text.isEmpty { Text(item.text).font(.subheadline).foregroundStyle(palette.fgDim).fixedSize(horizontal: false, vertical: true) }
                    if let value = item.value { CodeText(value, color: palette.fg) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let value = item.value { CopyAction { value } }
                if let url = item.url { IconAction(.externalLink, t("Open page")) { FileActions.browse(url) } }
            }
        }
        .frame(maxHeight: .infinity)
    }
}
