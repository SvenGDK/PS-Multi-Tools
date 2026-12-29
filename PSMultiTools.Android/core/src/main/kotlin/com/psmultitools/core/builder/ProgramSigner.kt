// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.builder

import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.u8
import com.psmultitools.core.packages.Ps5ProgramKind
import com.psmultitools.core.packages.Ps5Programs
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t

/** Fake-signs the programs of an application, and brings programs of other tools into the form that a package needs, see [SignedProgram]. */
internal object ProgramSigner {
    const val MAIN_PROGRAM = "eboot.bin"

    /**
     * Libraries of a console in this folder are loaded in the place of its own ones. Tools for older systems make them, and they are not changed when they are
     * signed.
     */
    private const val REPLACED_LIBRARIES = "fakelib"

    /** Every package has the encrypted right.sprx here. The console loads it with its own keys. */
    private const val SYSTEM_MODULES = "sce_sys/about/"

    private val endings = listOf(".elf", ".prx", ".sprx")

    /** Large files need time to open, and more threads do not read files faster. */
    private const val THREADS = 8

    /** True for the names that programs have: eboot.bin and files that end with .elf, .prx or .sprx. */
    fun hasProgramName(path: String): Boolean {
        val name = path.substringAfterLast('/')
        return name.equals(MAIN_PROGRAM, ignoreCase = true) || endings.any { name.endsWith(it, ignoreCase = true) }
    }

    /**
     * True for an ELF file with the name of a program, or with any name when its type is one of the console. Other ELF files are data of the application.
     * @param start Its first bytes, at least the header.
     */
    private fun needsSignature(path: String, start: ByteArray) = SignedProgram.isElf(start) && !SignedProgram.isGraphicsProgram(start) &&
        (hasProgramName(path) || (start.u8(4) == 2 && start.u8(0x11) == 0xFE))

    /**
     * Signs all programs and finds out which files are modules. The files on the drive stay as they are.
     * @param sdkVersion The version of the SDK for programs that do not have it, or 0. The one of the main program counts more.
     * @param warnings Gets the programs that could not be signed.
     */
    fun sign(files: SourceTree, sdkVersion: Long, warnings: MutableList<String>, operation: Operation): SourceTree {
        val version = files.find(MAIN_PROGRAM)?.let { main -> main.open().use(SignedProgram::findSdkVersion) } ?: sdkVersion

        // The first bytes tell what a file is. Every file is opened only once for it, because that is slow in folders of other apps.
        val starts = arrayOfNulls<ByteArray>(files.files.size)
        Workers(THREADS).use { workers ->
            files.files.indices.chunked(FILES_AT_ONCE).map { part ->
                workers.start {
                    for (i in part) {
                        operation.throwIfCancelled()
                        starts[i] = files.files[i].readStart(SignedProgram.ELF_HEADER_SIZE)
                    }
                }
            }.forEach { it.await() }
        }

        var number = 0
        return files.change { file ->
            operation.throwIfCancelled()
            val start = starts[number++]!!
            val signed = try {
                signFile(file, start, version, operation)
            } catch (error: FormatException) {
                warnings += t(mark("LibProsperoPkg", "{0} could not be fake-signed. {1}"), file.path, error.message)
                null
            }
            if (signed != null) operation.log(t(mark("LibProsperoPkg", "Fake-signed {0} ({1} -> {2} bytes)."), file.path, Texts.number(file.size), Texts.number(signed.size)))
            signed ?: file.asModule(SignedProgram.isModule(start))
        }
    }

    /** Signs one file. Returns null when the file stays as it is. */
    private fun signFile(file: SourceFile, start: ByteArray, sdkVersion: Long, operation: Operation): SourceFile? {
        val isElf = needsSignature(file.path, start)
        if (!isElf) {
            if (!SignedProgram.isSigned(start) || SourceTree.isIn(file.path, REPLACED_LIBRARIES)) return null
            if (SignedProgram.hasPackageForm(file.readStart(SignedProgram.HEADER_WINDOW))) return null
        }
        val version = if (sdkVersion == 0L) null else SignedProgram.createVersion(file.path.substringAfterLast('/').substringBeforeLast('.'), sdkVersion)
        val program = file.open().use { if (isElf) SignedProgram.sign(it, version, operation) else SignedProgram.renew(it, version, operation) } ?: return null
        return SourceFile(file.path, program.size, isModule = true) { program.open(file.open()) }
    }

    /** The programs that are still encrypted, for the notes about a package. */
    fun findEncrypted(files: SourceTree): List<String> = files.files.filter { file ->
        hasProgramName(file.path) && !file.path.startsWith(SYSTEM_MODULES, ignoreCase = true) &&
            Ps5Programs.inspect(file.path, file.readStart(Ps5Programs.HEADER_WINDOW)).kind == Ps5ProgramKind.Encrypted
    }.map { it.path }

    /** So many files are looked at in one go of a thread. */
    private const val FILES_AT_ONCE = 32
}
