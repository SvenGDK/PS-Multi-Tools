package com.psmultitools.core.packages

import com.psmultitools.core.io.MemorySource
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.IOException

class SourcesTest {
    /** The pages read the content of a package right after the opening. Nobody has the package to close it when that fails. */
    @Test
    fun `a package stays open only when its content is readable`() {
        for (name in listOf("ps3.pkg", "ps4.pkg", "ps5.pkg", "EBOOT.PBP")) {
            val source = CountingSource(MemorySource(TestData.read(name)))
            val info = PackageInfo.open(source, name)
            assertEquals(name, info.closeOnError { it.name })
            assertFalse(name, source.isClosed)
            assertThrows(name, IOException::class.java) { info.closeOnError { throw IOException("The memory card is gone.") } }
            assertTrue(name, source.isClosed)
        }
    }
}
