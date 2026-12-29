package com.psmultitools.core.packages

import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.UserException
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.junit.runners.Parameterized

/** Reads and checks right and damaged packages. The desktop version has made the same list with its own classes. */
@RunWith(Parameterized::class)
class PackageScenariosTest(private val name: String, private val line: String) {
    @Test
    fun `gives the same result as the desktop version`() {
        val (_, test, base, fileName, changes, neighbor) = line.split('|')
        val data = TestData.read(base)
        val source = MemorySource(TestData.change(data, changes))
        val neighbors: (String) -> RandomSource? = { if (it.equals(neighbor, ignoreCase = true)) MemorySource(TestData.change(data, line.substringAfterLast('|'))) else null }
        val actual = Dump.attempt {
            when (test) {
                "info" -> PackageInfo.open(source, fileName, neighbor = neighbors).use { Dump.of(it) }
                "tables" -> Ps5Package.open(source, fileName, neighbors).use { pack ->
                    Ps5PackageTables.read(pack, Ps5PackageTables.readConfiguration(pack)).joinToString("") { table ->
                        "[${table.title}] ${table.columns.joinToString(" | ")}\n" + table.rows.joinToString("") { "  ${it.joinToString(" | ")}\n" }
                    }
                }
                else -> check(source, fileName, neighbors, test)
            }
        }
        assertEquals(expected.getValue(name).trimEnd(), actual.trimEnd())
    }

    private fun check(source: RandomSource, fileName: String, neighbors: (String) -> RandomSource?, test: String): String = Ps5Package.open(source, fileName, neighbors).use { pack ->
        val log = StringBuilder()
        val contentId = if (test == "other") "UP0002-PPSA54321_00-SAMPLEGAME000006" else "UP0002-PPSA54321_00-SAMPLEGAME000005"
        val report = Ps5PackageCheck.run(pack, contentId, test != "quick", Operation { log.append("  log: $it\n") }) { imageProblems[name]?.let { throw UserException(it) } ?: SampleImage }
        Dump.of(report) + log
    }

    /** The programs of the test package. */
    private object SampleImage : Ps5ImageContent {
        override val paths = listOf("data/level.bin", "eboot.bin", "sce_module/libc.prx", "sce_sys/about/right.sprx", "sce_sys/keystone")

        override fun readStart(path: String, count: Int): ByteArray = when (path) {
            "eboot.bin" -> TestData.read("eboot.bin")
            "sce_module/libc.prx" -> TestData.read("libc.prx")
            else -> ByteArray(100)
        }

        override fun close() {}
    }

    companion object {
        /** What the class that opens images says about these packages. */
        private val imageProblems = mapOf(
            "check-store" to "The game files of store packages are encrypted with a key that only a console has. They cannot be extracted.",
            "check-place" to "The file system of the package is damaged.",
            "check-no-image" to "The passcode or the key is wrong.",
        )
        private val expected = TestData.sections("expected.txt")

        @JvmStatic
        @Parameterized.Parameters(name = "{0}")
        fun scenarios(): List<Array<String>> = TestData.text("scenarios.txt").lines().filter { it.isNotEmpty() }.map { arrayOf(it.substringBefore('|'), it) }

        private operator fun List<String>.component6(): String = this[5]
    }
}
