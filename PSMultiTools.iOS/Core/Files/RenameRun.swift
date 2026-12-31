import Foundation

/// A file or folder that gets another name in the same folder.
struct Move {
    let place: KnownFolder
    let from: String
    let to: String
}

/// The rename list as it is at one moment.
struct RenameList {
    let rows: [RenameRow]
    /// What is wrong with the pattern, or nil. The rows show the names of the last pattern without mistakes then.
    let patternError: String?
    /// Number of entries that a run would rename.
    let readyCount: Int

    init(rows: [RenameRow] = [], patternError: String? = nil) {
        self.rows = rows
        self.patternError = patternError
        readyCount = patternError != nil ? 0 : rows.reduce(0) { $1.state == .ready ? $0 + 1 : $0 }
    }

    /// The button that starts the run.
    var buttonText: String { readyCount == 0 ? t("Rename") : t(readyCount, "Rename {0} entry", "Rename {0} entries", readyCount) }

    func count(_ filter: RenameFilter) -> Int { rows.reduce(0) { filter.shows($1) ? $0 + 1 : $0 } }

    func rowsOf(_ filter: RenameFilter) -> [RenameRow] { rows.filter(filter.shows) }
}

/// What a run has done. `text` says it to the user.
struct RenameResult {
    let renamed: Int
    let failed: Int
    let isCancelled: Bool

    var isWarning: Bool { isCancelled || failed > 0 }

    var text: String {
        Texts.sentences(
            isCancelled ? t("Canceled.") : nil,
            t(renamed, "{0} entry was renamed.", "{0} entries were renamed.", renamed),
            failed == 0 ? nil : t(failed, "{0} entry could not be renamed. See the list.", "{0} entries could not be renamed. See the list.", failed)
        )
    }
}

/// Gives backups new names by a pattern: calculates the names, marks conflicts and renames.
/// All functions belong on a worker thread. They can be called from several threads, one works at a time.
final class RenameRun: @unchecked Sendable {
    private let items: [RenameItem]
    private let titles: RedumpTitles?
    private let lock = Lock()
    private var pattern: String?
    private var isWithCompanions = true

    /// The list for the page.
    let state: StateValue<RenameList>

    /// - Parameters:
    ///   - found: What ``BackupFinder`` has found.
    ///   - titles: The table with the Redump names, nil without one.
    init(found: [FoundBackup], titles: RedumpTitles? = RedumpTitles.current) {
        items = found.enumerated().map { RenameItem(index: $0, backup: $1) }
        self.titles = titles
        state = StateValue(RenameList(rows: items.map { $0.toRow() }))
    }

    /// Sets the new name and the state of all entries. Nothing is renamed. Existing files are never replaced: such entries are conflicts.
    /// - Parameter withCompanions: Covers and other files with the same name move along.
    func prepare(_ pattern: String, withCompanions: Bool = true) {
        lock.run {
            if let problem = NamePattern.check(pattern, hasTable: titles != nil) {
                self.pattern = nil
                state.value = RenameList(rows: state.value.rows, patternError: problem)
                return
            }
            self.pattern = pattern
            isWithCompanions = withCompanions
            calculate()
        }
    }

    /// Takes an entry out of the run or into it again.
    func choose(_ row: RenameRow, _ isIncluded: Bool) {
        lock.run {
            items[row.index].isIncluded = isIncluded
            calculate()
        }
    }

    /// Chooses all entries, or none when all are chosen.
    func chooseAllOrNone() {
        lock.run {
            let choosable = state.value.rows.filter(\.canChoose).map { items[$0.index] }
            let isIncluded = choosable.contains { !$0.isIncluded }
            for item in choosable { item.isIncluded = isIncluded }
            calculate()
        }
    }

    private func calculate() {
        guard let pattern else { return }
        var claimed: [String: RenameItem] = [:]
        for item in items { calculate(item, pattern, &claimed) }
        state.value = RenameList(rows: items.map { $0.toRow() })
    }

