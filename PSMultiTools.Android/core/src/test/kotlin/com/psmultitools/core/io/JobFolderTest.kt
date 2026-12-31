package com.psmultitools.core.io

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class JobFolderTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val folder get() = DiskFolder(temporary.root)

    private val data = "text".toByteArray()

    private fun paths(): List<String> = temporary.root.walk().drop(1).map { it.toRelativeString(temporary.root).replace(File.separatorChar, '/') }.sorted().toList()

    private fun fail(block: (JobFolder) -> Unit) {
        val error = assertThrows(UserException::class.java) {
            JobFolder(folder).orNothing {
                block(it)
                throw UserException("The drive is gone.")
            }
        }
        assertEquals("The drive is gone.", error.message)
    }

    @Test
    fun `a failed job leaves nothing behind`() {
        fail { job ->
            job.shared("Results").write("a.txt", data)
            job.shared("Results").folder("Game").folder("deep").write("b.txt", data)
            job.write("c.txt", data)
            job.folder("Other").write("d.txt", data)
            assertEquals(4, job.fileCount)
        }
        assertEquals(emptyList<String>(), paths())
    }

    @Test
    fun `the results of another job stay`() {
        fail { job ->
            // Both jobs start before the folder exists.
            val results = job.shared("Results")
            results.write("own.txt", data)
            JobFolder(folder).shared("Results").write("other.txt", data)
            results.folder("Game").write("a.txt", data)
        }
        assertEquals(listOf("Results", "Results/other.txt"), paths())
    }

    @Test
    fun `older files stay`() {
        folder.folder("Results").folder("Game").write("old.txt", data)
        folder.folder("Results").write("replaced.txt", data)
        fail { job ->
            val results = job.shared("Results")
            results.write("replaced.txt", "new".toByteArray())
            results.folder("Game").write("new.txt", data)
        }
        assertEquals(listOf("Results", "Results/Game", "Results/Game/old.txt", "Results/replaced.txt"), paths())
        assertEquals("new", temporary.root.resolve("Results/replaced.txt").readText())
    }

    @Test
    fun `a job without files leaves no empty folder`() {
        val job = JobFolder(folder)
        job.shared("Results")
        assertTrue(temporary.root.resolve("Results").isDirectory)
        assertEquals(0, job.fileCount)
        job.undo()
        assertEquals(emptyList<String>(), paths())
    }

    @Test
    fun `a finished job keeps its files`() {
        assertEquals("a.txt", JobFolder(folder).orNothing { it.shared("Results").write("a.txt", data).name })
        assertEquals(listOf("Results", "Results/a.txt"), paths())
    }
}
