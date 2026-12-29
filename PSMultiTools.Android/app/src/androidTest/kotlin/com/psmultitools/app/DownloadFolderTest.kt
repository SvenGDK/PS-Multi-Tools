package com.psmultitools.app

import android.os.Build
import android.os.Environment
import android.os.ParcelFileDescriptor
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.uniqueName
import com.psmultitools.core.io.write
import com.psmultitools.core.text.Language
import com.psmultitools.core.text.Texts
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

/** The folder Download, where files of other apps and of earlier installations lie. The shell plays the other app. */
@RunWith(AndroidJUnit4::class)
class DownloadFolderTest {
    private val folder = DiskFolder(File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS), "PSMultiToolsTest"))

    private fun shell(command: String): String =
        ParcelFileDescriptor.AutoCloseInputStream(InstrumentationRegistry.getInstrumentation().uiAutomation.executeShellCommand(command)).use { it.readBytes().decodeToString() }

    /** The messages are English, whatever language the device has. */
    @Before
    fun useEnglish() = Texts.use(Language.English, emptyMap())

    @Before
    fun create() {
        // Older versions let every app with the permission change all files.
        assumeTrue(Build.VERSION.SDK_INT >= 30)
        shell("mkdir ${folder.file.path}")
        shell("cp /system/etc/hosts ${folder.file.path}/a.txt")
    }

    @After
    fun remove() {
        shell("rm -r ${folder.file.path}")
    }

    @Test
    fun aFileOfAnotherAppStaysAsItIs() {
        assertTrue((folder.find("a.txt") as StorageFile).isLocked)
        val error = assertThrows(UserException::class.java) { folder.create("a.txt") }
        assertTrue(error.message, "another app" in error.message.orEmpty())
        assertEquals("a (2).txt", folder.uniqueName("a.txt"))
        val own = folder.write("a (2).txt", "own".toByteArray())
        assertFalse(own.isLocked)
        assertEquals(6L, folder.write("a (2).txt", "second".toByteArray()).size)
        assertEquals("b.txt", folder.uniqueName("b.txt"))
    }
}
