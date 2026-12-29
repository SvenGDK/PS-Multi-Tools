package com.psmultitools.core.packages

import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.hasAt
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.u16le
import com.psmultitools.core.io.u32be
import com.psmultitools.core.io.u8
import com.psmultitools.core.io.walk

/** What a file with the extension of a program is. */
enum class Ps5ExecutableKind {
    /** Data with an extension such as .bin. */
    Other,

    /** Decrypted program or library of a PS4 or PS5. It can be changed and signed. */
    Decrypted,

    /** ELF file made for something else, for example a payload. */
    OtherElf,

    /** Signed by Sony or with a fake signature. */
    Signed,
}

/** Programs and libraries in the folder of a PS5 app. */
object Ps5Executables {
    private val extensions = setOf(".prx", ".sprx", ".elf", ".self", ".bin")

    fun identify(file: StorageFile): Ps5ExecutableKind = file.open().use { identify(it) }

    fun identify(source: RandomSource): Ps5ExecutableKind {
        val head = source.readUpTo(0, 0x40)
        if (head.size < 4) return Ps5ExecutableKind.Other
        val magic = head.u32be(0)
        if (magic == 0x4F153D1DL || magic == 0x5414F5EEL) return Ps5ExecutableKind.Signed
        if (head.size < 0x40 || !head.hasAt(0, "\u007FELF")) return Ps5ExecutableKind.Other
        // 64-bit file whose type is one of Sony's: program (FE00, FE10) or library (FE0C, FE18).
        return if (head.u8(4) == 2 && head.u16le(0x10) >= 0xFE00) Ps5ExecutableKind.Decrypted else Ps5ExecutableKind.OtherElf
    }

    /**
     * True for a program that starts from a package: a decrypted one, which gets its signature there, or one with a fake signature. The programs of the
     * store are encrypted.
     */
    fun canStart(file: StorageFile): Boolean = file.open().use { Ps5Programs.inspect(file.name, it).canStart }

    /** All files with the extension of a program and their paths, sorted by path. Folders with the given names are left out. */
    fun find(folder: StorageFolder, withoutFolders: Set<String> = emptySet(), operation: Operation? = null): List<Pair<String, StorageFile>> {
        val left = withoutFolders.mapTo(HashSet()) { it.lowercase() }
        val files = mutableListOf<Pair<String, StorageFile>>()
        for ((path, entry) in folder.walk(operation)) {
            if (entry !is StorageFile || FileNames.extension(entry.name) !in extensions) continue
            if (path.split('/').dropLast(1).none { it.lowercase() in left }) files += path to entry
        }
        return files.sortedBy { it.first.lowercase() }
    }
}
