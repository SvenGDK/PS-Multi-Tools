import Foundation

extension String {
    /// Compares sign by sign. `==` also takes two texts for the same that only look the same, for example "é" as one sign and as "e" with an accent behind
    /// it. An editor has to tell them apart, because the file changes.
    func isExactly(_ other: String) -> Bool { utf8.count == other.utf8.count && utf8.elementsEqual(other.utf8) }
}