    private func calculate(_ item: RenameItem, _ pattern: String, _ claimed: inout [String: RenameItem]) {
        item.newName = ""
        item.note = item.problem.orEmpty
        item.state = .skipped
        guard let info = item.info, let place = item.place, item.problem == nil else { return }
        let result = NamePattern.apply(pattern, info, item.stem) { info.console == .ps3 ? titles?.find(info.id, size: item.size, version: info.version) : nil }
        guard let name = result.name else {
            item.note = result.problem.orEmpty
            return
        }
        item.newName = name + item.ending
        func keyOf(_ name: String) -> String { place.pathOf(name).lowercased() }
        let moves = movesOf(item, place)
        if moves.allSatisfy({ $0.from == $0.to }) {
            item.state = .unchanged
            claimed[keyOf(item.name)] = claimed[keyOf(item.name)] ?? item
            return
        }
        if !item.isIncluded {
            item.state = .excluded
            return
        }
        item.state = .ready
        for move in moves where move.from != move.to {
            if let other = claimed[keyOf(move.to)] {
                item.note = t("Same name as {0}. Fields such as {{Version}} or {{Name}} tell them apart.", other.name)
            } else if !move.from.equalsIgnoreCase(move.to) && place.find(move.to) != nil {
                item.note = t("Already exists: {0}", move.to)
            } else {
                // Only another case of the letters is the same file.
                continue
            }
            item.state = .conflict
        }
        if item.state == .ready { for move in moves { claimed[keyOf(move.to)] = claimed[keyOf(move.to)] ?? item } }
    }

    /// Renames the entries that are ready. An error with one entry does not stop the others.
    /// - Parameters:
    ///   - history: Notes what was done. The history of the run before is only given up when something was renamed.
    ///   - address: What the app needs to open the searched folder again, see ``RenameHistory/address``.
    func run(_ history: RenameHistory, _ address: String, _ operation: Operation) -> RenameResult {
        lock.run {
            let ready = state.value.patternError != nil ? [] : items.filter { $0.state == .ready }
            for item in items where item.state == .conflict || item.state == .skipped { operation.log(t("Not renamed: {0}: {1}", item.path, item.note)) }
            var renamed = 0
            var failed = 0
            var isCancelled = false
            var notes: RenameHistory.Notes?
            do {
                for (i, item) in ready.enumerated() {
                    try operation.report(i, ready.count, text: item.name)
                    let before = item.path
                    do {
                        try rename(item, i, operation) { steps in
                            let open = try notes ?? history.begin(address)
                            notes = open
                            try open.add(steps)
                        }
                        renamed += 1
                        item.state = .done
                        operation.log(before + " -> " + item.name)
                    } catch {
                        failed += 1
                        item.state = .failed
                        item.note = describe(error)
                        operation.log(Texts.titled(before, item.note))
                    }
                }
                try operation.report(1, 1)
            } catch {
                // Only cancelling leads here.
                isCancelled = true
            }
            notes?.close()
            state.value = RenameList(rows: items.map { $0.toRow() })
            return RenameResult(renamed: renamed, failed: failed, isCancelled: isCancelled)
        }
    }

    /// Renames the files of one entry and notes what undo needs. When something fails, also the note, everything is as before.
    private func rename(_ item: RenameItem, _ number: Int, _ operation: Operation, _ note: ([HistoryStep]) throws -> Void) throws {
        guard let place = item.place else { return }
        let moves = movesOf(item, place).filter { $0.from != $0.to }
        let steps = moves.map { HistoryStep(entry: number, to: place.pathOf($0.to), from: place.pathOf($0.from), content: nil) }
        try Self.moveAll(moves, operation) {
            guard let sheet = item.sheet else { return try note(steps) }
            guard let file = place.find(item.newName) as? StorageFile else { throw UserException(t("{0} does not exist.", item.newName)) }
            let old = try file.readAll()
            try file.replace(RenameFiles.replaceNames(old, sheet, RenameFiles.trackNames(sheet, item.newStem)))
            do {
                try note(steps + [HistoryStep(entry: number, to: place.pathOf(item.newName), from: nil, content: old)])
            } catch {
                quietly { try file.replace(old) }
                throw error
            }
        }
        item.use(moves)
    }

    /// Everything that gets a new name together with the entry. The entry itself is the last one.
    private func movesOf(_ item: RenameItem, _ place: KnownFolder) -> [Move] {
        let stem = item.newStem
        var moves: [Move] = []
        if let sheet = item.sheet {
            for (file, name) in zip(sheet.files, RenameFiles.trackNames(sheet, stem)) { if let name { moves.append(Move(place: place, from: file.name, to: name)) } }
        }
        for name in item.parts + (isWithCompanions ? item.companions : []) {
            moves.append(Move(place: place, from: name, to: RenameFiles.newNameFor(name, item.stem, stem)))
        }
        moves.append(Move(place: place, from: item.name, to: item.newName))
        return moves
    }

    /// Renames the files of one entry and runs a last step. When anything fails, all of them get their old names again.
    static func moveAll(_ moves: [Move], _ operation: Operation, _ last: () throws -> Void) throws {
        var done = 0
        do {
            for move in moves {
                try move.place.rename(move.from, move.to)
                done += 1
            }
            try last()
        } catch {
            for move in moves[..<done].reversed() {
                do {
                    try move.place.rename(move.to, move.from)
                } catch let second {
                    operation.log(describe(second))
                }
            }
            throw error
        }
    }
}
