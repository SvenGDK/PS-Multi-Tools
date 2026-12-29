package com.psmultitools.app.tools.media

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Paint
import android.graphics.Typeface
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.util.LruCache
import androidx.compose.foundation.Canvas
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.core.graphics.createBitmap
import com.psmultitools.app.AppHost
import com.psmultitools.app.AppLog
import com.psmultitools.app.storage.Documents
import com.psmultitools.app.theme.*
import com.psmultitools.app.ui.Text
import com.psmultitools.core.imaging.DdsImage
import com.psmultitools.core.imaging.Picture
import com.psmultitools.core.imaging.Pictures
import com.psmultitools.core.imaging.smaller
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.asInputStream
import com.psmultitools.core.io.hasAt
import com.psmultitools.core.io.i32le
import com.psmultitools.core.io.indexOf
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.readFully
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.u32le
import com.psmultitools.core.text.t
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.util.concurrent.ConcurrentHashMap

/** The groups of the filter, in their order. */
internal enum class MediaKind {
    Video,
    Sound,
    Picture,
    Font,
    Text,
    Other,
    ;

    val label: String
        get() = when (this) {
            Video -> t("Videos")
            Sound -> t("Sounds")
            Picture -> t("Pictures")
            Font -> t("Fonts")
            Text -> t("Texts")
            Other -> t("Other files")
        }

    val icon: ImageVector
        get() = when (this) {
            Video -> AppIcons.Film
            Sound -> AppIcons.FileMusic
            Picture -> AppIcons.Image
            Font -> AppIcons.Type
            Text -> AppIcons.FileText
            Other -> AppIcons.File
        }
}

/** A picture in the size that the page needs. [width] and [height] are the ones of the file. */
internal class ShownPicture(val bitmap: ImageBitmap, val width: Int, val height: Int) {
    val sizeText: String get() = t("{0} x {1} pixels", width, height)

    /** False when the file has more details than the bitmap. */
    val isComplete: Boolean get() = bitmap.width >= width && bitmap.height >= height
}

/** A text, or a note why there is none. */
internal class ShownText(val text: String, val note: String = "")

/** A font with its own name. */
internal class ShownFont(val name: String, val typeface: Typeface)

/**
 * A file that the pages can show, from a folder or a resource file. The functions read the file, so they belong on a worker thread.
 * @param path Starts at the opened folder or resource file.
 * @param kind The group of the filter.
 */
internal abstract class MediaItem(val key: String, val path: String, val size: Long, val kind: MediaKind) {
    val name: String = path.substringAfterLast('/')
    val folder: String = path.substringBeforeLast('/', "")
    val extension: String = FileNames.extension(name)

    /** How the page shows the file. It differs from [kind] for files without preview. */
    open val view: MediaKind get() = kind

    /** True when a small picture of it takes so much time or memory that the app makes only one at a time. */
    val isHeavy: Boolean get() = view == MediaKind.Video || size > HEAVY

    /** True for textures, which other apps cannot open. */
    val isTexture: Boolean get() = extension == ".dds"

    /** True for sounds that other apps cannot play. */
    val isAtrac9: Boolean get() = extension == ".at9"

    /** The file itself, null when it is a part of another file. */
    open val file: StorageFile? get() = null

    /** For the player, null when the file is no sound or video. */
    open val playable: Playable? get() = null

    abstract fun open(): RandomSource

    /** The picture, or one picture of a video. Its longer side has at least [side] pixels when the file has that many. */
    fun picture(side: Int): ShownPicture {
        if (view != MediaKind.Video) return open().use { PictureReader.read(it, side) }
        return PictureReader.ofVideo(file?.let { Documents.addressOf(it) } ?: throw UserException(t("There is no preview for this kind of file.")), side)
    }

    open fun font(): ShownFont = throw UserException(t("This file is not a readable font."))

    open fun text(): ShownText = ShownText("", t("There is no preview for this kind of file."))

    private companion object {
        const val HEAVY = 24L shl 20
    }
}

/** Reads pictures in the size that the page shows, so large ones do not fill the memory. */
internal object PictureReader {
    /** Android refuses to draw bitmaps with more than 100 MB. */
    private const val MAX_BYTES = 64L shl 20
    private const val HEADER = 1 shl 20
    private const val TAIL = 64
    private const val PNG_START = 0x89.toByte()
    private val PNG_END = "IEND".toByteArray()
    private val JPG_END = byteArrayOf(0xFF.toByte(), 0xD9.toByte())

    fun read(source: RandomSource, side: Int): ShownPicture {
        val header = source.readUpTo(0, HEADER)
        if (DdsImage.isDds(header)) return TextureReader(source, header).read(side)
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeStream(source.asInputStream(), null, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) {
            // This tells the user whether the file is damaged or no picture at all.
            Pictures.sizeOf(header)
            throw UserException(t("The picture is damaged."))
        }
        val options = BitmapFactory.Options()
        var step = 1
        while (maxOf(bounds.outWidth, bounds.outHeight) / (step * 2) >= side || bounds.outWidth.toLong() / step * (bounds.outHeight / step) * 4 > MAX_BYTES) step *= 2
        options.inSampleSize = step
        val bitmap = BitmapFactory.decodeStream(source.asInputStream(), null, options) ?: throw UserException(t("The picture is damaged."))
        if (isEmpty(bitmap) && isCut(source)) throw UserException(t("The picture is damaged."))
        return ShownPicture(bitmap.asImageBitmap(), bounds.outWidth, bounds.outHeight)
    }

