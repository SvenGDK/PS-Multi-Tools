import Foundation

/// How a check has ended.
enum CheckState {
    case right
    case warning
    case wrong
    /// Nothing tells whether it is right.
    case unknown
}

/// One line of a report. `name` is what was checked, for example a part of a package or a file.
struct CheckLine: Hashable {
    let state: CheckState
    let name: String
    let text: String
}

/// What a check has found.
struct CheckReport: Hashable {
    /// The state of everything together.
    let state: CheckState
    /// The answer in one or two sentences.
    let summary: String
    let lines: [CheckLine]
}
