// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.packages

import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.hasAt
import com.psmultitools.core.io.i64le
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.u16le
import com.psmultitools.core.io.u32le
import com.psmultitools.core.io.u8
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t

/** What a program or library is. */
enum class Ps5ProgramKind {
    /** The file is no program. */
    NotExecutable,

    /** A plain ELF file. It starts after the package builder has signed it. */
    PlainElf,

    /** A fake-signed program. It can start. */
    FakeSigned,

    /** A readable program with another signature. It cannot start. */
    OtherSignature,

    /** A program whose header is damaged or not complete. */
    Damaged,

    /** An encrypted program. Only the console that it was made for can start it. */
    Encrypted,
}

/**
 * A program or library of an app.
 * @property path Its path in the folder of the app.
 * @property authorityId The authority ID in its signature, or 0 when it has none.
 * @property canStart True when it can start: in a folder after the package builder has packed it, in a package as it is.
 * @property note The same in one sentence for the user.
 */
class Ps5Program internal constructor(val path: String, val kind: Ps5ProgramKind, val authorityId: Long, val canStart: Boolean, val note: String) {
    override fun toString(): String = path
}

/**
 * Tells whether a console with kstuff can start a program. It starts when it is readable and fake-signed. The package builder signs plain ELF files and
 * renews older signatures, so both are only a problem in a finished package.
 *
 * A signed program starts with a header of 32 bytes and 32 bytes for each part. The header of the ELF file and its program headers follow, filled up to
 * 16 bytes, then the authority ID and the type of the program (1 = fake-signed). All values are little-endian.
 */
internal object Ps5Programs {
    /** The header has its size in 16 bits, so this is always enough. */
    const val HEADER_WINDOW = 0x10000

    const val MAIN_PROGRAM = "eboot.bin"

    private const val MAGIC = 0xEEF51454L

    /** The magic of the older form. Everything behind it is the same. */
    private const val OLDER_MAGIC = 0x1D3D154FL
    private const val HEADER_SIZE = 0x20
    private const val PART_SIZE = 0x20
    private const val ELF_HEADER_SIZE = 0x40
    private const val PROGRAM_HEADER_SIZE = 0x38
    private const val SIGNATURE_SIZE = 0x40
    private const val PUBLISHING_TYPE = 0x10000101L
    private const val FAKE_PROGRAM = 1L

    private const val ENCRYPTED = 0x2L
    private const val PACKED = 0x8L

    /** Every package has the encrypted right.sprx here. The console loads it with its own keys. */
    private const val SYSTEM_MODULES = "sce_sys/about/"

    /** Libraries in this folder take the place of the ones of the console. */
    private const val REPLACED_LIBRARIES = "fakelib/"

    /** What the header of a signed program tells. [flags] are the ones of all parts together. */
    private class SignedProgram(val flags: Long, val hasElf: Boolean, val isForPs4: Boolean, val authorityId: Long, val programType: Long?)

    /** True for the files that the console loads: eboot.bin is found by its name, libraries by their ending. */
    fun hasModuleName(path: String): Boolean = path.equals(MAIN_PROGRAM, ignoreCase = true) ||
        ((path.endsWith(".prx", ignoreCase = true) || path.endsWith(".sprx", ignoreCase = true)) && !path.startsWith(SYSTEM_MODULES, ignoreCase = true))

    /** eboot.bin first, then the libraries by name. */
    val order: Comparator<Ps5Program> = compareBy({ !it.path.equals(MAIN_PROGRAM, ignoreCase = true) }, { it.path.lowercase() })

    fun inspect(path: String, source: RandomSource): Ps5Program = inspect(path, source.readUpTo(0, HEADER_WINDOW))

