import SwiftUI

extension LibraryEntry {
    /// PS1 and PS2 discs have no title and no picture of their own.
    var isClassic: Bool { console == .ps1 || console == .ps2 }

    /// The file of a game for an emulator. The other app gets this file only, so a game has to consist of one.
    var singleGame: StorageFile? { files.count == 1 && (isClassic || console == .psp) ? files[0] : nil }
}

/// Everything about one backup and what the user can do with it.
struct LibraryDetails: View {
    let tool: LibraryTool
    let entry: LibraryEntry
    /// Closes the details beside the covers. Nil for a window, which has a button of its own.
    var onClose: (() -> Void)?
    /// Closes the details and does something then.
    let leave: (@escaping () -> Void) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            CoverView(tool.covers, entry).frame(width: 104)
            VStack(alignment: .leading, spacing: 3) {
                Text(Texts.inOrder(entry.title)).font(.title3.weight(.semibold)).foregroundStyle(palette.fg).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Hint(entry.console.label + "  " + entry.subtitle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let onClose { IconAction(.x, t("Close"), action: onClose).frame(width: 32, height: 32) }
        }
        if let note = entry.note { WarningNotice(note) }
        LibraryActions(tool: tool, entry: entry, leave: leave)
        DetailList(rows: entry.details())
        if entry.isClassic && entry.isNamedByFile && entry.data == nil { DataFileRow(kind: entry.console == .ps1 ? .ps1Titles : .ps2Titles) }
        FlowRow(spacing: 10) {
            SecondaryButton(t("Open folder"), icon: .folderOpen) { FileActions.showFolder(entry.entry) }
            if !entry.files.isEmpty { SecondaryButton(t(mark("button", "Share")), icon: .share2) { FileActions.share(entry.files) } }
            if !entry.id.isEmpty { SecondaryButton(t("Copy ID"), icon: .copy) { FileActions.copy(entry.id) } }
        }
    }
}

/// The tools for the backup, and other apps and pages that know more about it.
private struct LibraryActions: View {
    private struct Row: Identifiable {
        let id: String
        var text = ""
        let icon: AppIcon
        var trailing: AppIcon?
        let action: () -> Void
    }

    let tool: LibraryTool
    let entry: LibraryEntry
    let leave: (@escaping () -> Void) -> Void

    var body: some View {
        let rows = rows
        if !rows.isEmpty {
            ListCard {
                ForEach(Array(rows.enumerated()), id: \.element.id) { i, row in
                    if i > 0 { RowDivider() }
                    CardRow(row.id, row.text, row.icon, trailing: row.trailing, action: row.action)
                }
            }
        }
    }

    private var rows: [Row] {
        var rows = tool.toolsFor(entry).map { info in Row(id: info.name, icon: info.icon, trailing: .chevronRight) { leave { tool.open(info, entry) } } }
        if let game = entry.singleGame {
            let text = t("Another app on this device, for example an emulator.")
            rows.append(Row(id: t("Open with"), text: text, icon: .play, trailing: .externalLink) { FileActions.openWith(game) })
        }
        if entry.isClassic && entry.id.isEmpty { rows.append(Row(id: t("Search the whole file for the ID"), icon: .search) { leave { tool.searchId(entry) } }) }
        if entry.isClassic && !entry.id.isEmpty { rows.append(Row(id: t("Show game on psxdatacenter.com"), icon: .globe, trailing: .externalLink) { tool.showWebPage(entry) }) }
        return rows
    }
}

/// The same actions for the menu of a cover.
struct LibraryCommands: View {
    let tool: LibraryTool
    let entry: LibraryEntry

    var body: some View {
        ForEach(tool.toolsFor(entry)) { info in EditorCommand(info.name, info.icon) { tool.open(info, entry) } }
        Divider()
        if let game = entry.singleGame { EditorCommand(t("Open with"), .play) { FileActions.openWith(game) } }
        EditorCommand(t("Open folder"), .folderOpen) { FileActions.showFolder(entry.entry) }
        if !entry.files.isEmpty { EditorCommand(t(mark("button", "Share")), .share2) { FileActions.share(entry.files) } }
        if !entry.id.isEmpty { EditorCommand(t("Copy ID"), .copy) { FileActions.copy(entry.id) } }
    }
}
