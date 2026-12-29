package com.psmultitools.core.ps5

import com.psmultitools.core.Outcome
import com.psmultitools.core.OutcomeState
import com.psmultitools.core.formats.BpsPatch
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.at
import com.psmultitools.core.io.copyTo
import com.psmultitools.core.io.describe
import com.psmultitools.core.io.readAll
import com.psmultitools.core.io.write
import com.psmultitools.core.packages.Ps5ExecutableKind
import com.psmultitools.core.packages.Ps5Executables
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import java.io.IOException

/** Sets a lower SDK version in decrypted programs. For 6.xx and 7.xx it also patches system libraries into "fakelib". */
object Backport {
    /** The console loads the libraries in this folder of a game instead of its own. */
    const val FAKE_LIBRARIES = "fakelib"

    private const val BACKUP = ".bak"
    private const val MAX_LIBRARY = 128 shl 20

    /** Names of the libraries with a patch. */
    private val patched = mapOf(
        6 to listOf("libSceAgc", "libSceAgcDriver", "libSceFiber", "libSceNpAuth", "libSceNpAuthAuthorizedAppDialog", "libScePsml", "libSceSaveData.native"),
        7 to listOf("libSceAgc", "libSceAgcDriver", "libSceNpAuth", "libSceNpAuthAuthorizedAppDialog", "libSceSaveData.native"),
    )

    /** True when there are patches for system libraries. */
    fun hasPatches(sdk: Ps5Sdk): Boolean = sdk.firmware in patched

    /** The patches for a firmware by the name of the library. */
    fun patches(sdk: Ps5Sdk): Map<String, BpsPatch> = patched[sdk.firmware].orEmpty().associateWith { name ->
        val path = "patches/${sdk.firmware}xx/$name.bps"
        BpsPatch.parse((Backport::class.java.getResourceAsStream(path) ?: throw IOException(path)).use { it.readBytes() })
    }

    /** A program or library with its folder. */
    private class Program(val path: String, val file: StorageFile, val folder: StorageFolder) {
        val name: String = path.substringAfterLast('/')
        val stem: String = FileNames.stem(name)

        fun backup(): StorageFile? = folder.find(name + BACKUP) as? StorageFile
    }

    /**
     * Changes all decrypted programs in a folder and its subfolders.
     * @param keepOriginals Copies each program to a file with .bak at the end of its name first.
     * @param patches Patches for system libraries, normally those of [patches]. The patched libraries are saved fake-signed in "fakelib".
     */
    fun run(folder: StorageFolder, sdk: Ps5Sdk, keepOriginals: Boolean, patches: Map<String, BpsPatch>, operation: Operation): Outcome {
        val folders = HashMap<String, StorageFolder>()
        val programs = Ps5Executables.find(folder, setOf(FAKE_LIBRARIES), operation).map { (path, file) ->
            Program(path, file, folders.getOrPut(path.substringBeforeLast('/', "")) { folder.at(path.substringBeforeLast('/', "")) as StorageFolder })
        }
        if (programs.isEmpty()) throw UserException(t("There are no programs or libraries in this folder."))

        // The patches are made for unchanged libraries, so they come first.
        val libraries = if (patches.isEmpty()) 0 else patchLibraries(programs, folder, patches, operation.part(0.0, 0.5))
        val step = if (patches.isEmpty()) operation else operation.part(0.5, 1.0)
        var changed = 0
        var same = 0
        var signed = 0
        var failed = 0
        programs.forEachIndexed { index, program ->
            val path = program.path
            step.report(index.toLong(), programs.size.toLong(), t("Checking {0}", path))
            attempt(path, operation) {
                when (Ps5Executables.identify(program.file)) {
                    Ps5ExecutableKind.Signed -> {
                        operation.log(t("{0} is signed and was left out.", path))
                        signed++
                    }
                    Ps5ExecutableKind.Decrypted -> {
                        if (keepOriginals && program.backup() == null) program.file.open().use { source -> program.folder.write(program.name + BACKUP) { source.copyTo(it, Operation()) } }
                        val result = Ps5SdkPatch.apply(program.file, sdk)
                        operation.log(
                            when (result.change) {
                                Ps5SdkChange.Changed -> "$path: PS5 SDK 0x${Ps5Sdk.hex(result.oldPs5)} to 0x${Ps5Sdk.hex(sdk.ps5)}, PS4 SDK 0x${Ps5Sdk.hex(result.oldPs4)} to 0x${Ps5Sdk.hex(sdk.ps4)}"
                                Ps5SdkChange.Same -> t("{0} already has this SDK version.", path)
                                Ps5SdkChange.NoVersion -> t("{0} does not store an SDK version.", path)
                            },
                        )
                        if (result.change == Ps5SdkChange.Changed) changed++ else same++
                    }
                    else -> {}
                }
            } ?: failed++
        }
        operation.report(1, 1)

        val state = if (failed > 0 || changed + same == 0) OutcomeState.Warning else OutcomeState.Good
        if (failed == 0 && changed + same == 0 && signed > 0) return Outcome(t("All programs are signed. Decrypt them on the console first."), state, listOf(folder))
        val text = Texts.sentences(
            t(changed, "{0} program was changed for {1}.", "{0} programs were changed for {1}.", changed, sdk.label),
            if (libraries > 0) t(libraries, "{0} library was saved in {1}.", "{0} libraries were saved in {1}.", libraries, FAKE_LIBRARIES) else null,
            if (failed > 0) t(failed, "{0} program could not be changed. See the log.", "{0} programs could not be changed. See the log.", failed) else null,
        )
        return Outcome(text, state, listOf(folder))
    }

    /** Patches every library that has a patch, signs it and saves it in the folder "fakelib". */
    private fun patchLibraries(programs: List<Program>, folder: StorageFolder, patches: Map<String, BpsPatch>, operation: Operation): Int {
        val byName = patches.mapKeys { it.key.lowercase() }
        val libraries = programs.filter { it.stem.lowercase() in byName }
        if (libraries.isEmpty()) operation.log(t("The folder has none of the libraries that need a patch: {0}", Texts.listOf(patches.keys.sorted())))
        var count = 0
        libraries.forEachIndexed { index, library ->
            val name = library.name
            operation.report(index.toLong(), libraries.size.toLong(), t("Patching {0}", name))
            attempt(name, operation) {
                val patch = byName.getValue(library.stem.lowercase())
                // After an earlier run the unchanged library is in the backup.
                val original = sequenceOf(library.file, library.backup()).filterNotNull().firstOrNull { file -> file.size <= MAX_LIBRARY && file.open().use { patch.fits(it, operation) } }
                if (original == null) {
                    operation.log(t("{0} is not the version the patch is made for (CRC-32 {1}). It was left out.", name, BpsPatch.crcText(patch.sourceCrc)))
                    return@attempt
                }
                val plain = MemorySource(patch.apply(original.open().use { it.readAll() }))
                try {
                    folder.folder(FAKE_LIBRARIES).write(name) { FakeSigner.sign(plain, it, Operation()) }
                } catch (error: UserException) {
                    throw UserException(Texts.sentences(t("{0} could not be signed.", name), error.message), error)
                }
                operation.log(t("{0}/{1} was patched and signed.", FAKE_LIBRARIES, name))
                count++
            }
        }
        return count
    }

    /** Runs a step for one file. Its error goes to the log, and the result is null then. */
    private fun attempt(name: String, operation: Operation, step: () -> Unit): Unit? = try {
        step()
    } catch (error: Exception) {
        if (error !is UserException && error !is IOException && error !is SecurityException) throw error
        operation.log(Texts.titled(name, describe(error)))
        null
    }
}
