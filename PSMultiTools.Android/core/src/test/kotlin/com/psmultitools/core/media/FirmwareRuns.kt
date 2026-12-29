package com.psmultitools.core.media

import com.psmultitools.core.formats.PupFile
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.describe
import com.psmultitools.core.io.walk
import com.psmultitools.core.ps3.Ps3PupFile
import com.psmultitools.core.ps3.SelfFile
import com.psmultitools.core.ps3.SelfReport
import com.psmultitools.core.ps3.TarFixer
import java.io.EOFException

/** Runs the firmware tools and writes result, log and created files down like the reference program does. */
internal object FirmwareRuns {
    fun pup(file: MemoryFile, withTables: Boolean): String = run { folder, operation ->
        PupFile.open(file).use { pup ->
            val result = pup.extract(folder, withTables, operation)
            "${name(pup.isPs5)} ${name(pup.isContainer)} ${result.written} ${result.failed.joinToString(",")}"
        }
    }

    fun ps3(file: MemoryFile, archives: Boolean): String = run { folder, operation ->
        Ps3PupFile.open(file).use { pup ->
            pup.extract(folder, archives, operation)
            "${pup.version} ${pup.packageVersion} ${pup.imageVersion} ${pup.entries.size}"
        }
    }

    fun tar(file: MemoryFile): String = run { _, operation -> TarFixer.fix(file, operation).joinToString(",") } + "+ ${shortHash(file.data)}\n"

    fun self(file: MemoryFile): String = run { _, _ -> SelfReport.create(SelfFile.read(file)) }

    private fun name(value: Boolean): String = if (value) "True" else "False"

    private fun run(action: (StorageFolder, Operation) -> String): String {
        val folder = MemoryFolder().also { it.free = 1L shl 40 }
        val log = ArrayList<String>()
        val result = try {
            action(folder, Operation(log::add))
        } catch (error: UserException) {
            describe(error)
        } catch (error: EOFException) {
            describe(error)
        }
        val files = folder.walk().filter { it.second is MemoryFile }.map { (path, file) -> "+ $path ${shortHash((file as MemoryFile).data)}" }.sorted()
        return (listOf("= $result") + log.map { "- $it" } + files).joinToString("\n", postfix = "\n")
    }
}
