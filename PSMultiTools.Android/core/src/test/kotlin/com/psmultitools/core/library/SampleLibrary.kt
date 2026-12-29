package com.psmultitools.core.library

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.Expected
import com.psmultitools.core.at
import com.psmultitools.core.files.GameTitles
import com.psmultitools.core.files.SampleTree
import com.psmultitools.core.files.value
import com.psmultitools.core.int
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.Operation
import com.psmultitools.core.items
import com.psmultitools.core.string
import java.io.File
import java.util.concurrent.ConcurrentLinkedQueue

/** What a scan of the library has found, by path. */
internal class Scan(val found: Map<String, LibraryEntry>, val skipped: Map<String, String>)

/** Small backups of all consoles in a folder of the test. */
internal class SampleLibrary(val root: File) {
    val expected = Expected.read("library/scans.json")

    init {
        SampleTree.extract("library/tree.zip", root)
        for (part in expected.at("packages").items) {
            val (path, name) = part.items.take(2).map { it.string }
            val (start, count) = part.items.drop(2).map { it.int }
            File(root, path).apply { parentFile!!.mkdirs() }.writeBytes(SampleTree.packageOf(name).copyOfRange(start, start + count))
        }
        val names = Expected.read("files/names.json")
        GameTitles.ps1 = GameTitles(names.value("ps1"))
        GameTitles.ps2 = GameTitles(GameTitles.decode(SampleTree.bytesOf(names.at("ps2"))!!))
    }

    fun scan(consoles: Set<ConsoleId>, scanner: LibraryScanner = LibraryScanner(), operation: Operation = Operation(), below: String = ""): Scan {
        val found = ConcurrentLinkedQueue<LibraryEntry>()
        val skipped = ConcurrentLinkedQueue<SkippedBackup>()
        scanner.scan(DiskFolder(File(root, below)), consoles, operation, found::add, skipped::add)
        check(found.size == found.distinctBy { it.path }.size && skipped.size == skipped.distinctBy { it.path }.size) { "An entry was reported twice." }
        return Scan(found.associateBy { it.path }, skipped.associate { it.path to it.reason })
    }

    companion object {
        /** The lists belong to the whole program, so a test must not leave its own ones. */
        fun forgetTitles() {
            GameTitles.ps1 = GameTitles("")
            GameTitles.ps2 = GameTitles("")
        }
    }
}
