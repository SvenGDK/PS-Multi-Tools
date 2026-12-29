package com.psmultitools.core.builder

import com.psmultitools.core.imaging.Picture
import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import java.util.concurrent.CancellationException

/**
 * The DDS versions of pictures. A picture only needs its memory while it is written into the package, because an application can have large ones for every
 * language.
 */
internal class DdsPictures(private val operation: Operation) {
    /** Number of pixels of all pictures. */
    var pixels = 0L
        private set

    /** The pictures that are written move this part of the progress bar. */
    var progress = operation

    private var finished = 0L

    /** Returns the DDS version of a PNG file, or null when the file is not a picture that can be read. */
    fun create(file: SourceFile, path: String): SourceFile? {
        val data = file.read()
        operation.throwIfCancelled()
        // Projects can have files that only take the place of a picture.
        val picture = try {
            PngDecoder.decode(data)
        } catch (error: CancellationException) {
            throw error
        } catch (_: Exception) {
            return null
        }
        pixels += picture.argb.size
        return SourceFile(path, DdsEncoder.sizeOf(picture.width, picture.height)) { encode(PngDecoder.decode(file.read())) }
    }

    private fun encode(picture: Picture): RandomSource = Workers(Workers.countFor(MEMORY)).use { workers ->
        val size = picture.argb.size
        val data = DdsEncoder.encode(picture, workers, operation) { part -> progress.report(finished + (part * size).toLong(), pixels) }
        finished += size
        MemorySource(data)
    }

    private companion object {
        /** Memory of a thread. */
        const val MEMORY = 1L shl 20
    }
}
