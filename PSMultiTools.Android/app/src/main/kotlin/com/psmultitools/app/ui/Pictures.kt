package com.psmultitools.app.ui

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.unit.Dp
import com.psmultitools.app.theme.*
import com.psmultitools.core.imaging.JpegXrImage
import com.psmultitools.core.imaging.Picture
import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.UserException
import com.psmultitools.core.text.t
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream

/** Reads PNG, JPEG, JPEG XR, WebP, GIF and BMP pictures. */
object Bitmaps {
    /** Decodes a picture that is at least as large as needed, but not much larger. Null when the data is no picture. */
    fun decode(data: ByteArray, size: Int): Bitmap? {
        if (JpegXrImage.isJpegXr(data)) {
            return try {
                bitmapOf(JpegXrImage.decode(data, size))
            } catch (_: FormatException) {
                null
            }
        }
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(data, 0, data.size, bounds)
        val largest = maxOf(bounds.outWidth, bounds.outHeight)
        if (largest <= 0) return null
        val options = BitmapFactory.Options()
        while (largest / (options.inSampleSize.coerceAtLeast(1) * 2) >= size) options.inSampleSize = options.inSampleSize.coerceAtLeast(1) * 2
        return BitmapFactory.decodeByteArray(data, 0, data.size, options)
    }

    /** Any readable picture as JPG in its own size. */
    fun toJpg(data: ByteArray): ByteArray {
        val bitmap = if (JpegXrImage.isJpegXr(data)) bitmapOf(JpegXrImage.decode(data)) else decode(data, Int.MAX_VALUE) ?: throw UserException(t("The picture is damaged."))
        val jpg = ByteArrayOutputStream()
        if (!bitmap.compress(Bitmap.CompressFormat.JPEG, 95, jpg)) throw UserException(t("The picture could not be written as JPG."))
        return jpg.toByteArray()
    }

    private fun bitmapOf(picture: Picture): Bitmap = Bitmap.createBitmap(picture.argb, picture.width, picture.height, Bitmap.Config.ARGB_8888)
}

/** A picture that is decoded on another thread. Null until it is ready. */
@Composable
fun rememberPicture(data: ByteArray?, size: Int = 512): ImageBitmap? {
    val picture by produceState<ImageBitmap?>(null, data) { value = data?.let { withContext(Dispatchers.Default) { Bitmaps.decode(it, size)?.asImageBitmap() } } }
    return picture
}

/** The icon of a game, or a symbol when it has none. */
@Composable
fun GameIcon(data: ByteArray?, fallback: ImageVector, size: Dp, modifier: Modifier = Modifier) {
    val picture = rememberPicture(data, 256)
    Box(modifier.size(size).clip(MaterialTheme.shapes.small).background(palette.bgControl), Alignment.Center) {
        if (picture == null) Icon(fallback, null, Modifier.size(size * 0.5f), palette.fgDim) else Image(picture, null, Modifier.size(size), contentScale = ContentScale.Crop)
    }
}
