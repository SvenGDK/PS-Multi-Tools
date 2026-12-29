package com.psmultitools.core.library

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.files.BackupGroups
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.simpleFormOf
import com.psmultitools.core.text.t

/** A choice above the list. The name is English. */
data class LibraryFilter(val name: String, val count: Int) {
    val label: String get() = t(name)
}

/** How the entries are sorted. */
enum class LibraryOrder(private val text: String) {
    Title(mark("Title")),
    Id(mark("ID")),
    Size(mark("Size, largest first")),
    Format(mark("Format")),
    ;

    val label: String get() = t(text)

    internal val comparator: Comparator<LibraryEntry>
        get() {
            val names = Texts.collator()
            val byTitle = Comparator<LibraryEntry> { a, b -> names.compare(a.title, b.title) }
            return when (this) {
                Title -> byTitle
                Id -> compareBy<LibraryEntry> { it.id.uppercase() }.then(byTitle)
                Size -> compareByDescending<LibraryEntry> { it.size }.then(byTitle)
                Format -> compareBy<LibraryEntry> { it.format.uppercase() }.then(byTitle)
            }
        }
}

/** The entries of a library with their filters. Make a new one when an entry is added or changed. */
class LibraryList(val entries: List<LibraryEntry>) {
    /** PS1 and PS2 discs are all games, so a library with nothing else is filtered by the region. */
    private val isByRegion = entries.all { it.console == ConsoleId.PS1 || it.console == ConsoleId.PS2 }

    /** The filters: all, games, and the others with the most entries first. Empty when there are no entries. */
    val filters: List<LibraryFilter> = if (entries.isEmpty()) emptyList() else {
        val groups = entries.groupingBy(::filterOf).eachCount().map { LibraryFilter(it.key, it.value) }
        listOf(LibraryFilter(ALL, entries.size)) + groups.sortedWith(compareByDescending<LibraryFilter> { it.name == BackupGroups.GAMES }.thenByDescending { it.count })
    }

    /**
     * The entries that fit.
     * @param filter Name of a filter, or [ALL].
     * @param search Words that all have to be in the title, the ID or the format.
     */
    fun find(filter: String = ALL, search: String = "", order: LibraryOrder = LibraryOrder.Title): List<LibraryEntry> {
        val words = simpleFormOf(search).split(' ').filter { it.isNotEmpty() }
        val group = if (filters.any { it.name == filter }) filter else ALL
        return entries.filter { entry -> (group == ALL || filterOf(entry) == group) && fits(entry, words) }.sortedWith(order.comparator)
    }

    private fun filterOf(entry: LibraryEntry): String = if (isByRegion) entry.region.ifEmpty { mark("Other region") } else entry.group

    private fun fits(entry: LibraryEntry, words: List<String>): Boolean =
        words.isEmpty() || simpleFormOf("${entry.title} ${entry.id} ${entry.format} ${t(entry.format)} ${entry.console.label}").let { text -> words.all { it in text } }

    companion object {
        /** Name of the filter that shows everything. */
        val ALL: String = mark("All")
    }
}
