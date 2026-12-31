import Foundation

/// Steps of a text that can be taken back. Only the differences are kept.
final class TextHistory {
    /// All places count UTF-16 units.
    private struct Change {
        let start: Int
        let removed: [UInt16]
        let added: [UInt16]

        var size: Int { removed.count + added.count }

        var hasLineEnd: Bool { added.contains(10) }
    }

    private struct Step {
        let owner: String?
        var changes: [Change]

        var size: Int { changes.reduce(0) { $0 + $1.size } }
    }

    /// Owner of changes that come from a keyboard in the plain text.
    static let typing = "\0"

    private static let mostSteps = 1000
    private static let mostLetters = 4 << 20

    private var done: [Step] = []
    private var undone: [Step] = []
    private var size = 0
    private var canContinue = false

    var canUndo: Bool { !done.isEmpty }

    var canRedo: Bool { !undone.isEmpty }

    func clear() {
        done = []
        undone = []
        size = 0
        canContinue = false
    }

    /// Notes the difference between two texts. Changes with the same owner that follow each other are one step.
    /// Without owner the change is a step of its own, except for letters that are typed one after the other.
    func add(_ old: String, _ new: String, _ owner: String?) {
        if old.isExactly(new) { return }
        let old = Array(old.utf16)
        let new = Array(new.utf16)
        let limit = min(old.count, new.count)
        var start = 0
        while start < limit && old[start] == new[start] { start += 1 }
        var end = 0
        while end < limit - start && old[old.count - end - 1] == new[new.count - end - 1] { end += 1 }
        let change = Change(start: start, removed: Array(old[start..<old.count - end]), added: Array(new[start..<new.count - end]))
        size -= undone.reduce(0) { $0 + $1.size }
        undone = []
        if canContinue, let last = done.last, continues(last, change, owner) {
            done[done.count - 1].changes.append(change)
        } else {
            done.append(Step(owner: owner, changes: [change]))
        }
        canContinue = true
        size += change.size
        while done.count > Self.mostSteps || (size > Self.mostLetters && done.count > 1) { size -= done.removeFirst().size }
    }

    private func continues(_ last: Step, _ change: Change, _ owner: String?) -> Bool {
        if owner == Self.typing { return last.owner == Self.typing && isNextLetter(last.changes.last!, change) }
        return owner != nil && owner == last.owner
    }

    /// The text before the last step, nil when there is none.
    func undo(_ text: String) -> String? {
        guard let step = done.popLast() else { return nil }
        undone.append(step)
        canContinue = false
        var signs = Array(text.utf16)
        for change in step.changes.reversed() { signs.replaceSubrange(change.start..<change.start + change.added.count, with: change.removed) }
        return String(decoding: signs, as: UTF16.self)
    }

    /// The text with the step that was taken back last, nil when there is none.
    func redo(_ text: String) -> String? {
        guard let step = undone.popLast() else { return nil }
        done.append(step)
        canContinue = false
        var signs = Array(text.utf16)
        for change in step.changes { signs.replaceSubrange(change.start..<change.start + change.removed.count, with: change.added) }
        return String(decoding: signs, as: UTF16.self)
    }

    private func isNextLetter(_ last: Change, _ next: Change) -> Bool {
        if next.size > 2 || next.hasLineEnd || last.hasLineEnd { return false }
        if next.removed.isEmpty { return last.removed.isEmpty && next.start == last.start + last.added.count }
        if next.added.isEmpty { return last.added.isEmpty && (next.start == last.start || next.start + next.removed.count == last.start) }
        return false
    }
}
