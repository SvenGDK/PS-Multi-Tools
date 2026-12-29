package com.psmultitools.core.extract

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.packages.CheckLine
import com.psmultitools.core.packages.CheckState
import com.psmultitools.core.packages.Ps5Package
import com.psmultitools.core.packages.Ps5PackageCheck
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class Ps5ProgramReaderTest {
    private val operation = Operation()

    @Test
    fun `reads the start of every file`() {
        for ((name, data) in listOf("ps5-app" to TestPackages.ps5App, "ps5-plain" to TestPackages.ps5Plain, "ps5-zlib" to TestPackages.ps5Zlib)) {
            val file = MemoryFile("$name.pkg", data)
            Ps5Image.open(file, if (name == "ps5-app") TestPackages.ZEROS else TestPackages.PASSCODE, operation).use { image ->
                assertTrue(image.files.any { it.size > 0x10000 })
                for (packed in image.files) {
                    val content = image.readFile(packed.path, operation)
                    for (count in listOf(0, 1, 100, 0x10000)) {
                        assertArrayEquals("$name ${packed.path} $count", content.copyOf(minOf(count, content.size)), image.readStart(packed.path, count))
                    }
                }
                assertThrows(UserException::class.java) { image.readStart("missing.bin", 10) }
            }
            assertFalse(file.isOpen)
        }
    }

    @Test
    fun `names unreadable files`() {
        Ps5Image.open(MemoryFile("old.pkg", TestPackages.ps5Old), TestPackages.PASSCODE, operation).use { image ->
            val problems = image.files.mapNotNull { file ->
                try {
                    image.readStart(file.path, 0x10000)
                    null
                } catch (error: UserException) {
                    error.message
                }
            }
            assertEquals(2, problems.size)
            assertTrue(problems[0], problems[0].contains("cannot be read"))
        }
    }

    @Test
    fun `gives the package check its programs`() {
        val file = MemoryFile("app.pkg", TestPackages.ps5App)
        val report = Ps5Package.open(file.open(), "app.pkg") { null }.use { pack ->
            assertTrue(pack.isFakeSigned)
            Ps5PackageCheck.run(pack, "", true, operation) { Ps5ProgramReader.open(file, operation) }
        }
        // eboot.bin of this package is noise.
        assertTrue(report.lines.toString(), CheckLine(CheckState.Wrong, "eboot.bin", "This is not a program.") in report.lines)
        assertEquals(CheckState.Warning, report.state)
        assertEquals("kstuff accepts this package, but the app in it cannot start.", report.summary)
        assertFalse(file.isOpen)
    }
}