    /** Android shows as much as it can read of a damaged file, and that can be nothing at all. */
    private fun isEmpty(bitmap: Bitmap): Boolean {
        val row = IntArray(bitmap.width)
        return (0 until bitmap.height).all { y ->
            bitmap.getPixels(row, 0, bitmap.width, 0, y, bitmap.width, 1)
            row.all { it == 0 || it == android.graphics.Color.BLACK }
        }
    }

    /** True when the end of a PNG or JPG file is missing. */
    private fun isCut(source: RandomSource): Boolean {
        val end = source.readUpTo(maxOf(0, source.size - TAIL), TAIL)
        return if (source.readUpTo(0, 1).firstOrNull() == PNG_START) end.indexOf(PNG_END) < 0 else end.indexOf(JPG_END) < 0
    }

    fun bitmapOf(picture: Picture): Bitmap = Bitmap.createBitmap(picture.argb, picture.width, picture.height, Bitmap.Config.ARGB_8888).apply { setHasAlpha(!picture.isOpaque) }

    /** One picture of a video. The first ones are often black, so this takes a later one. */
    fun ofVideo(address: Uri, side: Int): ShownPicture = MediaMetadataRetriever().run {
        try {
            setDataSource(AppHost.context, address)
            fun number(key: Int) = extractMetadata(key)?.toIntOrNull() ?: 0
            val isTurned = number(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION) % 180 != 0
            val width = number(if (isTurned) MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT else MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)
            val height = number(if (isTurned) MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH else MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)
            val time = minOf(number(MediaMetadataRetriever.METADATA_KEY_DURATION) / 4L, 3000) * 1000
            val scale = minOf(1.0, side.toDouble() / maxOf(1, width, height))
            val frame = if (Build.VERSION.SDK_INT >= 27 && width > 0 && height > 0) {
                getScaledFrameAtTime(time, MediaMetadataRetriever.OPTION_CLOSEST_SYNC, maxOf(1, (width * scale).toInt()), maxOf(1, (height * scale).toInt()))
            } else {
                getFrameAtTime(time)
            }
            if (frame == null) throw UserException(t("There is no preview for this kind of file."))
            ShownPicture(frame.asImageBitmap(), if (width > 0) width else frame.width, if (height > 0) height else frame.height)
        } finally {
            release()
        }
    }

    /** Two letters of a font. They are white, so the page can give them its own color. */
    fun ofFont(typeface: Typeface, side: Int): ShownPicture {
        val bitmap = createBitmap(side, side)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            this.typeface = typeface
            textSize = side * 0.5f
            textAlign = Paint.Align.CENTER
            color = android.graphics.Color.WHITE
        }
        val widest = side * 0.8f
        val width = paint.measureText(SAMPLE)
        if (width > widest) paint.textSize *= widest / width
        android.graphics.Canvas(bitmap).drawText(SAMPLE, side / 2f, side / 2f - (paint.ascent() + paint.descent()) / 2, paint)
        return ShownPicture(bitmap.asImageBitmap(), side, side)
    }

    private const val SAMPLE = "Aa"
}

/**
 * Reads a texture (DDS) in the size that the page shows. Most textures contain smaller versions of themselves, then one of them is enough.
 * This decodes all others in strips, because a complete one can need more memory than a device has.
 */
private class TextureReader(private val source: RandomSource, private val header: ByteArray) {
    private val width = header.u32le(16).toInt()
    private val height = header.u32le(12).toInt()
    private val dataStart = if (header.size >= 148 && header.hasAt(84, "DX10")) 148 else 128

    /** Bytes of 4 x 4 pixels, 0 when the file has the pixels one by one. */
    private val blockSize: Int = when (if (header.i32le(80) and 4 != 0) String(header, 84, 4, Charsets.ISO_8859_1) else "") {
        "DXT1", "ATI1", "BC4U" -> 8
        "DXT2", "DXT3", "DXT4", "DXT5", "ATI2", "BC5U" -> 16
        "DX10" -> when (header.i32le(128)) {
            in 70..72, in 79..81 -> 8
            in 73..78, in 82..84, in 94..99 -> 16
            else -> 0
        }
        else -> 0
    }

    fun read(side: Int): ShownPicture {
        val size = DdsImage.sizeOf(header)
        val picture = if (blockSize == 0) DdsImage.decode(source.readUpTo(0, MAX_PLAIN)).smaller(side) else readBlocks(side)
        return ShownPicture(PictureReader.bitmapOf(picture).asImageBitmap(), size.width, size.height)
    }

