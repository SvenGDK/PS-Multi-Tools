package com.psmultitools.core.formats

import com.psmultitools.core.Outcome
import com.psmultitools.core.OutcomeState
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t

/** Splits a decrypted PUP update of the PS4 or PS5 into its parts, or a downloaded PS4 update into its two files. */
object PupExtractor {
    /** Usual name of the folder for the parts: the name of the file without its endings. */
    fun folderName(file: String): String =
        listOf(".pup.dec", ".dec", ".pup").firstOrNull { file.endsWith(it, ignoreCase = true) }?.let { file.dropLast(it.length) } ?: FileNames.stem(file)

    /** What the file is, for example "Decrypted PS4 update with 12 parts". Fails for other files. */
    fun describe(file: StorageFile): String = PupFile.open(file).use { pup ->
        val console = if (pup.isPs5) "PS5" else "PS4"
        val count = pup.parts.size
        if (pup.isContainer) t(count, "Downloaded {0} update with {1} encrypted file", "Downloaded {0} update with {1} encrypted files", console, count)
        else t(count, "Decrypted {0} update with {1} part", "Decrypted {0} update with {1} parts", console, count)
    }

    /**
     * Writes the parts into a folder. Files with the same name are replaced.
     * @param withTables Also writes the block tables, which only matter for research.
     */
    fun extract(file: StorageFile, folder: StorageFolder, withTables: Boolean, operation: Operation): Outcome {
        val result = PupFile.open(file).use { it.extract(folder, withTables, operation) }
        val failed = result.failed
        val message = Texts.sentences(
            t(result.written, "{0} part was written.", "{0} parts were written.", result.written),
            if (failed.isEmpty()) null else t(failed.size, "{0} part could not be read: {1}.", "{0} parts could not be read: {1}.", failed.size, Texts.listOf(failed)),
        )
        return Outcome(message, if (failed.isEmpty()) OutcomeState.Good else OutcomeState.Warning, listOf(folder))
    }
}
