package com.psmultitools.app

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.psmultitools.app.tools.connection.KeptFiles
import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.readAll
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

/** Copies of files that only stay for a moment, for example of a payload from another app. */
@RunWith(AndroidJUnit4::class)
class KeptFilesTest {
    private val context = InstrumentationRegistry.getInstrumentation().targetContext
    private val received = File(context.cacheDir, "kept files test")
    private val kept = KeptFiles("kept files test")

    @After
    fun close() {
        received.deleteRecursively()
        File(context.filesDir, "kept files test").deleteRecursively()
    }

    private fun receive(path: String, text: String): StorageFile = File(received, path).run {
        parentFile!!.mkdirs()
        writeText(text)
        DiskFile(this)
    }

    private fun read(address: String): String? = kept.find(address)?.run { open().use { it.readAll() }.decodeToString() }

    @Test
    fun filesWithTheSameNameStayApart() {
        val first = kept.keep(receive("one/payload.elf", "first")).first
        val second = kept.keep(receive("two/payload.elf", "second")).first
        assertNotEquals(first, second)
        received.deleteRecursively()
        assertEquals(listOf("first", "second"), listOf(read(first), read(second)))
        assertEquals("payload.elf", kept.find(first)?.name)
        kept.forget(first)
        assertNull(read(first))
        assertEquals("second", read(second))
    }

    @Test
    fun aNewVersionReplacesTheOldCopy() {
        val address = kept.keep(receive("payload.elf", "first")).first
        assertEquals(address, kept.keep(receive("payload.elf", "second")).first)
        assertEquals("second", read(address))
    }

    @Test
    fun otherFilesAreNeverDeleted() {
        val address = kept.keep(receive("payload.elf", "first")).first
        kept.forget("")
        kept.forget("file:///")
        kept.forget(File(context.filesDir, "kept files test").toURI().toString())
        kept.forget(File(received, "payload.elf").toURI().toString())
        assertEquals("first", read(address))
        assertEquals("first", File(received, "payload.elf").readText())
    }
}
