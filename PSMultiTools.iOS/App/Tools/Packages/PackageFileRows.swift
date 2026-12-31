import SwiftUI

/// Folders and files of a list, for a page that scrolls. ``PackageFileSearch`` belongs above them.
struct PackageFileRows: View {
    let list: PackageFileList
    var enabled = true

    var body: some View {
        if !list.folder.isEmpty { UpperFolderRow(list: list) }
        NothingFound(list: list)
        let rows = list.rows
        let first = rows.first?.id, last = rows.last?.id
        ForEach(rows) { row in PackageFileLine(list: list, row: row, enabled: enabled).cardPart(isFirst: row.id == first, isLast: row.id == last) }
        FileRoom(list: list)
    }
}

/// In its own view, because the rows do not have to be compared again after each letter of the search.
private struct FileRoom: View {
    let list: PackageFileList

    var body: some View { SearchRoom(isSearching: !list.search.isEmpty) }
}

/// Room below the rows while the user types a search, because the keyboard covers the lower half of the page.
struct SearchRoom: View {
    let isSearching: Bool

    var body: some View { Color.clear.containerRelativeFrame(.vertical) { height, _ in isSearching ? height * 0.7 : 1 } }
}

private struct NothingFound: View {
    let list: PackageFileList

    var body: some View {
        VStack(alignment: .leading) { if list.rows.isEmpty && list.search.isNotBlank { Hint(t("Nothing found.")).padding(.horizontal, 16).padding(.vertical, 12) } }
    }
}

/// The search of a list, with a box that selects everything on the page.
struct PackageFileSearch: View {
    let list: PackageFileList
    var enabled = true
    /// Runs with the first letter, so the page can move the results out of the way of the keyboard.
    var onStart: () -> Void = {}

    var body: some View {
        let amount = list.shownAmount
        HStack(spacing: 4) {
            Button { list.select(list.rows, amount != .all) } label: { AmountMark(amount: amount, enabled: enabled && !list.rows.isEmpty) }
                .buttonStyle(.plain)
                .disabled(!enabled || list.rows.isEmpty)
                .accessibilityLabel(amount == .all ? t("Select none") : t("Select all"))
            SearchInput(text: Binding { list.search } set: { list.find($0) }, placeholder: t("Filter by name"))
        }
        .onChange(of: list.search.isEmpty) { if !list.search.isEmpty { onStart() } }
    }
}

/// The box in front of a file or folder. A folder with some chosen files has a line in it.
private struct AmountMark: View {
    let amount: ChosenAmount
    let enabled: Bool

    var body: some View {
        CheckMark(isOn: amount == .all, enabled: enabled)
            .overlay {
                if amount == .some {
                    IconView(.minus, size: 16)
                        .foregroundStyle(enabled ? palette.fgOnAccent : palette.fgDisabled)
                        .frame(width: 24, height: 24)
                        .background(enabled ? palette.accent : palette.bgControl, in: .rect(cornerRadius: 7))
                }
            }
            .frame(width: 48, height: 48)
            .contentShape(.rect)
    }
}

private struct UpperFolderRow: View {
    let list: PackageFileList

    var body: some View {
        Button { list.openUpper() } label: {
            HStack(spacing: 14) {
                IconView(.arrowUp, size: 20).foregroundStyle(palette.accentText)
                Text(list.folder.trimEnd("/"))
                    .font(.subheadline)
                    .foregroundStyle(palette.fg)
                    .lineLimit(2)
                    .truncationMode(.head)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .contentShape(.rect)
        }
        .buttonStyle(RowButtonStyle())
        .clipShape(.rect(cornerRadius: Metrics.controlCorner))
        .padding(.bottom, 8)
        .accessibilityLabel(t("Parent folder"))
        .accessibilityValue(list.folder.trimEnd("/"))
    }
}

private struct PackageFileLine: View {
    let list: PackageFileList
    let row: PackageFileRow
    let enabled: Bool

    var body: some View {
        let amount = list.amountOf(row)
        let file = list.files[row.range.lowerBound]
        HStack(spacing: 0) {
            Button { list.toggle(row) } label: { AmountMark(amount: amount, enabled: enabled) }
                .buttonStyle(.plain)
                .disabled(!enabled)
                .accessibilityLabel(row.name)
                .accessibilityAddTraits(amount == .all ? .isSelected : [])
                // The row of a file does the same as its box.
                .accessibilityHidden(!row.isFolder)
            // The row of a folder opens it, so only the box selects its files.
            Button { if row.isFolder { list.open(row) } else { list.toggle(row) } } label: {
                HStack(spacing: 10) {
                    IconView(row.isFolder ? .folder : Self.iconOf(row.name), size: 20).foregroundStyle(row.isFolder ? palette.accentText : palette.fgMuted)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(Texts.inOrder(row.name)).font(.subheadline).foregroundStyle(palette.fg).lineLimit(2)
                        Hint(Texts.listOf(row.isFolder ? [Counts.files(row.range.count), ByteSize.format(list.sizeOf(row))] : [ByteSize.format(file.size), file.detail]))
                        let place = list.placeOf(row)
                        if !place.isEmpty { Hint(place, maxLines: 2) }
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if !row.isFolder && file.isEncrypted { IconView(.lock, size: 18).foregroundStyle(palette.fgMuted).accessibilityHidden(false).accessibilityLabel(t("Encrypted")) }
                    if row.isFolder { IconView(.chevronRight, size: 18).foregroundStyle(palette.fgMuted) }
                }
                .padding(.vertical, 8)
                .padding(.trailing, 14)
                .frame(minHeight: 56)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(!enabled && !row.isFolder)
            .accessibilityAddTraits(!row.isFolder && amount == .all ? .isSelected : [])
        }
        .padding(.leading, 4)
    }

    private static func iconOf(_ name: String) -> AppIcon {
        switch FileNames.ending(name) {
        case ".png", ".jpg", ".dds", ".gim": .fileImage
        case ".at3", ".at9", ".wav": .fileMusic
        case ".txt", ".xml", ".json", ".sfo": .fileText
        default: .file
        }
    }
}

/// Tells how much the user has selected, with the button for it. Without a selection there is no bar.
struct PackageSelectionBar: View {
    let list: PackageFileList
    let action: String
    let icon: AppIcon
    let enabled: Bool
    let onAction: () -> Void

    var body: some View {
        ZStack {
            if list.count > 0 {
                HStack(spacing: 8) {
                    IconAction(.x, t("Select none")) { list.clear() }
                    Text(t("{0} selected, {1}", Texts.number(list.count), ByteSize.format(list.chosenSize)))
                        .font(.subheadline)
                        .foregroundStyle(palette.fg)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    PrimaryButton(action, icon: icon, enabled: enabled, action: onAction)
                }
                .padding(EdgeInsets(top: 8, leading: 6, bottom: 8, trailing: 10))
                .background(palette.bgPopup, in: .rect(cornerRadius: Metrics.corner))
                .overlay { RoundedRectangle(cornerRadius: Metrics.corner).strokeBorder(palette.lineStrong) }
                .shadow(color: .black.opacity(0.2), radius: 12, y: 4)
                .frame(maxWidth: 640)
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity)
        .animation(.snappy, value: list.count > 0)
    }
}
