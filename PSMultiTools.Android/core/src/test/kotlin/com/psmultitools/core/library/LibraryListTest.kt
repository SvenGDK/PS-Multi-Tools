package com.psmultitools.core.library

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.files.BackupCandidate
import com.psmultitools.core.files.BackupInfo
import com.psmultitools.core.formats.FileKind
import com.psmultitools.core.io.DiskFile
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/** The filters, the search and the order of the library. */
class LibraryListTest {
    private fun entry(console: ConsoleId, title: String, id: String, group: String = "Games", name: String = "$title.iso", size: Long = 0, contentId: String = ""): LibraryEntry {
        val candidate = BackupCandidate(null, DiskFile(File(name)), title, emptyList())
        return LibraryEntry(candidate, FileKind.Unknown, BackupInfo(console, id = id, contentId = contentId, region = BackupInfo.regionOf(id, contentId), group = group), title, size = size)
    }

    private val games = listOf(
        entry(ConsoleId.PS4, "Beta", "CUSA00002", name = "b.pkg", size = 5), entry(ConsoleId.PS4, "alpha", "CUSA00003", name = "a.pkg", size = 50), entry(ConsoleId.PS4, "Alpha update", "CUSA00003", "Updates", "u.pkg", 7),
        entry(ConsoleId.PS3, "\u00c9clair", "BLES00001", size = 9), entry(ConsoleId.PS4, "Alpha update 2", "CUSA00003", "Updates", "v.pkg", 8), entry(ConsoleId.PSP, "Old game", "SLES01234", "PS1 classics", "EBOOT.PBP", 2),
    )
    private val discs = listOf(
        entry(ConsoleId.PS1, "One", "SLES-00001"), entry(ConsoleId.PS1, "Two", "SLUS-00002"), entry(ConsoleId.PS2, "Three", "SLUS-20002"), entry(ConsoleId.PS2, "Four", ""), entry(ConsoleId.PS1, "Five", "SLPS-00001"),
        entry(ConsoleId.PS1, "Six", "SLUS-00003"),
    )

    @Test
    fun `filters by group with games first`() {
        val list = LibraryList(games)
        assertEquals(listOf("All" to 6, "Games" to 3, "Updates" to 2, "PS1 classics" to 1), list.filters.map { it.label to it.count })
        assertEquals(listOf("Alpha update", "Alpha update 2"), list.find("Updates").map { it.title })
        assertEquals(6, list.find("Themes").size)
        assertEquals(emptyList<LibraryFilter>(), LibraryList(emptyList()).filters)
        assertEquals(emptyList<LibraryEntry>(), LibraryList(emptyList()).find("Games", "x"))
    }

    @Test
    fun `filters discs by region`() {
        val list = LibraryList(discs)
        assertEquals("All" to 6, list.filters.first().let { it.name to it.count })
        assertEquals("USA" to 3, list.filters[1].let { it.name to it.count })
        assertEquals(setOf("Europe", "Japan", "Other region"), list.filters.drop(2).map { it.name }.toSet())
        assertEquals(listOf("Six", "Three", "Two"), list.find("USA").map { it.title })
        assertEquals(listOf("Four"), list.find("Other region").map { it.title })
        // With a game of another console the groups count.
        assertEquals(listOf("All", "Games", "Updates", "PS1 classics"), LibraryList(discs + games).filters.map { it.name })
    }

    @Test
    fun `sorts and searches`() {
        val list = LibraryList(games)
        assertEquals(listOf("alpha", "Alpha update", "Alpha update 2", "Beta", "\u00c9clair", "Old game"), list.find().map { it.title })
        assertEquals(listOf("alpha", "\u00c9clair", "Alpha update 2", "Alpha update", "Beta", "Old game"), list.find(order = LibraryOrder.Size).map { it.title })
        assertEquals(listOf("BLES00001", "CUSA00002", "CUSA00003", "CUSA00003", "CUSA00003", "SLES01234"), list.find(order = LibraryOrder.Id).map { it.id })
        assertEquals(listOf("ISO", "PBP", "PKG", "PKG", "PKG", "PKG"), list.find(order = LibraryOrder.Format).map { it.format })
        assertEquals(listOf("Title", "ID", "Size, largest first", "Format"), LibraryOrder.entries.map { it.label })
        // Every word has to fit, in any order and without accents.
        assertEquals(listOf("\u00c9clair"), list.find(search = " eclair ").map { it.title })
        assertEquals(listOf("Alpha update", "Alpha update 2"), list.find(search = "UPDATE cusa00003").map { it.title })
        assertEquals(listOf("Alpha update 2"), list.find("Updates", "2").map { it.title })
        assertEquals(listOf("\u00c9clair"), list.find(search = "ps3").map { it.title })
        assertEquals(emptyList<String>(), list.find(search = "gamma").map { it.title })
    }

    @Test
    fun `describes an entry in short`() {
        assertEquals("CUSA00003  50\u00A0B", games[1].subtitle)
        assertEquals("", discs[3].subtitle)
        assertEquals(listOf("A", "AU", "\u00c9"), listOf(games[1], games[4], games[3]).map { it.initials })
        assertEquals("", entry(ConsoleId.PS1, "!!! ...", "").initials)
        assertEquals("Homebrew", entry(ConsoleId.PS4, "x", "CUSA00001", contentId = "IV0000-CUSA00001_00-0000000000000000").region)
        assertTrue(games.none { it.isFolder })
    }

    @Test
    fun `knows where the covers are`() {
        assertEquals(listOf("https://raw.githubusercontent.com/SvenGDK/PSMT-Covers/main/PS1/SLES-00001.jpg", "https://psxdatacenter.com/images/covers/P/O/SLES-00001.jpg"), discs[0].covers)
        assertEquals(emptyList<String>(), discs[3].covers)
        assertEquals(1, CoverAddresses.of(ConsoleId.PS1, "SLES-00001", "...").size)
        assertEquals(listOf("https://raw.githubusercontent.com/SvenGDK/PSMT-Covers/main/PSVita/PCSB00001.png"), CoverAddresses.of(ConsoleId.Vita, "PCSB00001", "x"))
        assertEquals(emptyList<String>(), CoverAddresses.of(ConsoleId.Vita, "TOOL00001", "x") + CoverAddresses.of(ConsoleId.PS3, "BLES00001", "x"))
    }
}
