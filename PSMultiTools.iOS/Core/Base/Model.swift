import Foundation

/// The consoles that the app knows, in the order of the lists.
enum ConsoleId: String, CaseIterable, Codable, Hashable, Sendable {
    case ps1 = "PS1"
    case ps2 = "PS2"
    case psx = "PSX"
    case ps3 = "PS3"
    case ps4 = "PS4"
    case ps5 = "PS5"
    case psp = "PSP"
    case vita = "PS Vita"

    var label: String { rawValue }
}

/// A name and its value in a list of details. The label is translated already.
struct DetailRow: Hashable {
    let label: String
    let value: String
}

/// Collects the rows of a list and leaves out the ones without value.
final class Details {
    private(set) var rows: [DetailRow] = []

    func add(_ label: String, _ value: String?) {
        if let value, value.isNotBlank { rows.append(DetailRow(label: label, value: value.trim())) }
    }

    func toText() -> String { rows.map { "\($0.label): \($0.value)" }.joined(separator: "\n") }

    /// One value of a list of rows.
    static func find(_ rows: [DetailRow], _ label: String) -> String? { rows.first { $0.label == t(label) }?.value }
}

/// How a job has ended.
enum OutcomeState {
    case good
    /// Done, but the user has to look at something.
    case warning
    case bad
}

/// What a job has done, in words for the page.
struct Outcome {
    let message: String
    var state = OutcomeState.good
    /// Files and folders that were created or changed.
    var files: [StorageEntry] = []
}
