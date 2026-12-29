package com.psmultitools.core.packages

import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.Operation
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.junit.runners.Parameterized
import java.io.File

/** Checks and joins disc backups and split packages. The desktop version has made the same list with its own classes. */
@RunWith(Parameterized::class)
class PackagePartsTest(private val name: String, private val commands: String) {
    @get:Rule
    val temporary = TemporaryFolder()

    @Test
    fun `gives the same result as the desktop version`() {
        val isDisc = name.startsWith("disc/")
        val files = if (isDisc) SplitSamples.disc() else SplitSamples.packages()
        SplitSamples.change(files, commands)
        val folder = temporary.newFolder("parts")
        for ((path, data) in files) File(folder, path).apply { parentFile.mkdirs() }.writeBytes(data)
        val actual = Dump.attempt { if (isDisc) runDisc(DiskFolder(folder)) else runSplit(DiskFolder(folder)) }
        assertEquals(expected.getValue(name).trimEnd(), actual.trimEnd())
    }

    private fun runDisc(folder: DiskFolder): String {
        val list = DiskFile(File(folder.file, "app.json"))
        val log = StringBuilder()
        val operation = Operation { log.append("  log: $it\n") }
        return "list = ${if (Ps5DiscBackup.isList(list)) "yes" else "no"}\n" + Dump.attempt {
            val backup = Ps5DiscBackup.open(list, folder)
            buildString {
                append("parts = ${backup.parts.joinToString(", ") { it.name }}\nsize = ${backup.size}\nchecksums = ${if (backup.hasChecksums) "yes" else "no"}\ncontent = ${backup.readContentId()}\n")
                append(Dump.attempt { Dump.of(backup.check(operation)) })
                append(Dump.attempt { "joined = ${Dump.hash((backup.join(folder, "joined.pkg", operation) as DiskFile).file.readBytes())}\n" })
                append(log)
            }
        }
    }

    private fun runSplit(folder: DiskFolder): String = buildString {
        val found = PackageMerger.find(folder)
        for (set in found.sets) {
            append("set ${set.name} = ${set.parts.joinToString(", ") { it.name }}\n  size = ${set.size}\n  problem = ${set.problem ?: "none"}\n")
            val log = StringBuilder()
            append(Dump.attempt { "  merged = ${Dump.hash((PackageMerger.merge(set, folder.folder("target"), Operation { log.append("  log: $it\n") }) as DiskFile).file.readBytes())}\n" }).append(log)
            append("  found again = ${PackageMerger.findWith(set.parts.last(), folder.list().filterIsInstance<DiskFile>())?.parts?.size ?: "no"}\n")
        }
        append("skipped = ${found.skipped.joinToString(", ")}\n")
    }

    companion object {
        private val expected = TestData.sections("parts-expected.txt")

        @JvmStatic
        @Parameterized.Parameters(name = "{0}")
        fun scenarios(): List<Array<String>> = TestData.text("parts.txt").lines().filter { it.isNotEmpty() }.map { arrayOf(it.substringBefore('|'), it.substringAfter('|')) }
    }
}
