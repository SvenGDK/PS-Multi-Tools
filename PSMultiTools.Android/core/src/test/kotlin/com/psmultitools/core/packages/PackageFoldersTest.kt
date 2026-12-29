package com.psmultitools.core.packages

import com.psmultitools.core.formats.FileKind
import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFolder
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.junit.runners.Parameterized
import java.io.File
import java.util.zip.ZipInputStream

/** Reads folders with games and checks folders with apps. The desktop version has made the same list with its own classes. */
@RunWith(Parameterized::class)
class PackageFoldersTest(private val name: String) {
    @get:Rule
    val temporary = TemporaryFolder()

    @Test
    fun `gives the same result as the desktop version`() {
        val folder = temporary.newFolder("game", name.substringAfter('/'))
        ZipInputStream(checkNotNull(javaClass.getResourceAsStream("/packages/trees.zip"))).use { archive ->
            for (entry in generateSequence { archive.nextEntry }.filter { it.name.startsWith("$name/") }) {
                File(folder, entry.name.removePrefix("$name/")).apply { parentFile.mkdirs() }.writeBytes(archive.readBytes())
            }
        }
        val first = expected.getValue(name).lineSequence().first().takeIf { it.startsWith("kind = ") }?.plus("\n").orEmpty()
        val actual = (first + Dump.attempt { run(DiskFolder(folder)) }).replace(folder.path, "<folder>").replace('\\', '/')
        assertEquals(expected.getValue(name).trimEnd(), actual.trimEnd())
    }

    private fun run(folder: StorageFolder): String {
        val log = StringBuilder()
        return when (name.substringBefore('/')) {
            "launch" -> {
                val result = Ps5LaunchCheck.run(folder, Operation { log.append("  log: $it\n") })
                Dump.of(result.report) + "  packed: ${if (result.canBePacked) "yes" else "no"}, unsigned: ${if (result.hasUnsigned) "yes" else "no"}\n" + log
            }
            "executables" -> Ps5Executables.find(folder, setOf("skipped"))
                .joinToString("") { (path, file) -> "$path ${Ps5Executables.identify(file)} ${if (Ps5Executables.canStart(file)) "starts" else "does not start"}\n" }
            else -> {
                // The first line tells the kind, which the app finds out before it opens something.
                val kind = expected.getValue(name).lineSequence().first().removePrefix("kind = ").let { text -> FileKind.entries.find { it.name == text } ?: FileKind.OtherFolder }
                val entry = if (name.contains("/file-")) folder.list().filterIsInstance<DiskFile>().first { it.name.startsWith("param.", ignoreCase = true) } else folder
                PackageInfo.open(entry, kind, folder).use { Dump.of(it) }
            }
        }
    }

    companion object {
        private val expected = TestData.sections("trees.txt")

        @JvmStatic
        @Parameterized.Parameters(name = "{0}")
        fun names(): List<String> = expected.keys.toList()
    }
}
