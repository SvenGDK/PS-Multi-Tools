import Foundation

/// What happens with an entry of a rename list.
enum RenameState: CaseIterable {
    /// Gets a new name.
    case ready
    /// Already has the name.
    case unchanged
    /// The new name is taken.
    case conflict
    /// Cannot be renamed, the note says why.
    case skipped
    /// The user does not want to rename it.
    case excluded
    /// Was renamed in this run.
    case done
    /// The system refused the new name.
    case failed
}

/// A choice above the list.
enum RenameFilter: CaseIterable {
    case all
    case changing
    case conflicts
    case others

    var label: String {
        switch self {
        case .all: t("All")
        case .changing: t("To rename")
        case .conflicts: t("Conflicts")
        case .others: t("No change")
        }
    }

    func shows(_ row: RenameRow) -> Bool {
        switch self {
        case .all: true
        case .changing: row.state == .ready || row.state == .done
        case .conflicts: row.state == .conflict || row.state == .failed
        case .others: row.state == .unchanged || row.state == .skipped || row.state == .excluded
        }
    }
}

/// A line of the rename list, as it is at one moment.
struct RenameRow: Hashable {
    /// Number of the entry. It stays the same as long as the list exists.
    let index: Int
    /// Present name.
    let name: String
    /// What the line shows in the first place: the new name, or the present one when nothing changes.
    let headline: String
    /// The present name when another one is shown in the first place, else "".
    let oldName: String
    /// Its place below the chosen folder.
    let path: String
    /// "PS3", "PS Vita" and so on, "" when it is not known.
    let console: String
    let kind: FileKind
    let isFolder: Bool
    let state: RenameState
    /// What the user should know, translated: the reason of a conflict, how many files move along, and so on.
    let note: String
    /// False when the user has taken the entry out of the run.
    let isIncluded: Bool

    /// Entries without a new name have nothing to choose.
    var canChoose: Bool { state == .ready || state == .excluded || state == .conflict }
}

/// An entry with its new name. The names of files belong to the folder ``place``.
final class RenameItem {
    private let index: Int
    private let backup: FoundBackup
    let place: KnownFolder?
    let info: BackupInfo?
    /// Size of all files. Only the names of the Redump table need it.
    private(set) lazy var size = backup.size

    /// Why the entry cannot be renamed at all, or nil.
    let problem: String?

    /// Present name with extension.
    private(set) var name: String

    /// The part of the name that changes.
    private(set) var stem: String

    /// Names of the other files that belong to the entry and get the same name. The tracks of a disc are in ``sheet``.
    private(set) var parts: [String]

    /// Other files with the same name, for example covers. They are only renamed when the user wants it.
    private(set) var companions: [String]

    private(set) var sheet: Sheet?

    var isIncluded = true

    /// New name with extension, "" when there is none.
    var newName = ""

    var state = RenameState.skipped

    /// Reason for a conflict, a skipped entry or an error.
    var note = ""

    init(index: Int, backup: FoundBackup) {
        self.index = index
        self.backup = backup
        place = backup.place
        info = backup.info
        problem = backup.problem ?? (backup.place == nil ? t("To rename {0}, choose the folder that contains it.", backup.name) : nil)
        name = backup.name
        stem = backup.stem
        parts = backup.sheet == nil ? backup.files.map(\.name).filter { $0 != backup.name } : []
        companions = backup.companions
        sheet = backup.sheet
    }

    /// The end of the name that always stays, for example ".iso" or "_0.pkg".
    var ending: String { String(name.dropFirst(stem.count)) }

    var newStem: String { String(newName.dropLast(ending.count)) }

    var path: String { place?.pathOf(name) ?? name }

    /// Takes over the new names after a run.
    func use(_ moves: [Move]) {
        let names = Dictionary(moves.map { ($0.from, $0.to) }) { $1 }
        func now(_ name: String) -> String { names[name] ?? name }
        parts = parts.map(now)
        companions = companions.map(now)
        if let old = sheet {
            let files = old.files.map { $0.isInFolder ? SheetEntry(name: now($0.name), track: $0.track, isInFolder: true) : $0 }
            sheet = Sheet(files: files, trackCount: old.trackCount, hasData: old.hasData)
        }
        stem = newStem
        name = newName
    }

    func toRow() -> RenameRow {
        let isChanging = state == .ready || state == .conflict || state == .excluded || state == .failed
        let shown: String
        switch state {
        case .ready:
            let more = parts.count + (sheet?.files.filter(\.isInFolder).count ?? 0)
            shown = more > 0 ? t(more, "with {0} more file", "with {0} more files", more) : ""
        case .unchanged: shown = t("Already has this name.")
        case .excluded: shown = t("Not chosen.")
        case .done: shown = t("Renamed.")
        default: shown = note
        }
        return RenameRow(
            index: index, name: name, headline: isChanging ? newName : name, oldName: isChanging ? name : "", path: path,
            console: info.map { NamePattern.nameOf($0.console) } ?? "", kind: backup.kind, isFolder: backup.isFolder, state: state, note: shown, isIncluded: isIncluded
        )
    }
}
