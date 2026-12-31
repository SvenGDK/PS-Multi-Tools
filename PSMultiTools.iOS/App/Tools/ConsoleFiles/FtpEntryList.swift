import SwiftUI

/// The files and folders of the open folder. It is a table of UIKit: this one stays smooth with 10,000 rows, lets the user select several rows with one swipe and
/// knows its exact place, so a folder looks as before when the user comes back to it.
struct FtpEntryList: UIViewRepresentable {
    private let tool: FtpTool
    private let session: FtpTool.Session
    /// SwiftUI updates the table when one of these values changes.
    private let version: Int
    private let isSelecting: Bool
    private let chosen: Set<ExactPath>
    private let opened: ExactPath?
    private let colors: Palette
    private let isRightToLeft: Bool

    /// - Parameter isWide: The details of an entry are open beside the list, so its row is marked.
    init(_ tool: FtpTool, _ session: FtpTool.Session, isWide: Bool) {
        self.tool = tool
        self.session = session
        version = tool.folder.version
        isSelecting = tool.folder.isSelecting
        chosen = tool.folder.chosen
        opened = isWide ? tool.details?.key : nil
        colors = palette
        isRightToLeft = Texts.current.isRightToLeft
    }

    func makeCoordinator() -> FtpListControl { FtpListControl(tool, session) }

    func makeUIView(context: Context) -> FtpTable {
        let table = FtpTable(frame: .zero, style: .plain)
        context.coordinator.prepare(table)
        return table
    }

    func updateUIView(_ table: FtpTable, context: Context) {
        let direction: UITraitEnvironmentLayoutDirection = isRightToLeft ? .rightToLeft : .leftToRight
        if table.traitCollection.layoutDirection != direction { table.traitOverrides.layoutDirection = direction }
        context.coordinator.update(version: version, isSelecting: isSelecting, chosen: chosen, opened: opened, colors: colors)
    }

    static func dismantleUIView(_ table: FtpTable, coordinator: FtpListControl) { coordinator.leave() }
}

final class FtpTable: UITableView {
    /// Runs once as soon as the table has its size.
    fileprivate var onSize: (() -> Void)?
    /// Runs every time the table comes on the screen.
    fileprivate var onWindow: (() -> Void)?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { onWindow?() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.height > 0, let action = onSize else { return }
        onSize = nil
        action()
    }
}

@MainActor
final class FtpListControl: NSObject, UITableViewDataSource, UITableViewDelegate, UITableViewDropDelegate {
    private static let cell = "entry"
    /// Room for the button that floats over the end of the list.
    private static let end: CGFloat = 84

    private let tool: FtpTool
    private let session: FtpTool.Session
    private weak var table: FtpTable?
    private var entries: [FtpEntry] = []
    private var version: Int?
    private var chosen: Set<ExactPath> = []
    private var marked: Set<ExactPath> = []
    private var colors = palette

    init(_ tool: FtpTool, _ session: FtpTool.Session) {
        self.tool = tool
        self.session = session
    }

    private var folder: FtpFolder { tool.folder }

    fileprivate func prepare(_ table: FtpTable) {
        self.table = table
        table.register(UITableViewCell.self, forCellReuseIdentifier: Self.cell)
        table.dataSource = self
        table.delegate = self
        table.dropDelegate = self
        table.rowHeight = UITableView.automaticDimension
        table.estimatedRowHeight = 64
        table.backgroundColor = .clear
        table.contentInset.bottom = Self.end
        table.contentInsetAdjustmentBehavior = .always
        table.separatorInset = UIEdgeInsets(top: 0, left: Metrics.edge + 40 + FtpEntryRow.gap, bottom: 0, right: 0)
        table.allowsMultipleSelectionDuringEditing = true
        table.keyboardDismissMode = .onDrag
        // A folder opens while the user holds files over it.
        table.isSpringLoaded = true
        table.accessibilityIdentifier = "ftp-list"
        let refresh = UIRefreshControl()
        refresh.addAction(UIAction { [weak self, weak refresh] _ in
            Task { @MainActor in
                await self?.tool.pull()
                refresh?.endRefreshing()
            }
        }, for: .valueChanged)
        table.refreshControl = refresh
        // The table of the page that the user has just left can still be there when they come back quickly.
        folder.keepPlace()
        // The browser can be open in two entries of the main menu, and iOS also builds pages that nobody sees. The table on the screen counts.
        table.onWindow = { [weak self] in self?.tellPlace() }
    }

