package com.psmultitools.core.imaging

import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.Operation
import com.psmultitools.core.text.t
import java.util.concurrent.CancellationException

/** JPEG XR pictures (.jxr, .wdp, .hdp). The PS5 stores its screenshots in this format while the TV shows HDR. */
object JpegXrImage {
    private const val LARGEST_REDUCTION = 16

    /** A phone has not enough memory for more. The largest pictures of the consoles have 3840 x 2160 pixels. */
    private const val MAX_PIXELS = 1L shl 25
    private val videoColors = setOf(JpegXrColors.Yuv420, JpegXrColors.Yuv422, JpegXrColors.Yuv444)

    fun isJpegXr(data: ByteArray): Boolean = JpegXrContainer.isJpegXr(data)

    /** Size of the upright picture. The first part of the file is enough when it contains the tags. */
    fun sizeOf(data: ByteArray): PictureSize = guard {
        val container = readContainer(data)
        val (width, height) = try {
            JpegXrHeader(JpegXrBitReader(data), container.imageOffset, withPackets = false).run { width to height }
        } catch (error: FormatException) {
            if (container.width <= 0 || container.height <= 0) throw error
            Pictures.checkSize(container.width.toLong(), container.height.toLong())
            container.width to container.height
        }
        if (container.orientation > 3) PictureSize(height, width) else PictureSize(width, height)
    }

    /**
     * The upright picture. HDR pictures become ordinary sRGB pictures: only the parts that are brighter than white get darker.
     * @param minSize For previews: the result can be smaller, but its longer side has at least this number of pixels. 0 for the full size.
     */
    fun decode(data: ByteArray, minSize: Int = 0, operation: Operation? = null): Picture = guard {
        val container = readContainer(data)
        val header = JpegXrHeader(JpegXrBitReader(data), container.imageOffset, withPackets = true)
        checkColors(header, data.size)
        var reduction = 1
        while (minSize > 0 && reduction < LARGEST_REDUCTION && maxOf(header.width, header.height) / (reduction * 2) >= minSize) reduction *= 2
        Pictures.checkSize(header.width.toLong(), header.height.toLong(), MAX_PIXELS * reduction * reduction)

        // The profile tells if the numbers are HDR colors. Pictures with 10 bits and without a profile only come from HDR programs.
        val isPq = if (container.profileLength == 0) header.depth == JpegXrDepth.Bit10
        else JpegXrProfile.isPq(data.copyOfRange(container.profileOffset, container.profileOffset + container.profileLength))
        val decoder = JpegXrDecoder(data, header, reduction)
        val painter = JpegXrPainter(header, decoder.width, decoder.height, container.orientation, isPq, container.isPremultiplied)
        if (container.alphaOffset > 0 && header.alpha == null) {
            val alphaHeader = JpegXrHeader(JpegXrBitReader(data), container.alphaOffset, withPackets = true)
            checkColors(alphaHeader, data.size)
            if (alphaHeader.width != header.width || alphaHeader.height != header.height || alphaHeader.alpha != null) throw damagedPicture()
            painter.readAlpha(JpegXrDecoder(data, alphaHeader, reduction), alphaHeader.depth, operation)
        }
        decoder.decode(painter, operation)
        painter.finish()
    }

    /** Everything that the parts of the decoder do not check on their own ends here as an error in the file. */
    private inline fun <T> guard(block: () -> T): T = try {
        block()
    } catch (error: CancellationException) {
        throw error
    } catch (error: RuntimeException) {
        throw FormatException(t("The picture is damaged."), error)
    } catch (error: OutOfMemoryError) {
        throw FormatException(t("The picture is too large to be shown."), error)
    }

    private fun readContainer(data: ByteArray): JpegXrContainer = JpegXrContainer.read(data) ?: throw damagedPicture()

    /** Refuses colors that nobody uses for pictures, and sizes that cannot be in such a small file. */
    private fun checkColors(header: JpegXrHeader, length: Int) {
        if (header.colors in videoColors) throw FormatException(t("PS Multi Tools cannot read the JPEG XR format {0}.", header.colors.name))
        // Every macroblock has at least one bit.
        if (header.columns.toLong() * header.rows > length * 8L) throw incompletePicture()
    }
}
