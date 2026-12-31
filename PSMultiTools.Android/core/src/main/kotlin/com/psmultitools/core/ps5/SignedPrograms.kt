package com.psmultitools.core.ps5

import com.psmultitools.core.Outcome
import com.psmultitools.core.OutcomeState
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.TargetStream
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.at
import com.psmultitools.core.io.describe
import com.psmultitools.core.io.quietly
import com.psmultitools.core.io.walk
import com.psmultitools.core.packages.Ps5ExecutableKind
import com.psmultitools.core.packages.Ps5Executables
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import java.io.IOException

/** Fake signs all decrypted programs in the folder of an app and can bring the originals back. */
object SignedPrograms {
    private const val BACKUP = ".esbak"

    /**
     * The programs in a folder.
     * @property decrypted Programs that can be signed.
     * @property signed Programs with a signature.
     * @property backups Originals from earlier runs.
     * @property older Decrypted programs that have an original from an earlier run.
     */
    class Content(val decrypted: Int, val signed: Int, val backups: Int, val older: Int)

    fun read(folder: StorageFolder, operation: Operation): Content {
        val kinds = Ps5Executables.find(folder, operation = operation).map { (path, file) -> path to Ps5Executables.identify(file) }
        val backups = backups(folder, operation).mapTo(HashSet()) { it.first }
        val decrypted = kinds.filter { it.second == Ps5ExecutableKind.Decrypted }
        return Content(decrypted.size, kinds.count { it.second == Ps5ExecutableKind.Signed }, backups.size, decrypted.count { it.first + BACKUP in backups })
    }

    /**
     * Signs every decrypted program. A program that cannot be signed stays as it is.
     * @param keepsOriginals Keeps the unsigned program with .esbak at the end of its name.
     * @param replacesBackups Replaces originals of earlier runs, too.
     */
    fun sign(folder: StorageFolder, keepsOriginals: Boolean, replacesBackups: Boolean, operation: Operation): Outcome {
        val programs = Ps5Executables.find(folder, operation = operation).filter { Ps5Executables.identify(it.second) == Ps5ExecutableKind.Decrypted }
        if (programs.isEmpty()) throw UserException(t("There are no decrypted programs in this folder. Signed ones do not have to be signed again."))
        val folders = Folders(folder)
        var done = 0
        var failed = 0
        programs.forEachIndexed { index, (path, file) ->
            val step = operation.part(index.toDouble() / programs.size, (index + 1.0) / programs.size)
            step.report(0, 1, t("Signing {0}", path))
            try {
                sign(file, folders.of(path), keepsOriginals, replacesBackups, step)
                operation.log(t("Signed {0}", path))
                done++
            } catch (error: Exception) {
                if (error !is UserException && error !is IOException && error !is SecurityException) throw error
                operation.log(Texts.titled(path, describe(error)))
                failed++
            }
        }
        operation.report(1, 1)
        val signed = t(done, "{0} program was signed.", "{0} programs were signed.", done)
        if (failed == 0) return Outcome(signed, files = listOf(folder))
        val problem = t(failed, "{0} program could not be signed and is unchanged. See the log.", "{0} programs could not be signed and are unchanged. See the log.", failed)
        return Outcome(Texts.sentences(signed, problem), if (done > 0) OutcomeState.Warning else OutcomeState.Bad, listOf(folder))
    }

    private fun sign(file: StorageFile, folder: StorageFolder, keepsOriginals: Boolean, replacesBackups: Boolean, operation: Operation) {
        val name = file.name
        folder.create(name).use { result ->
            TargetStream(result.target).use { output -> file.open().use { FakeSigner.sign(it, output, operation) } }
            val old = folder.find(name + BACKUP)
            if (!keepsOriginals || (old != null && !replacesBackups)) {
                result.commit()
                return
            }
            old?.delete()
            val original = file.rename(name + BACKUP)
            try {
                result.commit()
            } catch (error: Exception) {
                quietly { original.rename(name) }
                throw error
            }
        }
    }

    /** Puts all originals back in the place of the signed programs. */
    fun restore(folder: StorageFolder, operation: Operation): Outcome {
        val backups = backups(folder, operation)
        if (backups.isEmpty()) throw UserException(t("There are no backups (.esbak) in this folder."))
        val folders = Folders(folder)
        backups.forEachIndexed { index, (path, backup) ->
            operation.throwIfCancelled()
            val original = path.dropLast(BACKUP.length)
            operation.report(index.toLong(), backups.size.toLong(), original)
            val name = original.substringAfterLast('/')
            folders.of(path).find(name)?.delete()
            backup.rename(name)
            operation.log(t("Restored {0}", original))
        }
        return Outcome(t(backups.size, "{0} program was restored.", "{0} programs were restored.", backups.size), files = listOf(folder))
    }

    /** The originals of earlier runs. A file that only has the ending as its name is none. */
    private fun backups(folder: StorageFolder, operation: Operation): List<Pair<String, StorageFile>> = folder.walk(operation)
        .filter { (path, entry) -> path.endsWith(BACKUP, ignoreCase = true) && entry.name.length > BACKUP.length }
        .mapNotNull { (path, entry) -> (entry as? StorageFile)?.let { path to it } }.toList()

    /** Looks up the folder of each path only once. */
    private class Folders(private val root: StorageFolder) {
        private val known = HashMap<String, StorageFolder>()

        fun of(path: String): StorageFolder = path.substringBeforeLast('/', "").let { parent -> known.getOrPut(parent) { root.at(parent) as StorageFolder } }
    }
}
