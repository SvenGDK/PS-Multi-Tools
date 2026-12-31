package com.psmultitools.app.tools.ps3

import android.util.LruCache
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import com.psmultitools.app.AppHost
import com.psmultitools.app.ui.Bitmaps
import com.psmultitools.core.io.Operation
import com.psmultitools.core.net.Web
import com.psmultitools.core.ps3.WebManClient
import com.psmultitools.core.ps3.WebManPath
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import java.util.concurrent.ConcurrentHashMap

/** Loads the pictures of games from the PS3 when they become visible. The last ones stay in the memory. */
internal class GamePictures(private val client: WebManClient) {
    // webMAN MOD answers only a few requests at the same time.
    private val threads = Dispatchers.IO.limitedParallelism(2)

    private val pictures = object : LruCache<String, ImageBitmap>((Runtime.getRuntime().maxMemory() / 8 / 1024).toInt()) {
        override fun sizeOf(key: String, value: ImageBitmap): Int = value.width * value.height * 4 / 1024
    }

    private val withoutPicture = ConcurrentHashMap.newKeySet<String>()

    /** True after an error, so the other pictures do not wait for a console that is gone. */
    @Volatile
    private var isDown = false
    private var round by mutableIntStateOf(0)

    /** The console answers again. */
    fun retry() {
        if (!isDown) return
        isDown = false
        round++
    }

    @Composable
    fun pictureOf(game: ConsoleGame): ImageBitmap? {
        val picture by produceState(pictures[game.path], game, this, round) { value = pictures[game.path] ?: load(game) }
        return picture
    }

    private suspend fun load(game: ConsoleGame): ImageBitmap? {
        if (game.picture.isEmpty() || game.path in withoutPicture) return null
        return inBackground(threads) { operation -> if (operation.isCancelled) null else read(game, operation) }
    }

    private fun read(game: ConsoleGame, operation: Operation): ImageBitmap? {
        val isOnConsole = !Web.isAddress(game.picture)
        // The console can come back, and the user can turn on the pictures from the internet. So these games do not count as games without a picture.
        val isClosed = if (isOnConsole) isDown else !AppHost.settings.current.loadsCovers
        if (isClosed) return null
        val data = try {
            if (isOnConsole) fromConsole(game.picture, operation) else Web.bytes(game.picture, operation, MOST)
        } catch (error: CancellationException) {
            throw error
        } catch (_: Exception) {
            if (isOnConsole) {
                isDown = true
                return null
            }
            null
        }
        val picture = data?.let { Bitmaps.decode(it, SIZE) }?.asImageBitmap()
        if (picture == null) withoutPicture += game.path else pictures.put(game.path, picture)
        return picture
    }

    private fun fromConsole(path: String, operation: Operation): ByteArray? {
        // Pictures of the system and of webMAN MOD only show the kind of a backup. The symbols of the app do that better.
        val isGeneral = !path.startsWith("/dev_") || path.startsWith("/dev_flash") || path.startsWith("/dev_hdd0/xmlhost/", ignoreCase = true) || path.contains("/icon_wm_", ignoreCase = true)
        return if (isGeneral) null else client.get(WebManPath.escape(WebManPath.unescape(path)), MOST, operation)
    }

    private companion object {
        const val SIZE = 384
        const val MOST = 4 shl 20
    }
}
