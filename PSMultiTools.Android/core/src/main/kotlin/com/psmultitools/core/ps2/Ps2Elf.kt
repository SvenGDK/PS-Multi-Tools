package com.psmultitools.core.ps2

import com.psmultitools.core.discs.DiscIds
import com.psmultitools.core.discs.DiscImage
import com.psmultitools.core.discs.Neighbours
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.i32le
import com.psmultitools.core.io.readFully
import com.psmultitools.core.text.t

/** Title ID of a PS2 game, "" when it is not known, and the CRC that emulators calculate from its program. */
class Ps2Program(val id: String, val crc: Long)

/** Values that emulators and cheat devices calculate from the program of a PS2 game. */
object Ps2Elf {
    private const val MAX_SIZE = 256L shl 20
    private const val BUFFER_SIZE = 1 shl 20

    /** The CRC that PCSX2 shows: all complete 32-bit words of the program combined with XOR. */
    fun crc(elf: RandomSource, operation: Operation? = null): Long {
        val end = minOf(elf.size, MAX_SIZE) / 4 * 4
        val buffer = ByteArray(minOf(BUFFER_SIZE.toLong(), end).toInt())
        var crc = 0
        var done = 0L
        while (done < end) {
            val count = minOf(buffer.size.toLong(), end - done).toInt()
            elf.readFully(done, buffer, 0, count)
            for (i in 0 until count step 4) crc = crc xor buffer.i32le(i)
            done += count
            operation?.report(done, end)
        }
        return crc.toLong() and 0xFFFFFFFFL
    }

    /**
     * Title ID and CRC of a PS2 disc image.
     * @param near The files next to the image. Only a CUE sheet needs them.
     */
    fun ofDisc(file: StorageFile, near: Neighbours = Neighbours.None, operation: Operation? = null): Ps2Program = DiscImage.open(file, near).use { disc ->
        val boot = (if (DiscIds.isPs2(disc)) DiscIds.bootFile(disc) else null) ?: throw UserException(t("{0} is not a PS2 disc image.", file.name))
        val program = disc.openFile(boot) ?: throw UserException(t("The program {0} is missing from {1}.", boot, file.name))
        Ps2Program(DiscIds.read(disc).orEmpty(), crc(program, operation))
    }
}
