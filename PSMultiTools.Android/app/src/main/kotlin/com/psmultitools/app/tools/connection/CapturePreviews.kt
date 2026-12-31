package com.psmultitools.app.tools.connection

import android.util.LruCache
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import com.psmultitools.app.AppHost
import com.psmultitools.app.ui.Bitmaps
import com.psmultitools.core.captures.Capture
import com.psmultitools.core.captures.ConsoleCaptures
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.net.ConsoleFtp
import com.psmultitools.core.net.FtpAddress
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.io.IOException
import java.util.concurrent.CancellationException

/** Loads the small pictures of screenshots and videos over a connection of its own and remembers the last ones. */
internal class CapturePreviews(private val address: FtpAddress) {
    private val cache = object : LruCache<String, ImageBitmap>(MEMORY) {
        override fun sizeOf(key: String, value: ImageBitmap): Int = value.width * value.height * 4
    }
    private val missing = HashSet<String>()
    private val turn = Mutex()

    // The page can end the connection while another thread uses it, so both values change together.
    private var operation = Operation()
    private var ftp: ConsoleFtp? = null

    fun cached(capture: Capture): ImageBitmap? = cache.get(capture.path)

    /** Tiles that scroll out of sight before their turn are cancelled while they wait. */
    suspend fun load(capture: Capture): ImageBitmap? = turn.withLock {
        withContext(Dispatchers.IO) {
            cached(capture) ?: if (capture.path in missing) null else read(capture)
        }
    }

    /** Ends the connection. The next tile opens a new one. */
    fun close() {
        val (current, connection) = synchronized(this) {
            (operation to ftp).also {
                operation = Operation()
                ftp = null
            }
        }
        AppHost.scope.launch(Dispatchers.IO) {
            current.cancel()
            connection?.close()
        }
    }

    private fun read(capture: Capture): ImageBitmap? {
        val (current, connection) = synchronized(this) { operation to ftp }
        try {
            val data = current.watch(connection ?: connect(current)) { ConsoleCaptures.preview(it, capture, current) }
            val picture = data?.let { Bitmaps.decode(it, WIDTH) }?.asImageBitmap()
            if (picture == null) missing += capture.path else cache.put(capture.path, picture)
            return picture
        } catch (error: Exception) {
            // The tile keeps its symbol. Copying works without the small pictures.
            if (error is UserException || error is IOException) missing += capture.path
            return null
        }
    }

    private fun connect(current: Operation): ConsoleFtp {
        val connection = ConsoleFtp.connectToAny(address, current)
        val isWanted = synchronized(this) { (operation === current).also { if (it) ftp = connection } }
        if (isWanted) return connection
        connection.close()
        throw CancellationException()
    }

    private companion object {
        const val WIDTH = 480
        const val MEMORY = 64 shl 20
    }
}
