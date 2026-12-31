package com.psmultitools.core.ps5

import com.psmultitools.core.Outcome
import com.psmultitools.core.formats.BpsPatch
import com.psmultitools.core.formats.LibcPatch
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.PendingFile
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.copyTo
import com.psmultitools.core.io.write
import com.psmultitools.core.packages.Ps5ExecutableKind
import com.psmultitools.core.packages.Ps5Executables
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t

/**
 * Patches decrypted libraries with BPS files, creates such files and has the libc patch for firmware 6.xx. The result has the name of the library, so
 * the library itself is replaced when the output folder is its own.
 */
object LibraryPatcher {
    /** The original keeps this at the end of its name. */
    const val BACKUP = "_unpatched.bak"

    /** What a patch is made for, for example "a file with 1,000 bytes and CRC-32 12345678". */
    fun describe(patch: StorageFile): String = BpsPatch.open(patch).let { t("a file with {0} bytes and CRC-32 {1}", Texts.number(it.sourceSize), BpsPatch.crcText(it.sourceCrc)) }

    /** Fails when the library is signed. */
    fun check(library: StorageFile) {
        if (Ps5Executables.identify(library) == Ps5ExecutableKind.Signed) throw UserException(t("{0} is signed. Only decrypted libraries can be patched.", library.name))
        if (library.size > BpsPatch.MAX_SIZE) throw UserException(t("{0} is larger than 1 GB.", library.name))
    }

    /** @param keepOriginal Copies the library to the output folder, too. */
    fun applyPatch(library: StorageFile, patch: StorageFile, folder: StorageFolder, keepOriginal: Boolean, operation: Operation): Outcome {
        check(library)
        val file = BpsPatch.open(patch)
        operation.log(t("Patch for CRC-32 {0}, result {1}", BpsPatch.crcText(file.sourceCrc), BpsPatch.crcText(file.targetCrc)))
        val saved = save(library, folder, keepOriginal, operation) { source, output -> file.apply(source, output.target, operation) }
        return Outcome(t("{0} was patched.", library.name), files = listOf(saved))
    }

    /** Changes libc.prx of a game for firmware 6.xx. */
    fun applyLibcPatch(library: StorageFile, folder: StorageFolder, keepOriginal: Boolean, operation: Operation): Outcome {
        check(library)
        val saved = save(library, folder, keepOriginal, operation) { source, output ->
            val count = LibcPatch.apply(source, output.target, operation)
            if (count == 0) {
                throw UserException(
                    if (LibcPatch.isApplied(source, operation)) t("This library is already patched.")
                    else t("This library does not contain the function that the patch changes. Choose the libc.prx of the game."),
                )
            }
            operation.log(t(count, "{0} place changed.", "{0} places changed.", count))
        }
        return Outcome(t("libc was patched."), files = listOf(saved))
    }

    /** The file name for a new patch. Without a [name] from the user it gets the one of the library. */
    fun patchName(name: String, library: String): String = FileNames.clean(name.trim(), "").removeSuffix(".bps").ifEmpty { FileNames.stem(library) } + ".bps"

    /** Creates a patch that turns the original library into the changed one. */
    fun createPatch(original: StorageFile, changed: StorageFile, folder: StorageFolder, name: String, operation: Operation): Outcome {
        check(original)
        if (changed.size > BpsPatch.MAX_SIZE) throw UserException(t("{0} is larger than 1 GB.", changed.name))
        val saved = original.open().use { source -> changed.open().use { target -> folder.write(name) { BpsPatch.create(source, target, it, operation) } } }
        return Outcome(t("The patch was saved ({0}).", ByteSize.format(saved.size)), files = listOf(saved))
    }

    private fun save(library: StorageFile, folder: StorageFolder, keepOriginal: Boolean, operation: Operation, patch: (RandomSource, PendingFile) -> Unit): StorageFile =
        folder.create(library.name).use { output ->
            library.open().use { source ->
                patch(source, output)
                if (keepOriginal) {
                    val name = library.name + BACKUP
                    if (folder.find(name) != null) operation.log(t("{0} already exists and is kept.", name))
                    else folder.write(name) { source.copyTo(it, operation) }
                }
            }
            output.commit()
        }
}
