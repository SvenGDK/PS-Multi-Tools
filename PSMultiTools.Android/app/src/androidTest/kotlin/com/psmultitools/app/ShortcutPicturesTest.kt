package com.psmultitools.app

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.psmultitools.app.tools.builder.ShortcutPictures
import com.psmultitools.core.builder.Ps5Shortcut
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.packages.CheckState
import com.psmultitools.core.packages.Ps5Package
import com.psmultitools.core.packages.Ps5PackageCheck
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import java.io.ByteArrayOutputStream
import java.io.File
import kotlin.math.abs

/** Pictures of the user for a shortcut. Runs on a device, because the decoders belong to Android. */
@RunWith(AndroidJUnit4::class)
class ShortcutPicturesTest {
    private val quarters = intArrayOf(Color.RED, Color.GREEN, Color.BLUE, Color.WHITE)

    private fun picture(width: Int, height: Int, color: (x: Int, y: Int) -> Int): Bitmap =
        Bitmap.createBitmap(IntArray(width * height) { color(it % width, it / width) }, width, height, Bitmap.Config.ARGB_8888)

    private fun Bitmap.save(format: Bitmap.CompressFormat): ByteArray = ByteArrayOutputStream().also { compress(format, 100, it) }.toByteArray()

    /** A photo with another color in every quarter, as a camera stores it for this direction. */
    private fun photo(direction: Int): ByteArray {
        val width = 128
        val height = 80
        val lies = direction >= 5
        val stored = picture(if (lies) height else width, if (lies) width else height) { x, y ->
            val (u, v) = when (direction) {
                1 -> x to y
                2 -> width - 1 - x to y
                3 -> width - 1 - x to height - 1 - y
                4 -> x to height - 1 - y
                5 -> y to x
                6 -> width - 1 - y to x
                7 -> width - 1 - y to height - 1 - x
                else -> y to height - 1 - x
            }
            quarters[(if (u < width / 2) 0 else 1) + (if (v < height / 2) 0 else 2)]
        }
        val exif = "Exif".toByteArray() + byteArrayOf(0, 0, 'M'.code.toByte(), 'M'.code.toByte(), 0, 42, 0, 0, 0, 8, 0, 1, 1, 0x12, 0, 3, 0, 0, 0, 1, 0, direction.toByte(), 0, 0, 0, 0, 0, 0)
        val data = stored.save(Bitmap.CompressFormat.JPEG)
        return data.copyOf(2) + byteArrayOf(-1, 0xE1.toByte(), 0, (exif.size + 2).toByte()) + exif + data.copyOfRange(2, data.size)
    }

    private fun assertColor(place: String, expected: Int, found: Int) {
        val difference = maxOf(abs(Color.red(expected) - Color.red(found)), abs(Color.green(expected) - Color.green(found)), abs(Color.blue(expected) - Color.blue(found)))
        assertTrue("$place: ${Integer.toHexString(found)} instead of ${Integer.toHexString(expected)}", difference < 24)
    }

    @Test
    fun photosStandUpright() {
        for (direction in 1..8) for ((width, height) in listOf(128 to 80, 64 to 40, 320 to 200)) {
            val shown = ShortcutPictures.decode(photo(direction), width, height)
            assertEquals(width to height, shown.width to shown.height)
            for (i in 0..3) assertColor("direction $direction, $width x $height, quarter $i", quarters[i], shown.getPixel(width / 4 + i % 2 * width / 2, height / 4 + i / 2 * height / 2))
        }
    }

    @Test
    fun theMiddleOfLongPicturesStays() {
        val wide = picture(300, 100) { x, _ -> quarters[x / 100] }.save(Bitmap.CompressFormat.PNG)
        val high = picture(100, 300) { _, y -> quarters[y / 100] }.save(Bitmap.CompressFormat.PNG)
        for (data in listOf(wide, high)) for (size in listOf(100, 40, 150)) {
            val shown = ShortcutPictures.decode(data, size, size)
            for (x in intArrayOf(3, size / 2, size - 4)) for (y in intArrayOf(3, size / 2, size - 4)) assertColor("$x, $y of $size", quarters[1], shown.getPixel(x, y))
        }
    }

    @Test
    fun iconsKeepTheirTransparency() {
        val icon = picture(200, 200) { x, _ -> if (x < 100) Color.TRANSPARENT else Color.RED }.save(Bitmap.CompressFormat.PNG)
        val png = ShortcutPictures.toPng(icon, 512, 512)
        val shown = BitmapFactory.decodeByteArray(png, 0, png.size)
        assertEquals(512 to 512, shown.width to shown.height)
        assertEquals(0, Color.alpha(shown.getPixel(100, 256)))
        assertEquals(Color.RED, shown.getPixel(400, 256))
    }

    @Test
    fun otherFilesGiveAnError() {
        assertThrows(UserException::class.java) { ShortcutPictures.decode("This is only text.".toByteArray(), 512, 512) }
        assertThrows(UserException::class.java) { ShortcutPictures.decode(photo(1).copyOf(100), 512, 512) }
    }

    @Test
    fun aShortcutWithAPhotoIsRight() {
        val folder = File(InstrumentationRegistry.getInstrumentation().targetContext.cacheDir, "shortcut-test")
        folder.deleteRecursively()
        assertTrue(folder.mkdirs())
        try {
            val shortcut = Ps5Shortcut().apply {
                title = "Test"
                link = "https://example.org"
                icon = ShortcutPictures.forBuilder(photo(6))
            }
            val built = shortcut.build(DiskFolder(folder), "test.pkg", ShortcutPictures, Operation())
            Ps5Package.open(built.file).use { pack ->
                val report = Ps5PackageCheck.run(pack, shortcut.contentId, withContent = true, Operation())
                assertEquals(report.lines.joinToString("\n") { "${it.name}: ${it.text}" }, CheckState.Right, report.state)
                val icon = pack.readFile("icon0.png")!!
                assertColor("icon", quarters[0], BitmapFactory.decodeByteArray(icon, 0, icon.size).getPixel(100, 100))
            }
        } finally {
            folder.deleteRecursively()
        }
    }
}