    /// The folder asks this table for its place from now on.
    private func tellPlace() {
        folder.findPlace = { [weak self] in
            // A table without the present entries, for example a new or a hidden one, knows no place.
            guard let self, version == folder.version, let table, table.bounds.height > 0 else { return nil }
            guard let place = place() else { return .top }
            return .place(place)
        }
    }

    /// The table goes away with its page. The next one starts at the same place.
    fileprivate func leave() { folder.keepPlace() }

    fileprivate func update(version: Int, isSelecting: Bool, chosen: Set<ExactPath>, opened: ExactPath?, colors: Palette) {
        guard let table else { return }
        let marked = folder.changed.union(opened.map { [$0] } ?? [])
        let isNew = version != self.version
        let isRepainted = colors !== self.colors || marked != self.marked || self.version == nil
        self.chosen = chosen
        self.marked = marked
        self.colors = colors
        if isRepainted {
            table.tintColor = UIColor(colors.accent)
            table.separatorColor = UIColor(colors.line)
            table.refreshControl?.tintColor = UIColor(colors.fgDim)
        }
        if table.isEditing != isSelecting { table.setEditing(isSelecting, animated: !isNew && table.window != nil) }
        if isNew {
            let before = self.version == nil ? nil : place()
            self.version = version
            entries = folder.shown
            table.reloadData()
            let target = folder.target
            if table.bounds.height > 0 { move(to: target, before) } else { table.onSize = { [weak self] in self?.move(to: target, before) } }
        } else if isRepainted {
            table.visibleCells.forEach { $0.setNeedsUpdateConfiguration() }
        }
        if isSelecting { showSelection() }
    }

    // MARK: The place in the list

    private func place() -> FtpListPlace? {
        guard let table, !entries.isEmpty else { return nil }
        let top = table.contentOffset.y + table.adjustedContentInset.top
        guard top > 0, let row = table.indexPathForRow(at: CGPoint(x: 1, y: top)), row.row < entries.count else { return nil }
        return FtpListPlace(first: entries[row.row].key, hidden: top - table.rectForRow(at: row).minY)
    }

    private func move(to target: FtpListTarget, _ before: FtpListPlace?) {
        switch target {
        case .same: stay(before)
        case .top: restore(nil)
        case let .place(place): restore(place)
        case let .entry(key):
            stay(before)
            guard let table, let row = rowOf(key) else { return }
            let area = table.bounds.inset(by: table.adjustedContentInset)
            if !area.contains(table.rectForRow(at: row).insetBy(dx: 20, dy: 0)) { scroll(to: row, .middle) }
        }
    }

    /// New rows above the visible ones do not move them. When the first visible row is gone, for example after "Delete", the table keeps its offset.
    private func stay(_ before: FtpListPlace?) {
        if let before, rowOf(before.first) == nil { return }
        restore(before)
    }

    private func restore(_ place: FtpListPlace?) {
        guard let table else { return }
        table.layoutIfNeeded()
        guard let place, let row = rowOf(place.first) else {
            table.contentOffset = CGPoint(x: 0, y: -table.adjustedContentInset.top)
            return
        }
        scroll(to: row, .top)
        let lowest = max(0, table.contentSize.height - table.bounds.height + table.adjustedContentInset.bottom)
        let wanted = table.rectForRow(at: row).minY + place.hidden - table.adjustedContentInset.top
        table.contentOffset.y = min(wanted, max(lowest, -table.adjustedContentInset.top))
    }

    /// The table only estimates the height of rows that it has not shown yet, so the first try can miss the place.
    private func scroll(to row: IndexPath, _ position: UITableView.ScrollPosition) {
        for _ in 0..<2 {
            table?.scrollToRow(at: row, at: position, animated: false)
            table?.layoutIfNeeded()
        }
    }

    private func rowOf(_ key: ExactPath) -> IndexPath? { entries.firstIndex { $0.key == key }.map { IndexPath(row: $0, section: 0) } }

    func scrollViewDidScroll(_ view: UIScrollView) {
        let isAtTop = view.contentOffset.y + view.adjustedContentInset.top < 24
        if isAtTop == folder.isAtTop { return }
        // The table can also move while SwiftUI updates the page. The page must not change then.
        DispatchQueue.main.async { [folder] in if folder.isAtTop != isAtTop { folder.isAtTop = isAtTop } }
    }

    // MARK: Rows

