package com.psmultitools.app.tools.consoles

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.util.LruCache
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.animateScrollBy
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.psmultitools.app.theme.*
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.Bitmaps
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.Text
import com.psmultitools.core.imaging.DdsImage
import com.psmultitools.core.imaging.Pictures
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.hasAt
import com.psmultitools.core.io.u16be
import com.psmultitools.core.io.u16le
import com.psmultitools.core.io.u32be
import com.psmultitools.core.io.u32le
import com.psmultitools.core.net.FtpEntry
import com.psmultitools.core.net.RemotePath
import com.psmultitools.core.ps5.HomebrewEntry
import com.psmultitools.core.ps5.HomebrewManager
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream
import java.io.IOException

/** Converts pictures of the user, for example photos, into the format and size that the pages of websrv use. */
internal object HomebrewPictures {
    /** Icons of the console have this size. */
    const val ICON = 512

    /** Pictures of ROMs can be covers with small text. */
    const val ROM = 1024

    /** A PNG or JPG file with sides of at most [size] pixels. A file that fits already stays as it is. */
    fun convert(picture: ByteArray, isPng: Boolean, size: Int): ByteArray {
        // Android reads all common formats itself, but not the textures of the consoles.
        val data = if (DdsImage.isDds(picture)) Pictures.toDisplayable(picture) else picture
        val known = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(data, 0, data.size, known)
        val turn = turnOf(data)
        if (maxOf(known.outWidth, known.outHeight) in 1..size && known.outMimeType == (if (isPng) "image/png" else "image/jpeg") && turn == 0f) return data
        val bitmap = Bitmaps.decode(data, size)
        if (bitmap == null) {
            // Tells which formats work when this is none of them.
            Pictures.sizeOf(data)
            throw UserException(t("The picture is damaged."))
        }
        val factor = minOf(1f, size.toFloat() / maxOf(bitmap.width, bitmap.height))
        val matrix = Matrix().apply {
            postScale(factor, factor)
            postRotate(turn)
        }
        val upright = Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, matrix, true)
        val result = ByteArrayOutputStream()
        if (!upright.compress(if (isPng) Bitmap.CompressFormat.PNG else Bitmap.CompressFormat.JPEG, 92, result)) throw UserException(t("The picture is damaged."))
        return result.toByteArray()
    }

    /** Degrees for turning a photo clockwise. Cameras store it lying and note the direction at the start of the file. */
    private fun turnOf(data: ByteArray): Float {
        val start = (0 until minOf(data.size, 1 shl 16)).firstOrNull { data[it] == 'E'.code.toByte() && data.hasAt(it, "Exif\u0000\u0000") }?.plus(6) ?: return 0f
        val isLittle = data.hasAt(start, "II")
        fun short(at: Int) = if (isLittle) data.u16le(at) else data.u16be(at)
        return try {
            val list = start + (if (isLittle) data.u32le(start + 4) else data.u32be(start + 4)).toInt()
            val direction = (0 until short(list)).map { list + 2 + it * 12 }.firstOrNull { short(it) == 0x0112 }?.let { short(it + 8) }
            when (direction) {
                3 -> 180f
                6 -> 90f
                8 -> 270f
                else -> 0f
            }
        } catch (_: IndexOutOfBoundsException) {
            0f
        }
    }

}

/** Loads the pictures of ROMs one after the other and remembers the last ones. */
internal class RomPictures(private val manager: HomebrewManager) {
    private val cache = object : LruCache<String, ImageBitmap>(MEMORY) {
        override fun sizeOf(key: String, value: ImageBitmap): Int = value.width * value.height * 4
    }
    private val missing = HashSet<String>()
    private val lock = Mutex()

    /** Changes with every new picture, so the visible rows load theirs again. */
    var version by mutableIntStateOf(0)
        private set

    fun cached(rom: FtpEntry): ImageBitmap? = cache.get(rom.path)

    /** Rows that scroll out of sight before their turn stop waiting. */
    suspend fun load(entry: HomebrewEntry, rom: FtpEntry): ImageBitmap? = lock.withLock {
        withContext(Dispatchers.IO) { cached(rom) ?: if (rom.path in missing) null else read(entry, rom) }
    }

