package com.psmultitools.core.json

/** Steps of a text that can be taken back. Only the differences are kept. */
internal class TextHistory {
    private class Change(val start: Int, val removed: String, val added: String) {
        val size: Int get() = removed.length + added.length
    }

    private class Step(val owner: String?) {
        val changes = ArrayList<Change>()
    }

    private val done = ArrayDeque<Step>()
    private val undone = ArrayDeque<Step>()
    private var size = 0
    private var canContinue = false

    val canUndo: Boolean get() = done.isNotEmpty()

    val canRedo: Boolean get() = undone.isNotEmpty()

    fun clear() {
        done.clear()
        undone.clear()
        size = 0
        canContinue = false
    }

    /**
     * Notes the difference between two texts. Changes with the same [owner] that follow each other are one step.
     * Without owner the change is a step of its own, except for letters that are typed one after the other.
     */
    fun add(old: String, new: String, owner: String?) {
        if (old == new) return
        val limit = minOf(old.length, new.length)
        var start = 0
        while (start < limit && old[start] == new[start]) start++
        var end = 0
        while (end < limit - start && old[old.length - end - 1] == new[new.length - end - 1]) end++
        val change = Change(start, old.substring(start, old.length - end), new.substring(start, new.length - end))
        size -= undone.sumOf { step -> step.changes.sumOf { it.size } }
        undone.clear()
        val last = done.lastOrNull()
        if (canContinue && last != null && (if (owner == TYPING) last.owner == TYPING && isNextLetter(last.changes.last(), change) else owner != null && owner == last.owner)) last.changes += change
        else done.addLast(Step(owner).also { it.changes += change })
        canContinue = true
        size += change.size
        while (done.size > MOST_STEPS || size > MOST_LETTERS && done.size > 1) size -= done.removeFirst().changes.sumOf { it.size }
    }

    /** The text before the last step, null when there is none. */
    fun undo(text: String): String? {
        val step = done.removeLastOrNull() ?: return null
        undone.addLast(step)
        canContinue = false
        return step.changes.asReversed().fold(text) { now, change -> now.replaceRange(change.start, change.start + change.added.length, change.removed) }
    }

    /** The text with the step that was taken back last, null when there is none. */
    fun redo(text: String): String? {
        val step = undone.removeLastOrNull() ?: return null
        done.addLast(step)
        canContinue = false
        return step.changes.fold(text) { now, change -> now.replaceRange(change.start, change.start + change.removed.length, change.added) }
    }

    private fun isNextLetter(last: Change, next: Change): Boolean = when {
        next.size > 2 || '\n' in next.added || '\n' in last.added -> false
        next.removed.isEmpty() -> last.removed.isEmpty() && next.start == last.start + last.added.length
        next.added.isEmpty() -> last.added.isEmpty() && (next.start == last.start || next.start + next.removed.length == last.start)
        else -> false
    }

    companion object {
        /** Owner of changes that come from a keyboard in the plain text. */
        const val TYPING = "\u0000"

        private const val MOST_STEPS = 1000
        private const val MOST_LETTERS = 4 shl 20
    }
}
