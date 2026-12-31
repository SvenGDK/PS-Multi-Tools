import SwiftUI

/// A table of a package with its search. Tables with the files of a game have more than 100,000 rows.
@MainActor @Observable
final class SearchedTable: Identifiable {
    @ObservationIgnored private let table: Ps5PackageTable
    @ObservationIgnored private let name: Int?
    @ObservationIgnored private let value: Int?
    @ObservationIgnored private let numbers: Set<Int>
    @ObservationIgnored private var work: Task<Void, Never>?

    private(set) var search = ""
    /// The numbers of the rows that the search has found.
    private(set) var rows: [Int]

    init(_ table: Ps5PackageTable) {
        self.table = table
        name = table.columns.firstIndex(of: t("Name"))
        value = table.columns.firstIndex(of: t("Value"))
        numbers = Set([t("Size"), t("Unpacked")].compactMap { table.columns.firstIndex(of: $0) })
        rows = Array(table.rows.indices)
    }

    var title: String { table.title }

    /// Number of all rows.
    var count: Int { table.rows.count }

    /// Shows the rows that have this text in one of their cells.
    func find(_ text: String) {
        search = text
        let all = table.rows, wanted = text.trim()
        work?.cancel()
        work = Task {
            let found = await inBackground {
                if wanted.isEmpty { return Array(all.indices) }
                let filter = TextFilter(wanted)
                return all.indices.filter { all[$0].contains { filter.fits($0) } }
            }
            if !Task.isCancelled { rows = found }
        }
    }

    /// The first words of a row: its name, or the first cell when it has none.
    fileprivate func nameOf(_ row: Int) -> String {
        let cells = table.rows[row]
        return name.flatMap { cells.at($0)?.nilIfEmpty } ?? Texts.titled(table.columns[0], cells[0])
    }

    fileprivate func valueOf(_ row: Int) -> String { value.flatMap { table.rows[row].at($0) } ?? "" }

    /// All other cells with the titles of their columns, because phones have no room for a real table.
    fileprivate func othersOf(_ row: Int) -> String {
        let cells = table.rows[row]
        let first = name.flatMap { cells.at($0)?.nilIfEmpty == nil ? nil : $0 } ?? 0
        return Texts.listOf(cells.indices.filter { $0 != first && $0 != value && !cells[$0].isEmpty }.map { i in
            Texts.titled(table.columns[i], (numbers.contains(i) ? Int(cells[i]).map(Texts.number) : nil) ?? cells[i])
        })
    }
}

/// The search of a table.
struct TableSearch: View {
    let table: SearchedTable

    var body: some View { SearchInput(text: Binding { table.search } set: { table.find($0) }, placeholder: t("Filter the list")) }
}

/// The rows of a table for a page that scrolls. ``TableSearch`` belongs above them.
struct TableRows: View {
    let table: SearchedTable

    var body: some View {
        let rows = table.rows
        if rows.isEmpty { Hint(t("Nothing found.")).padding(.horizontal, 16).padding(.vertical, 12) }
        let first = rows.first, last = rows.last
        ForEach(rows, id: \.self) { row in TableLine(table: table, row: row).cardPart(isFirst: row == first, isLast: row == last) }
        TableRoom(table: table)
    }
}

/// In its own view, because the rows do not have to be compared again after each letter of the search.
private struct TableRoom: View {
    let table: SearchedTable

    var body: some View { SearchRoom(isSearching: !table.search.isEmpty) }
}

private struct TableLine: View {
    let table: SearchedTable
    let row: Int

    var body: some View {
        let value = table.valueOf(row), others = table.othersOf(row)
        VStack(alignment: .leading, spacing: 2) {
            Text(Texts.inOrder(table.nameOf(row))).font(value.isEmpty ? .subheadline : .caption).foregroundStyle(value.isEmpty ? palette.fg : palette.fgMuted)
            if !value.isEmpty { Text(Texts.inOrder(value)).font(.subheadline).foregroundStyle(palette.fg) }
            if !others.isEmpty { Hint(others) }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .accessibilityElement(children: .combine)
    }
}