    func tableView(_ table: UITableView, numberOfRowsInSection section: Int) -> Int { entries.count }

    func tableView(_ table: UITableView, cellForRowAt row: IndexPath) -> UITableViewCell {
        let cell = table.dequeueReusableCell(withIdentifier: Self.cell, for: row)
        let entry = entries[row.row]
        cell.configurationUpdateHandler = { [weak self] cell, state in self?.fill(cell, state, entry) }
        return cell
    }

    private func fill(_ cell: UITableViewCell, _ state: UICellConfigurationState, _ entry: FtpEntry) {
        cell.contentConfiguration = UIHostingConfiguration { [tool] in FtpEntryRow(entry: entry, hasButton: !state.isEditing) { tool.details = entry } }.margins(.all, 0)
        var background = UIBackgroundConfiguration.clear()
        let color = state.isEditing && state.isSelected ? colors.accentSelection : state.isHighlighted || state.cellDropState == .targeted ? colors.bgControl : marked.contains(entry.key) ? colors.accentSoft : .clear
        background.backgroundColor = UIColor(color)
        cell.backgroundConfiguration = background
    }

    // MARK: Taps and selection

    func tableView(_ table: UITableView, didSelectRowAt row: IndexPath) {
        let entry = entries[row.row]
        if table.isEditing {
            folder.choose(entry, true)
        } else {
            table.deselectRow(at: row, animated: false)
            tool.tap(entry)
        }
    }

    func tableView(_ table: UITableView, didDeselectRowAt row: IndexPath) { if table.isEditing { folder.choose(entries[row.row], false) } }

    /// A swipe with two fingers selects all rows below it.
    func tableView(_ table: UITableView, shouldBeginMultipleSelectionInteractionAt row: IndexPath) -> Bool { true }

    func tableView(_ table: UITableView, didBeginMultipleSelectionInteractionAt row: IndexPath) {
        table.setEditing(true, animated: true)
        folder.startSelection()
    }

    /// The table only gets the selection of its visible rows. After "Select all" in a large folder, all rows at once would take too long.
    private func showSelection() {
        guard let table else { return }
        let selected = Set(table.indexPathsForSelectedRows ?? [])
        for row in table.indexPathsForVisibleRows ?? [] where row.row < entries.count { select(row, selected.contains(row)) }
    }

    private func select(_ row: IndexPath, _ isSelected: Bool) {
        let isWanted = chosen.contains(entries[row.row].key)
        if isWanted == isSelected { return }
        if isWanted { table?.selectRow(at: row, animated: false, scrollPosition: .none) } else { table?.deselectRow(at: row, animated: false) }
    }

    func tableView(_ table: UITableView, willDisplay cell: UITableViewCell, forRowAt row: IndexPath) { if table.isEditing { select(row, cell.isSelected) } }

    // MARK: Menus

    /// All selected entries when the row is one of them, otherwise only this one.
    private func entriesFor(_ row: IndexPath) -> [FtpEntry] {
        let entry = entries[row.row]
        return folder.isSelecting && folder.isChosen(entry) ? folder.selected : [entry]
    }

