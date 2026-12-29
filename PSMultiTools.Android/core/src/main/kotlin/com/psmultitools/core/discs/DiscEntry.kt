package com.psmultitools.core.discs

import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.readFully
import java.io.EOFException

/**
 * A file or folder on a disc.
 * @property path Path with "/", for example "PSP_GAME/PARAM.SFO".
 * @property size Size in bytes, 0 for folders.
 * @property firstSector First 2048-byte sector. -1 when the file system does not tell it (UDF).
 */
class DiscEntry internal constructor(
    val path: String,
    val isFolder: Boolean,
    val size: Long,
    val firstSector: Long,
    /** All parts of the file. Files over 4 GB have more than one. */
    internal val parts: List<DiscPart>,
) {
    val name: String get() = path.substringAfterLast('/')

    /** The content as source. Closing it does not close the image. */
    internal fun openIn(data: RandomSource): RandomSource = PartsSource(data, parts)

    /** The first bytes of the file. Fails when they are not in the image, because the sizes in a damaged image can be wrong. */
    internal fun readFrom(data: RandomSource, count: Int): ByteArray {
        var left = count.toLong()
        for (part in parts) {
            val wanted = minOf(left, part.length)
            if (part.offset + wanted > data.size) throw EOFException()
            left -= wanted
        }
        if (left > 0) throw EOFException()
        return ByteArray(count).also { openIn(data).readFully(0, it) }
    }

    override fun toString(): String = path
}

/** A file system on a disc. */
internal interface DiscFiles {
    val volumeLabel: String

    /** Content of one folder, "" for the root. Null when the folder does not exist. */
    fun list(folder: String): List<DiscEntry>?
}

/** Longest path of a folder that is opened. A damaged image may contain folders that lead deeper and deeper. */
internal const val MAX_DISC_PATH = 4096
