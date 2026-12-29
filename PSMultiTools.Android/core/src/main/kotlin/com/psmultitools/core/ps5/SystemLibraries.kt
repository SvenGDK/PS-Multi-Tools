package com.psmultitools.core.ps5

import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.FolderWriter
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.i32be
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.net.ConsoleFtp
import com.psmultitools.core.net.FtpEntry
import com.psmultitools.core.net.FtpFailure
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t

/**
 * Copies the system libraries of a PS5. ftpsrv decrypts them while it sends them. The files are loaded one after the other, because many
 * requests at the same time can crash the console, and files that are complete are left out, so an interrupted run can be continued.
 */
object SystemLibraries {
    private const val ELF = 0x7F454C46
    private val folders = listOf("/system/common/lib" to "common/lib", "/system/priv/lib" to "priv/lib")
    private val extensions = setOf(".sbin", ".sprx", ".self")

    private class Library(val entry: FtpEntry, val folder: StorageFolder) {
        val name: String = FileNames.clean(entry.name)
    }

    fun download(ftp: ConsoleFtp, target: StorageFolder, operation: Operation): DumpResult {
        val writer = FolderWriter(target)
        val files = folders.flatMap { (remote, local) ->
            operation.begin(t("Reading {0}", remote))
            ftp.list(remote, operation).filter { !it.isFolder && FileNames.extension(it.name) in extensions }.map { Library(it, writer.folder(local)) }
        }
        if (files.isEmpty()) throw UserException(t("No libraries were found. The FTP server has no access to /system."))
        val existing = files.map { it.folder }.distinct().associateWith { folder -> folder.list().filterIsInstance<StorageFile>().associateBy { it.name.lowercase() } }

        val total = maxOf(1, files.sumOf { it.entry.size }).toDouble()
        var before = 0L
        var result = DumpResult()
        var encrypted = 0
        for (file in files) {
            operation.throwIfCancelled()
            val entry = file.entry
            val part = operation.part(before / total, (before + entry.size) / total)
            before += entry.size
            if (isComplete(existing.getValue(file.folder)[file.name.lowercase()], entry.size)) {
                result = result.copy(skipped = result.skipped + 1)
                operation.log(t("{0}: already complete", entry.name))
                continue
            }
            try {
                val saved = ftp.downloadFile(entry.path, file.folder, file.name, part)
                result = result.copy(files = result.files + 1, bytes = result.bytes + saved.size)
                val isEncrypted = ConsoleFtp.isSelf(head(saved))
                if (isEncrypted) encrypted++
                operation.log("${entry.name}: ${ByteSize.format(saved.size)}" + if (isEncrypted) " (${t("still encrypted")})" else "")
            } catch (error: UserException) {
                if (!ftp.isAlive(operation)) throw UserException(t("{0} Start again when the console is ready. Complete files are kept.", error.message), error)
                result = result.copy(failures = result.failures + FtpFailure(entry.path, error.message.orEmpty()))
                operation.log(Texts.titled(entry.name, error.message.orEmpty()))
            }
        }
        operation.report(1, 1)
        if (encrypted == 0) return result
        return result.withNote(
            t(
                encrypted, "{0} file is still encrypted. Use the FTP payload ftpsrv, which decrypts it.",
                "{0} files are still encrypted. Use the FTP payload ftpsrv, which decrypts them.", encrypted,
            ),
        )
    }

    /** A file only gets its name when it is complete. A decrypted file can have another size than the list says, so its start counts as well. */
    private fun isComplete(file: StorageFile?, size: Long): Boolean = file != null && file.size > 0 && (file.size == size || head(file).let { it.size == 4 && it.i32be(0) == ELF })

    private fun head(file: StorageFile): ByteArray = file.open().use { it.readUpTo(0, 4) }
}
