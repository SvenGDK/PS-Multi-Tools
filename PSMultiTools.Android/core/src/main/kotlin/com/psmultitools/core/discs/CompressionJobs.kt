package com.psmultitools.core.discs

import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t

/** Compresses disc images to CSO or ZSO and back, with the choices of the page, suggested names and the result in words. */
object CompressionJobs {
    val levels: IntRange = 1..9

    const val DEFAULT_LEVEL = 7

    /** Block sizes in bytes. Larger blocks make the file smaller, but need a reader that supports them. */
    val blockSizes: List<Int> = listOf(2048, 16384, 32768, 65536)

    /** The formats that can be written, with their names for the page. */
    private val formats = mapOf(CompressedIsoFormat.Cso to mark("CSO (works everywhere)"), CompressedIsoFormat.Zso to mark("ZSO (unpacks faster)"))

    val writableFormats: List<CompressedIsoFormat> = formats.keys.toList()

    fun formatLabel(format: CompressedIsoFormat): String = formats[format]?.let { t(it) } ?: format.label

    fun levelLabel(level: Int): String = when (level) {
        1 -> t("1 (fast)")
        9 -> t("9 (small)")
        else -> level.toString()
    }

    fun blockSizeLabel(blockSize: Int): String = when (blockSize) {
        2048 -> t("2 KB (standard)")
        16384 -> t("16 KB")
        32768 -> t("32 KB")
        65536 -> t("64 KB")
        else -> ByteSize.format(blockSize.toLong())
    }

    /** True for an image that can only be decompressed. */
    fun isCompressed(name: String): Boolean = FileNames.extension(name) in setOf(".cso", ".zso", ".dax", ".ciso", ".ziso")

    /** Suggested name of the new file. [format] is null for an ISO file. */
    fun outputName(source: String, format: CompressedIsoFormat?): String = FileNames.stem(source) + (format?.extension ?: ".iso")

    fun compress(source: StorageFile, folder: StorageFolder, name: String, format: CompressedIsoFormat, level: Int, blockSize: Int, operation: Operation): JobOutcome {
        val original = source.size
        val image = CompressedIso.compress(source, folder, name, operation, format, level, blockSize)
        val text = if (original > 0) {
            t("{0} was saved ({1}, {2}% of the original).", image.name, ByteSize.format(image.size), Math.round(100.0 * image.size / original))
        } else {
            t("{0} was saved ({1}).", image.name, ByteSize.format(image.size))
        }
        return JobOutcome(text, listOf(image))
    }

    fun decompress(source: StorageFile, folder: StorageFolder, name: String, operation: Operation): JobOutcome {
        val image = CompressedIso.decompress(source, folder, name, operation)
        return JobOutcome(t("{0} was saved ({1}).", image.name, ByteSize.format(image.size)), listOf(image))
    }
}
