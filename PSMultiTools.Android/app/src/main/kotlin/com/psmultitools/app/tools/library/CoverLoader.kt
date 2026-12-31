package com.psmultitools.app.tools.library

import android.util.LruCache
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import com.psmultitools.app.AppHost
import com.psmultitools.app.AppLog
import com.psmultitools.app.ui.Bitmaps
import com.psmultitools.core.io.Operation
import com.psmultitools.core.library.LibraryCovers
import com.psmultitools.core.library.LibraryEntry
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import java.util.concurrent.ConcurrentHashMap

/** Loads the covers of the library when they become visible. The last ones stay in the memory. */
internal class CoverLoader(private val covers: LibraryCovers) {
    private val threads = Dispatchers.IO.limitedParallelism(4)

    private val pictures = object : LruCache<LibraryEntry, ImageBitmap>((Runtime.getRuntime().maxMemory() / 6 / 1024).toInt()) {
        override fun sizeOf(key: LibraryEntry, value: ImageBitmap): Int = value.width * value.height * 4 / 1024
    }

    private val withoutPicture = ConcurrentHashMap.newKeySet<LibraryEntry>()

    /** True when the last look could load covers from the internet. */
    private var wasOnline = AppHost.settings.current.loadsCovers

    /** Looks for all covers again, for example after the network was away. */
    fun reset() = withoutPicture.clear()

    @Composable
    fun coverOf(entry: LibraryEntry): ImageBitmap? {
        val picture by produceState(pictures[entry], entry) { value = pictures[entry] ?: load(entry) }
        return picture
    }

    private suspend fun load(entry: LibraryEntry): ImageBitmap? = coroutineScope {
        // The user has changed the setting. Games without a picture can have one now.
        if (AppHost.settings.current.loadsCovers != wasOnline) {
            wasOnline = !wasOnline
            withoutPicture.clear()
        }
        if (entry in withoutPicture) return@coroutineScope null
        val operation = Operation()
        val picture = async(threads) { read(entry, operation) }
        try {
            picture.await()
        } catch (error: CancellationException) {
            // The user has scrolled on. The place in the queue belongs to the covers that are visible now.
            operation.cancel()
            throw error
        }
    }

    private fun read(entry: LibraryEntry, operation: Operation): ImageBitmap? {
        val picture = try {
            covers.find(entry, operation)?.let { Bitmaps.decode(it, SIZE) }?.asImageBitmap()
        } catch (error: CancellationException) {
            throw error
        } catch (error: Exception) {
            AppLog.warn("Library", "The cover of ${entry.path} cannot be read", error)
            null
        }
        if (picture == null) withoutPicture += entry else pictures.put(entry, picture)
        return picture
    }

    private companion object {
        const val SIZE = 384
    }
}