    func tableView(_ table: UITableView, contextMenuConfigurationForRowAt row: IndexPath, point: CGPoint) -> UIContextMenuConfiguration? {
        let entry = entries[row.row], affected = entriesFor(row)
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            guard let self else { return nil }
            let actions = FtpAction.of(tool, session, affected).map { action in
                UIAction(title: action.label, image: IconImages.image(action.icon), attributes: action.isDangerous ? .destructive : []) { _ in action.run() }
            }
            var more: [UIAction] = []
            if !folder.isSelecting { more.append(UIAction(title: t("Select"), image: IconImages.image(.circleCheck)) { [folder] _ in folder.startSelection(entry) }) }
            if affected.count == 1 { more.append(UIAction(title: t("Details"), image: IconImages.image(.info)) { [tool] _ in tool.details = entry }) }
            return UIMenu(children: [UIMenu(options: .displayInline, children: more), UIMenu(options: .displayInline, children: actions)])
        }
    }

    func tableView(_ table: UITableView, trailingSwipeActionsConfigurationForRowAt row: IndexPath) -> UISwipeActionsConfiguration? {
        let entry = entries[row.row]
        let delete = swipe(t("Delete"), .trash, colors.bad) { [tool] in tool.delete([entry]) }
        let download = swipe(t("Download"), .download, colors.accent) { [tool] in tool.download([entry]) }
        let actions = UISwipeActionsConfiguration(actions: [delete, download])
        actions.performsFirstActionWithFullSwipe = false
        return actions
    }

    private func swipe(_ label: String, _ icon: AppIcon, _ color: Color, _ run: @escaping () -> Void) -> UIContextualAction {
        let action = UIContextualAction(style: .normal, title: label) { _, _, done in
            done(true)
            run()
        }
        action.image = IconImages.image(icon)
        action.backgroundColor = UIColor(color)
        return action
    }

    // MARK: Files from other apps

    func tableView(_ table: UITableView, shouldSpringLoadRowAt row: IndexPath, with context: UISpringLoadedInteractionContext) -> Bool { !table.isEditing && entries[row.row].isFolder }

    func tableView(_ table: UITableView, canHandle session: UIDropSession) -> Bool { session.localDragSession == nil && session.items.contains { $0.itemProvider.isFile } }

    func tableView(_ table: UITableView, dropSessionDidUpdate session: UIDropSession, withDestinationIndexPath row: IndexPath?) -> UITableViewDropProposal {
        if folderAt(row, session, table) != nil { return UITableViewDropProposal(operation: .copy, intent: .insertIntoDestinationIndexPath) }
        return UITableViewDropProposal(operation: .copy, intent: .unspecified)
    }

    func tableView(_ table: UITableView, performDropWith drop: UITableViewDropCoordinator) {
        let target = folderAt(drop.destinationIndexPath, drop.session, table)?.path ?? folder.path
        tool.upload(dropped: drop.session.items.map(\.itemProvider).filter(\.isFile), to: target)
    }

    /// The folder below the finger. Files that the user drops beside the folders go into the open one.
    private func folderAt(_ row: IndexPath?, _ session: UIDropSession, _ table: UITableView) -> FtpEntry? {
        guard let row, row.row < entries.count, entries[row.row].isFolder, table.rectForRow(at: row).contains(session.location(in: table)) else { return nil }
        return entries[row.row]
    }
}

/// One file or folder.
struct FtpEntryRow: View {
    static let gap: CGFloat = 14

    let entry: FtpEntry
    let hasButton: Bool
    let onMore: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            HStack(spacing: Self.gap) {
                FtpEntryIcon(entry: entry)
                VStack(alignment: .leading, spacing: 2) {
                    Text(Texts.inOrder(entry.name)).font(.body).foregroundStyle(palette.fg).lineLimit(2)
                    let details = details
                    if !details.isEmpty { Hint(details, maxLines: 2) }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            if hasButton {
                Button(action: onMore) { IconView(.ellipsisVertical, size: 21).foregroundStyle(palette.fgDim).frame(width: 44, height: 44).contentShape(.rect) }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(t("Details"))
            }
        }
        .padding(EdgeInsets(top: 7, leading: Metrics.edge, bottom: 7, trailing: hasButton ? 4 : Metrics.edge))
        .frame(minHeight: 60)
    }

    private var details: String { Texts.listOf([entry.isLink ? t("Link") : entry.isFolder ? nil : ByteSize.format(entry.size), entry.date]) }
}

/// The symbol for the kind of a file.
struct FtpEntryIcon: View {
    let entry: FtpEntry

    var body: some View {
        if entry.isFolder { IconPlate(.folder, palette.accentText, palette.accentSoft) } else { IconPlate(icon, palette.fgDim, palette.bgControl) }
    }

    private var icon: AppIcon {
        if entry.isLink { return .link }
        switch FileNames.ending(entry.name) {
        case ".pkg": return .package
        case ".png", ".jpg", ".jpeg", ".gif", ".webp", ".dds", ".jxr", ".bmp": return .fileImage
        case ".mp4", ".webm", ".mkv", ".avi", ".pam", ".pamf": return .fileVideoCamera
        case ".mp3", ".at3", ".at9", ".wav", ".ogg", ".flac": return .fileMusic
        case ".zip", ".7z", ".rar", ".tar", ".gz", ".xz": return .fileArchive
        case ".iso", ".cso", ".img", ".chd", ".exfat", ".ffpkg": return .disc3
        case ".elf", ".bin", ".self", ".sprx", ".prx", ".sys": return .fileCog
        case ".json", ".xml", ".js", ".lua", ".html", ".css", ".py", ".sh": return .fileCode
        case ".txt", ".ini", ".cfg", ".conf", ".log", ".md", ".csv": return .fileText
        default: return .file
        }
    }
}
