package com.psmultitools.core.ps5

import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.i64le
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.u16le
import com.psmultitools.core.io.u32le
import com.psmultitools.core.text.t

/**
 * Versions a program is made for.
 * @property firmware Main version, for example 7 for 7.xx.
 * @property ps5 SDK of the PS5 as it is stored in programs.
 * @property ps4 The matching SDK of the PS4, which is stored next to it.
 */
data class Ps5Sdk(val firmware: Int, val ps5: Long, val ps4: Long) {
    /** "7.xx" */
    val label: String get() = "$firmware.xx"

    /** "PS5 SDK 07000038, PS4 SDK 10590001" */
    val detail: String get() = "PS5 SDK ${hex(ps5)}, PS4 SDK ${hex(ps4)}"

    companion object {
        /** The first SDK of each main version. */
        val all = listOf(
            Ps5Sdk(1, 0x01000050, 0x07590001), Ps5Sdk(2, 0x02000009, 0x08050001), Ps5Sdk(3, 0x03000027, 0x08540001), Ps5Sdk(4, 0x04000031, 0x09040001),
            Ps5Sdk(5, 0x05000033, 0x09590001), Ps5Sdk(6, 0x06000038, 0x10090001), Ps5Sdk(7, 0x07000038, 0x10590001), Ps5Sdk(8, 0x08000041, 0x11090001),
            Ps5Sdk(9, 0x09000040, 0x11590001), Ps5Sdk(10, 0x10000040, 0x12090001),
        )

        /** The version most games are changed for. */
        val default: Ps5Sdk = all.first { it.firmware == 7 }

        internal fun hex(value: Long): String = value.toString(16).uppercase().padStart(8, '0')
    }
}

/** Result for one program. */
enum class Ps5SdkChange {
    /** The versions were changed. */
    Changed,

    /** The program has the wanted versions already. */
    Same,

    /** The program does not store a version. */
    NoVersion,
}

/** What was done with a program, and the versions that it had before. */
class Ps5SdkResult(val change: Ps5SdkChange, val oldPs5: Long = 0, val oldPs4: Long = 0)

/** Changes the SDK versions in decrypted programs and libraries, so an older firmware accepts them. */
object Ps5SdkPatch {
    private const val PROGRAM_SEGMENT = 0x61000001L
    private const val LIBRARY_SEGMENT = 0x61000002L
    private const val PROGRAM_MARK = 0x4942524FL
    private const val LIBRARY_MARK = 0x3C13F4BFL
    private const val HEADER_SIZE = 0x40
    private const val SEGMENT_SIZE = 0x38

    /** Changes a program in place. Only the two numbers are written. */
    fun apply(program: StorageFile, target: Ps5Sdk): Ps5SdkResult {
        // Programs that stay as they are are only read, so their time does not change.
        val (place, values) = program.open().use { source ->
            val place = findVersions(source, program.name)
            if (place < 0) return Ps5SdkResult(Ps5SdkChange.NoVersion)
            place to source.readAt(place, 8)
        }
        val ps4 = values.u32le(0)
        val ps5 = values.u32le(4)
        if (ps5 == target.ps5 && ps4 == target.ps4) return Ps5SdkResult(Ps5SdkChange.Same, ps5, ps4)
        values.putI32le(0, target.ps4.toInt())
        values.putI32le(4, target.ps5.toInt())
        program.edit().use { it.write(place, values) }
        return Ps5SdkResult(Ps5SdkChange.Changed, ps5, ps4)
    }

    /** Position of the PS4 version, the PS5 version follows. -1 when the program has none. */
    private fun findVersions(file: RandomSource, name: String): Long {
        val header = file.readUpTo(0, HEADER_SIZE)
        if (header.size < HEADER_SIZE) return -1
        val table = header.i64le(0x20)
        val count = header.u16le(0x38)
        if (table <= 0 || table > file.size - count * SEGMENT_SIZE) throw FormatException(t("{0} is damaged. Its list of segments is outside of the file.", name))
        val segments = file.readAt(table, count * SEGMENT_SIZE)
        for (i in 0 until count) {
            val type = segments.u32le(i * SEGMENT_SIZE)
            if (type != PROGRAM_SEGMENT && type != LIBRARY_SEGMENT) continue
            val offset = segments.i64le(i * SEGMENT_SIZE + 8)
            if (offset < 0 || offset > file.size - 4) throw FormatException(t("{0} is damaged. Its parameters are outside of the file.", name))
            val values = file.readUpTo(offset, 0x18)
            val size = values.u32le(0)
            // Some libraries have an empty structure.
            if (size == 0L && type == LIBRARY_SEGMENT) return -1
            if (size < 0x18 || values.size < 0x18) throw FormatException(t("{0} has parameters of an unknown size (0x{1}).", name, size.toString(16).uppercase()))
            val mark = values.u32le(8)
            if (mark != (if (type == PROGRAM_SEGMENT) PROGRAM_MARK else LIBRARY_MARK)) throw FormatException(t("{0} has unknown parameters (0x{1}).", name, Ps5Sdk.hex(mark)))
            return offset + 0x10
        }
        return -1
    }
}