    private fun readBlocks(side: Int): Picture {
        var level = 0
        var start = dataStart.toLong()
        val levels = header.i32le(28).coerceIn(1, 16)
        while (level + 1 < levels && maxOf(width, height) shr (level + 1) >= side) {
            val next = start + bytesOf(width shr level, height shr level)
            if (next + bytesOf(width shr (level + 1), height shr (level + 1)) > source.size) break
            start = next
            level++
        }
        return readLevel(maxOf(1, width shr level), maxOf(1, height shr level), start, side)
    }

    private fun bytesOf(width: Int, height: Int): Long = blocksOf(width).toLong() * blocksOf(height) * blockSize

    private fun blocksOf(pixels: Int): Int = (maxOf(1, pixels) + 3) / 4

    private fun readLevel(width: Int, height: Int, start: Long, side: Int): Picture {
        val step = maxOf(1, maxOf(width, height) / side)
        if (step == 1) return decode(width, height, start)
        val line = blocksOf(width).toLong() * blockSize
        val result = IntArray(maxOf(1, width / step) * maxOf(1, height / step))
        // A strip has complete blocks and complete squares of the result.
        val rows = step * 4 * maxOf(1, 16 / step)
        for (row in 0 until height step rows) {
            val strip = decode(width, minOf(rows, height - row), start + row / 4 * line)
            shrink(strip, step, result, maxOf(1, width / step), row / step)
        }
        return Picture(maxOf(1, width / step), maxOf(1, height / step), result)
    }

    /** Decodes a part of the texture as a file of its own. */
    private fun decode(width: Int, height: Int, start: Long): Picture {
        val size = bytesOf(width, height).toInt()
        val part = ByteArray(dataStart + size)
        header.copyInto(part, 0, 0, dataStart)
        part.putI32le(12, height)
        part.putI32le(16, width)
        part.putI32le(28, 1)
        if (source.size - start < size) throw UserException(t("The DDS picture is incomplete."))
        source.readFully(start, part, dataStart, size)
        return DdsImage.decode(part)
    }

    /** Writes the mean color of each square into the result. Colors count as much as they are visible, so transparent parts leave no dark edges. */
    private fun shrink(strip: Picture, step: Int, result: IntArray, width: Int, firstRow: Int) {
        for (y in 0 until strip.height / step) {
            if ((firstRow + y + 1) * width > result.size) return
            for (x in 0 until width) {
                var alpha = 0L
                var red = 0L
                var green = 0L
                var blue = 0L
                for (row in y * step until y * step + step) {
                    for (i in row * strip.width + x * step until row * strip.width + minOf(x * step + step, strip.width)) {
                        val pixel = strip.argb[i]
                        val part = pixel ushr 24
                        alpha += part
                        red += (pixel ushr 16 and 255) * part
                        green += (pixel ushr 8 and 255) * part
                        blue += (pixel and 255) * part
                    }
                }
                if (alpha > 0) result[(firstRow + y) * width + x] = ((alpha / (step * step)).toInt() shl 24) or ((red / alpha).toInt() shl 16) or ((green / alpha).toInt() shl 8) or (blue / alpha).toInt()
            }
        }
    }

    private companion object {
        /** Textures without compression are small in practice. */
        const val MAX_PLAIN = (128 shl 20) + 256
    }
}

/** Small pictures for the tiles. A tile asks for its picture when it becomes visible, and the last ones stay in the memory. */
internal class Thumbnails {
    private val readers = Dispatchers.IO.limitedParallelism(4)
    private val heavyReader = Dispatchers.IO.limitedParallelism(1)

    private val pictures = object : LruCache<String, ImageBitmap>((Runtime.getRuntime().maxMemory() / 6 / 1024).toInt()) {
        override fun sizeOf(key: String, value: ImageBitmap): Int = value.width * value.height * 4 / 1024
    }

    private val missing = ConcurrentHashMap.newKeySet<String>()

    fun clear() {
        pictures.evictAll()
        missing.clear()
    }

    fun find(item: MediaItem): ImageBitmap? = pictures[item.key]

    @Composable
    fun of(item: MediaItem): ImageBitmap? {
        val picture by produceState(pictures[item.key], item.key) { value = pictures[item.key] ?: load(item) }
        return picture
    }

    /** Tiles that scroll out of sight give up their place in the queue. */
    private suspend fun load(item: MediaItem): ImageBitmap? {
        if (item.key in missing || item.view != MediaKind.Picture && item.view != MediaKind.Video && item.view != MediaKind.Font) return null
        return withContext(if (item.isHeavy) heavyReader else readers) {
            val picture = try {
                if (item.view == MediaKind.Font) PictureReader.ofFont(item.font().typeface, SIDE).bitmap else item.picture(SIDE).bitmap
            } catch (error: Exception) {
                AppLog.info("Media", "No preview of ${item.path}: $error")
                null
            } catch (error: OutOfMemoryError) {
                AppLog.warn("Media", "No preview of ${item.path}", error)
                null
            }
            if (picture == null) missing += item.key else pictures.put(item.key, picture)
            picture
        }
    }

    private companion object {
        const val SIDE = 256
    }
}
