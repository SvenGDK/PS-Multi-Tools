package com.psmultitools.app.tools.builder

import android.annotation.SuppressLint
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import androidx.core.graphics.createBitmap
import com.psmultitools.app.ui.Bitmaps
import com.psmultitools.core.builder.PictureConverter
import com.psmultitools.core.builder.Ps5Shortcut
import com.psmultitools.core.imaging.DdsImage
import com.psmultitools.core.imaging.PictureSize
import com.psmultitools.core.imaging.Pictures
import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.UserException
import com.psmultitools.core.text.t
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.IOException
import kotlin.math.ceil

/** Pictures of the user for a shortcut: photos, screenshots and textures of the consoles. */
internal object ShortcutPictures : PictureConverter {
    override fun toPng(picture: ByteArray, width: Int, height: Int): ByteArray {
        val png = ByteArrayOutputStream()
        if (!decode(picture, width, height).compress(Bitmap.CompressFormat.PNG, 100, png)) throw UserException(t("The picture is damaged."))
        return png.toByteArray()
    }

    /** A picture that the builder can read. Android knows more formats, for example the photos of many phones (HEIC). They become PNG files. */
    fun forBuilder(picture: ByteArray): ByteArray {
        try {
            Pictures.sizeOf(picture)
            return picture
        } catch (_: FormatException) {
            val size = sizeOf(picture, directionOf(picture))
            val factor = minOf(1f, Ps5Shortcut.BACKGROUND_WIDTH / maxOf(size.width, size.height).toFloat())
            return toPng(picture, maxOf(1, (size.width * factor).toInt()), maxOf(1, (size.height * factor).toInt()))
        }
    }

    /** The upright picture in an exact size. It fills the size, and what stands out is cut off. */
    fun decode(picture: ByteArray, width: Int, height: Int): Bitmap {
        val data = if (DdsImage.isDds(picture)) Pictures.toDisplayable(picture) else picture
        val direction = directionOf(data)
        val size = sizeOf(data, direction)
        // A long picture has to be read large enough for its short side.
        val needed = maxOf(size.width, size.height) * factorOf(size, width, height)
        val source = Bitmaps.decode(data, maxOf(1, ceil(needed).toInt())) ?: throw UserException(t("The picture is damaged."))
        val factor = factorOf(if (isLying(direction)) PictureSize(source.height, source.width) else PictureSize(source.width, source.height), width, height)
        val matrix = Matrix().apply {
            postTranslate(-source.width / 2f, -source.height / 2f)
            postRotate(if (direction in 3..4) 180f else if (direction in 5..6) 90f else if (direction in 7..8) 270f else 0f)
            if (direction in intArrayOf(2, 4, 5, 7)) postScale(-1f, 1f)
            postScale(factor, factor)
            postTranslate(width / 2f, height / 2f)
        }
        val result = createBitmap(width, height)
        result.setHasAlpha(source.hasAlpha())
        Canvas(result).drawBitmap(source, matrix, Paint(Paint.FILTER_BITMAP_FLAG))
        source.recycle()
        return result
    }

    private fun factorOf(size: PictureSize, width: Int, height: Int): Float = maxOf(width / size.width.toFloat(), height / size.height.toFloat())

    /** The size of the upright picture. */
    private fun sizeOf(data: ByteArray, direction: Int): PictureSize {
        val known = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(data, 0, data.size, known)
        return when {
            // Also tells the user which formats work.
            known.outWidth <= 0 || known.outHeight <= 0 -> Pictures.sizeOf(data)
            isLying(direction) -> PictureSize(known.outHeight, known.outWidth)
            else -> PictureSize(known.outWidth, known.outHeight)
        }
    }

    /** Cameras store every photo as the sensor sees it, together with a number from 1 to 8. 1 is upright, 2, 4, 5 and 7 are mirrored, from 5 on the photo lies on its side. */
    @SuppressLint("ExifInterface") // The app does not need the library that this check recommends: the errors of this class are older than Android 8.
    private fun directionOf(data: ByteArray): Int = try {
        android.media.ExifInterface(ByteArrayInputStream(data)).getAttributeInt(android.media.ExifInterface.TAG_ORIENTATION, 1)
    } catch (_: IOException) {
        1
    }

    private fun isLying(direction: Int) = direction in 5..8
}