    fun clear() {
        cache.evictAll()
        missing.clear()
        version++
    }

    fun forget(rom: FtpEntry) {
        cache.remove(rom.path)
        missing -= rom.path
        version++
    }

    private fun read(entry: HomebrewEntry, rom: FtpEntry): ImageBitmap? = try {
        val picture = manager.picture(entry, rom, Operation())?.let { Bitmaps.decode(it, SIZE) }?.asImageBitmap()
        if (picture == null) missing += rom.path else cache.put(rom.path, picture)
        picture
    } catch (_: UserException) {
        // The row keeps its symbol. After a lost connection the next visit tries it again.
        null
    } catch (_: IOException) {
        null
    }

    private companion object {
        const val SIZE = 320
        const val MEMORY = 32 shl 20
    }
}

/**
 * A ROM or media file on the console. A tap opens it.
 * @param pictures Null for media files, which have no pictures.
 * @param content The opened part. Its parameter says whether the file has a picture.
 */
@Composable
internal fun HomebrewFileRow(
    entry: HomebrewEntry,
    file: FtpEntry,
    folder: String,
    pictures: RomPictures?,
    isOpen: Boolean,
    onOpen: () -> Unit,
    content: @Composable ColumnScope.(Boolean) -> Unit,
) {
    val picture by produceState(pictures?.cached(file), file.path, pictures?.version) { value = pictures?.cached(file) ?: pictures?.load(entry, file) }
    AppCard(padding = PaddingValues(0.dp), spacing = 0.dp) {
        Row(
            Modifier.fillMaxWidth().clickable(onClickLabel = if (isOpen) t("Close") else t("Open"), role = Role.Button, onClick = onOpen).heightIn(min = 56.dp).padding(horizontal = 12.dp, vertical = 8.dp),
            Arrangement.spacedBy(12.dp),
            Alignment.CenterVertically,
        ) {
            if (pictures != null) RomPicture(picture, 44.dp)
            Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                Text(file.name, style = MaterialTheme.typography.bodyLarge, color = palette.fg, maxLines = if (isOpen) 5 else 2, overflow = TextOverflow.Ellipsis)
                val place = RemotePath.folderOf(file.path).removePrefix(folder.trimEnd('/')).trim('/')
                Hint(Texts.listOf(listOf(ByteSize.format(file.size), place)), maxLines = if (isOpen) 5 else 1)
            }
            Icon(if (isOpen) AppIcons.ChevronUp else AppIcons.ChevronDown, null, Modifier.size(20.dp), palette.fgDim)
        }
        if (isOpen) {
            Row(Modifier.padding(start = 12.dp, end = 12.dp, top = 4.dp, bottom = 12.dp), Arrangement.spacedBy(12.dp)) {
                if (picture != null) RomPicture(picture, 112.dp)
                Column(Modifier.weight(1f), Arrangement.spacedBy(8.dp)) { content(picture != null) }
            }
        }
    }
}

/**
 * Shows a file as a whole after the user has opened it. Its name stays on the screen even when the open part is taller than the page.
 * @param covered Height of the system bar over the lower end of the list.
 */
internal suspend fun LazyListState.show(file: FtpEntry, covered: Int) {
    // The row gets its new size with the next two frames.
    repeat(2) { withFrameNanos {} }
    val view = layoutInfo
    val row = view.visibleItemsInfo.firstOrNull { it.key == file.path } ?: return
    val hidden = row.offset + row.size - (view.viewportEndOffset - view.afterContentPadding - covered)
    animateScrollBy(if (row.offset < 0) row.offset.toFloat() else hidden.coerceIn(0, row.offset).toFloat())
}

@Composable
private fun RomPicture(picture: ImageBitmap?, size: Dp) = Box(Modifier.size(size).clip(MaterialTheme.shapes.small).background(palette.bgControl), Alignment.Center) {
    if (picture == null) Icon(AppIcons.Gamepad2, null, Modifier.size(size * 0.45f), palette.fgMuted) else Image(picture, null, Modifier.fillMaxSize(), contentScale = ContentScale.Fit)
}
