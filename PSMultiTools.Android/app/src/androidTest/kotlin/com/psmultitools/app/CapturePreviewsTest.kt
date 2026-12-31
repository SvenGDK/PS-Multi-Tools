package com.psmultitools.app

import android.graphics.Bitmap
import android.graphics.Color
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.psmultitools.app.net.HomeNetwork
import com.psmultitools.app.tools.connection.CapturePreviews
import com.psmultitools.core.captures.ConsoleCaptures
import com.psmultitools.core.io.Operation
import com.psmultitools.core.net.ConsoleFtp
import com.psmultitools.core.net.TestFtpServer
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import java.io.ByteArrayOutputStream

/** The small pictures of the screenshots, with a small server on this device. */
@RunWith(AndroidJUnit4::class)
class CapturePreviewsTest {
    private val server = TestFtpServer()

    @Before
    fun prepare() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        HomeNetwork.permission?.let { instrumentation.uiAutomation.grantRuntimePermission(instrumentation.targetContext.packageName, it) }
    }

    @After
    fun finish() = server.close()

    private fun waitForConnections(count: Int) {
        val end = System.nanoTime() + 10_000_000_000
        while (server.openConnections != count && System.nanoTime() < end) Thread.sleep(20)
        assertEquals(count, server.openConnections)
    }

    @Test
    fun leavingThePageClosesTheConnection() {
        val bitmap = Bitmap.createBitmap(64, 36, Bitmap.Config.ARGB_8888).apply { eraseColor(Color.RED) }
        val picture = ByteArrayOutputStream().also { bitmap.compress(Bitmap.CompressFormat.JPEG, 80, it) }.toByteArray()
        for (name in listOf("20260201_090000_00000001.jpg", "20260201_090000_00000002.jpg")) server.put("/user/av_contents/photo/NPXS40087/PPSA01234/0ff/$name", picture)
        val operation = Operation()
        val captures = ConsoleFtp.connect(server.address, operation).use { ConsoleCaptures.list(it, operation) }
        assertEquals(2, captures.size)
        waitForConnections(0)

        val previews = CapturePreviews(server.address)
        assertNotNull(runBlocking { previews.load(captures[0]) })
        waitForConnections(1)
        previews.close()
        waitForConnections(0)
        // The user comes back. Known pictures need no connection.
        assertNotNull(runBlocking { previews.load(captures[0]) })
        waitForConnections(0)
        assertNotNull(runBlocking { previews.load(captures[1]) })
        waitForConnections(1)
        previews.close()
        waitForConnections(0)
        assertTrue(server.commands.count { it == "QUIT" } == 3)
    }
}
