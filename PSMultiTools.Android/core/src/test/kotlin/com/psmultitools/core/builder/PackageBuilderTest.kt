package com.psmultitools.core.builder

import com.psmultitools.core.extract.TestPackages
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.media.MemoryFolder
import com.psmultitools.core.media.bytes
import org.junit.Assert.assertEquals
import org.junit.Test

/** Builds packages from the same files as the C# program and compares every byte, all notes and all messages. */
class PackageBuilderTest {
    @Test
    fun `packages are the same as those of the desktop program`() {
        val expected = BuildData.groups("packages-expected.txt")
        val differences = ArrayList<String>()
        var count = 0
        for (case in Samples.read(BuildData.lines("packages.txt"))) {
            val source = BuildData.folderOf(case)
            for (kind in listOf("packed", "stored")) {
                if ((if (kind == "packed") "stored" else "packed") in case.options) continue
                val name = "${case.name} $kind"
                differences += BuildData.compare(name, expected[name], build(case, source, kind))
                count++
            }
        }
        assertEquals("", differences.joinToString("\n"))
        assertEquals(expected.size, count)
    }

    private fun build(case: Samples.Case, source: MemoryFolder, kind: String): List<String> {
        val lines = ArrayList<String>()
        val log = ArrayList<String>()
        val target = MemoryFolder("target")
        try {
            val files = Ps5AppFiles.of(source, Operation())
            lines += files.replacedPrograms.map { "replaced $it" }
            files.findProblem(Operation())?.let { lines += "problem $it" }
            val options = Ps5PackageOptions(
                option(case, "passcode") ?: Ps5PackageOptions.DEFAULT_PASSCODE, kind == "packed", "addon" in case.options, option(case, "key") ?: Ps5PackageOptions.DEFAULT_ENTITLEMENT_KEY,
            )
            val result = Ps5PackageBuilder.build(files, target, "${case.name}-$kind.pkg", options, Operation { log += it }, BuildData::encrypt)
            lines += result.notes.map { "note $it" }
            lines += log.map { "log $it" }
            lines += "file ${result.file.size} ${TestPackages.hash(result.file.bytes())}"
        } catch (error: UserException) {
            lines += log.map { "log $it" }
            lines += "error ${error.message}"
            assertEquals("Files are left after an error.", emptySet<String>(), target.entries.keys)
        }
        return lines
    }

    private fun option(case: Samples.Case, name: String) = case.options.firstOrNull { it.startsWith("$name=") }?.substringAfter('=')
}