    /** @param start The first bytes of the file, [HEADER_WINDOW] are enough. */
    fun inspect(path: String, start: ByteArray): Ps5Program {
        if (isElf(start, 0)) {
            return Ps5Program(path, Ps5ProgramKind.PlainElf, 0, true, t(mark("LibProsperoPkg", "This is a plain ELF file. It starts after the package builder has signed it.")))
        }
        if (!isSigned(start)) return Ps5Program(path, Ps5ProgramKind.NotExecutable, 0, false, t(mark("LibProsperoPkg", "This is not a program.")))
        problemOf(start)?.let {
            return Ps5Program(path, Ps5ProgramKind.Damaged, 0, false, t(mark("LibProsperoPkg", "The header of the program cannot be read. {0}"), it))
        }

        val program = parse(start)
        val authority = program.authorityId
        return when {
            !program.hasElf || program.flags and ENCRYPTED != 0L ->
                Ps5Program(path, Ps5ProgramKind.Encrypted, authority, false, t(mark("LibProsperoPkg", "The program is encrypted and cannot start.")))
            program.programType == null -> Ps5Program(path, Ps5ProgramKind.Damaged, 0, false, t(mark("LibProsperoPkg", "The signature of the program is not complete.")))
            program.programType != FAKE_PROGRAM ->
                Ps5Program(path, Ps5ProgramKind.OtherSignature, authority, false, t(mark("LibProsperoPkg", "The program has another signature and cannot start.")))
            program.flags and PACKED != 0L ->
                Ps5Program(path, Ps5ProgramKind.FakeSigned, authority, false, t(mark("LibProsperoPkg", "The program is fake-signed, but its data is packed. kstuff cannot read it.")))
            else -> Ps5Program(path, Ps5ProgramKind.FakeSigned, authority, true, t(mark("LibProsperoPkg", "The program is fake-signed and can start.")))
        }
    }

    /** In a finished package nothing signs the programs any more. */
    fun inspectPacked(path: String, start: ByteArray): Ps5Program {
        val program = inspect(path, start)
        if (!program.canStart || (program.kind == Ps5ProgramKind.FakeSigned && (hasPackageForm(start) || path.startsWith(REPLACED_LIBRARIES, ignoreCase = true)))) return program
        val note = when {
            program.kind == Ps5ProgramKind.PlainElf -> t(mark("LibProsperoPkg", "The program has no signature and cannot start."))
            parse(start).isForPs4 -> t(mark("LibProsperoPkg", "The program is marked for the PS4, so kstuff gives it the rights of a PS4 program."))
            else -> t(mark("LibProsperoPkg", "The program has an older signature. It starts from a folder, but not from a package."))
        }
        return Ps5Program(path, program.kind, program.authorityId, false, note)
    }

    private fun isElf(data: ByteArray, offset: Int): Boolean = data.size - offset >= ELF_HEADER_SIZE && data.hasAt(offset, "\u007FELF")

    private fun isSigned(data: ByteArray): Boolean = data.size >= HEADER_SIZE && data.u32le(0).let { it == MAGIC || it == OLDER_MAGIC }

    /** True for a fake-signed program for the PS5 with the form of the publishing tools. */
    private fun hasPackageForm(start: ByteArray): Boolean {
        if (start.size < HEADER_SIZE || start.u32le(0) != MAGIC || start.u8(4) != 0x10 || start.u32le(8) != PUBLISHING_TYPE) return false
        val parts = start.u16le(0x18)
        val elf = HEADER_SIZE + parts * PART_SIZE
        return start.u16le(0x0E) == parts * 0x60 + 0x1B0 && elf + ELF_HEADER_SIZE <= start.size && !isForPs4(start, elf)
    }

    /** kstuff gives a program the rights of a PS4 program when the ABI version in its ELF header is below 2. */
    private fun isForPs4(data: ByteArray, elf: Int): Boolean = data.u8(elf + 8) < 2

    private fun problemOf(data: ByteArray): String? = when {
        HEADER_SIZE + data.u16le(0x18) * PART_SIZE > data.size -> t(mark("LibProsperoPkg", "The table of the segments is damaged."))
        data.u16le(0x0C) > data.size -> t(mark("LibProsperoPkg", "The program is not complete."))
        else -> null
    }

    private fun parse(data: ByteArray): SignedProgram {
        val parts = data.u16le(0x18)
        val elf = HEADER_SIZE + parts * PART_SIZE
        val flags = (0 until parts).fold(0L) { all, i -> all or data.i64le(HEADER_SIZE + i * PART_SIZE) }
        if (!isElf(data, elf)) return SignedProgram(flags, hasElf = false, isForPs4 = false, 0, null)
        val end = elf + ELF_HEADER_SIZE + data.u16le(elf + 0x38) * PROGRAM_HEADER_SIZE
        if (end > data.size) return SignedProgram(flags, hasElf = false, isForPs4 = false, 0, null)
        val signature = (end + 15) and 15.inv()
        if (signature + SIGNATURE_SIZE > minOf(data.u16le(0x0C), data.size)) return SignedProgram(flags, true, isForPs4(data, elf), 0, null)
        return SignedProgram(flags, true, isForPs4(data, elf), data.i64le(signature), data.i64le(signature + 8))
    }
}
