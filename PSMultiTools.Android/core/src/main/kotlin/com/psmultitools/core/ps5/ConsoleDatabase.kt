package com.psmultitools.core.ps5

import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.SqlDatabase
import com.psmultitools.core.io.SqlDatabases
import com.psmultitools.core.io.SqlException
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.asInputStream
import com.psmultitools.core.io.describe
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.write
import com.psmultitools.core.net.ConsoleFtp
import com.psmultitools.core.net.FtpEntry
import com.psmultitools.core.net.RemotePath
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import java.io.Closeable
import java.io.File
import java.io.IOException
import java.io.RandomAccessFile
import java.util.UUID

/**
 * Changes an SQLite file that the running console has open. The file and its journal are downloaded and saved in a dated backup that is never changed.
 * The work happens in a copy, which is checked before and after. The upload is tried under a temporary name first, then the existing file is
 * overwritten in place, so it keeps its owner and permissions, and read back. When it differs, the original is written back.
 *
 * What FTP cannot prevent: everything the console writes to the file between the download and its restart can be lost or mixed with the new data.
 */
class ConsoleDatabase private constructor(private val remotePath: String, private val folder: File, private val backup: ConsoleBackup, private val before: List<FtpEntry>?) : Closeable {
    private val name = RemotePath.nameOf(remotePath)
    private val original = File(File(folder, ORIGINAL), name)

    /** The copy that is changed. */
    val workFile: File = File(folder, name)

    /** Runs changes in one transaction. When the block fails, nothing is changed. */
    fun change(block: (SqlDatabase) -> Unit) = change(workFile, block)

    /** Reads from the copy. */
    fun <R> read(block: (SqlDatabase) -> R): R = read(workFile, block)

    /** Writes the copy to the console. Stops before the first change when the console has changed its file since the download. */
    fun upload(ftp: ConsoleFtp, operation: Operation) {
        val temporary = "$remotePath.psmt"
        val data = workFile.readBytes()
        val now = filesOf(ftp, remotePath, operation)
        if (before != null && compared(now) != compared(before)) {
            throw UserException(t("The console has changed {0} since the download. Nothing was uploaded. Open the Settings on the console, stay there and try again.", name))
        }

        // The trial proves that the connection holds and the disk has space before the file in use is touched.
        operation.begin(t("Testing the upload of {0}", name))
        try {
            ftp.write(temporary, data, operation)
            compare(ftp, temporary, workFile, operation)
        } finally {
            remove(ftp, temporary, operation)
        }
        operation.throwIfCancelled()

        operation.begin(t("Writing {0}", name))
        // From here on a cancelled job would leave a half written file, so it cannot be cancelled any more.
        val safe = Operation()
        try {
            ftp.write(remotePath, data, safe)
            compare(ftp, remotePath, workFile, safe)
        } catch (error: Exception) {
            throw if (now.isEmpty() || (error !is UserException && error !is IOException)) error else writeBack(ftp, operation, error)
        }
        // The journal belongs to the old file. The console would write its pages over the new one.
        now.filter { it.name != name }.forEach { ftp.deleteFile(it.path, safe) }
        operation.log(t("{0} was written to the console and checked.", name))
    }

    /** Deletes the copies in the cache. The backup stays. */
    override fun close() {
        folder.deleteRecursively()
    }

    /** After a failed write the untouched original goes back to the console. */
    private fun writeBack(ftp: ConsoleFtp, operation: Operation, error: Exception): UserException {
        operation.log(Texts.sentences(describe(error), t("The original is being restored.")))
        val safe = Operation()
        try {
            ftp.write(remotePath, original.readBytes(), safe)
            compare(ftp, remotePath, original, safe)
            return UserException(Texts.sentences(t("{0} could not be written.", name), describe(error), t("The original is back on the console.")), error)
        } catch (second: Exception) {
            if (second !is UserException && second !is IOException) throw second
            operation.log(describe(second))
        }
        return UserException(
            Texts.sentences(
                t("{0} could not be written, and the original could not be restored.", name), describe(error),
                t("Do not restart the console. Check the connection and choose \"Restore a backup\". The original is {0}.", backup.placeOf(name)),
            ),
            error,
        )
    }

    /** Reads a file of the console and compares it with the one that was sent. */
    private fun compare(ftp: ConsoleFtp, path: String, expected: File, operation: Operation) {
        val checks = DiskFolder(File(folder, "check"))
        val isEqual = try {
            ftp.downloadFile(path, checks, name, operation).let { read -> read.size == expected.length() && isEqual(read.open(), DiskFile(expected).open()) }
        } finally {
            checks.file.deleteRecursively()
        }
        if (!isEqual) throw UserException(t("{0} arrived with errors.", RemotePath.nameOf(path)))
    }

    /** Takes over the changes that are still in the journal and checks the copy. */
    private fun prepare(): ConsoleDatabase {
        original.copyTo(workFile)
        val journal = File(original.path + JOURNAL)
        if (journal.isFile) journal.copyTo(File(workFile.path + JOURNAL))
        merge(workFile)
        return this
    }

    companion object {
        private const val ORIGINAL = "original"
        private const val JOURNAL = "-wal"
        private const val SHARED_MEMORY = "-shm"
        private const val ATTEMPTS = 3

        /** Downloads the database with its journal files, saves them in the backup and checks them. Several databases can share one backup. */
        fun download(ftp: ConsoleFtp, remotePath: String, backup: ConsoleBackup, operation: Operation): ConsoleDatabase {
            val name = RemotePath.nameOf(remotePath)
            val folder = newFolder(backup.cache)
            try {
                val files = downloadStable(ftp, remotePath, File(folder, ORIGINAL), operation)
                for (file in files) save(File(File(folder, ORIGINAL), file.name), backup.folder)
                backup.register(name, remotePath, isDatabase = true)
                operation.log(t("The original was saved in {0} ({1}).", backup.folder.location, Texts.listOf(files.map { it.name })))
                return ConsoleDatabase(remotePath, folder, backup, files).prepare()
            } catch (error: Throwable) {
                folder.deleteRecursively()
                throw error
            }
        }

        /** Downloads a database for reading only. Null when the console does not have it. */
        internal fun <R> readFrom(ftp: ConsoleFtp, remotePath: String, cache: File, operation: Operation, block: (SqlDatabase) -> R): R? {
            val folder = newFolder(cache)
            try {
                for (suffix in listOf("", JOURNAL)) {
                    if (ftp.find(remotePath + suffix, operation) != null) ftp.downloadFile(remotePath + suffix, DiskFolder(folder), RemotePath.nameOf(remotePath) + suffix, operation)
                }
                return File(folder, RemotePath.nameOf(remotePath)).takeIf { it.isFile }?.let { read(it, block) }
            } finally {
                folder.deleteRecursively()
            }
        }

        /** Opens a backup, to write it back to the console. */
        fun fromBackup(backup: ConsoleBackup, file: BackupFile): ConsoleDatabase {
            val folder = newFolder(backup.cache)
            try {
                val name = RemotePath.nameOf(file.remotePath)
                val target = File(folder, ORIGINAL).also { it.mkdirs() }
                for (suffix in listOf("", JOURNAL)) {
                    val saved = backup.find(file.name + suffix)
                    if (saved == null && suffix.isEmpty()) throw UserException(t("The backup {0} does not exist.", backup.placeOf(file.name)))
                    saved?.open()?.use { source -> source.asInputStream().use { input -> File(target, name + suffix).outputStream().use { input.copyTo(it, BLOCK_SIZE) } } }
                }
                return ConsoleDatabase(file.remotePath, folder, backup, null).prepare()
            } catch (error: Throwable) {
                folder.deleteRecursively()
                throw error
            }
        }

        /** Changes a database on this device: one transaction, checks before and after, no open file at the end. */
        fun change(file: File, block: (SqlDatabase) -> Unit) = use(file) { database ->
            check(database, file)
            database.transaction { block(database) }
            database.query(MERGE) {}
            check(database, file)
        }

        /** Reads from a database on this device. */
        fun <R> read(file: File, block: (SqlDatabase) -> R): R = use(file, block)

        /** Takes over the changes that are still in the journal. After that the file is complete without it. */
        internal fun merge(file: File) {
            use(file) { database ->
                check(database, file)
                database.query(MERGE) {}
            }
            if (File(file.path + JOURNAL).length() > 0) throw UserException(t("The journal of {0} could not be merged.", file.name))
        }

        internal fun newFolder(cache: File): File = File(cache, "database-" + UUID.randomUUID()).also {
            if (!it.mkdirs()) throw UserException(t("The folder {0} could not be created.", it.path))
        }

        private const val BLOCK_SIZE = 1 shl 18
        private const val MERGE = "PRAGMA wal_checkpoint(TRUNCATE)"

        /** Downloads all files of a database until none of them has changed in the meantime. */
        private fun downloadStable(ftp: ConsoleFtp, remotePath: String, folder: File, operation: Operation): List<FtpEntry> {
            val name = RemotePath.nameOf(remotePath)
            for (attempt in 1..ATTEMPTS) {
                val files = filesOf(ftp, remotePath, operation)
                if (files.isEmpty()) throw UserException(t("{0} does not exist on the console.", remotePath))
                files.forEach { ftp.downloadFile(it.path, DiskFolder(folder), it.name, operation) }
                if (compared(filesOf(ftp, remotePath, operation)) == compared(files) && compared(files).all { File(folder, it.name).length() == it.size }) return files
                folder.deleteRecursively()
                if (attempt < ATTEMPTS) {
                    operation.log(t("{0} changed during the download. Downloading it again.", name))
                    operation.sleep(1000)
                }
            }
            throw UserException(t("The console changes {0} all the time. Open the Settings on the console, stay there and try again.", name))
        }

        /** Copies a file into the backup and makes sure that it arrived there. */
        private fun save(file: File, target: StorageFolder) {
            val saved = target.write(file.name) { output -> file.inputStream().use { it.copyTo(output, BLOCK_SIZE) } }
            if (!isEqual(saved.open(), DiskFile(file).open())) throw UserException(Texts.titled(file.name, t("The file could not be saved.")))
        }

        private fun isEqual(first: RandomSource, second: RandomSource): Boolean = first.use { a ->
            second.use { b ->
                if (a.size != b.size) return false
                var position = 0L
                while (position < a.size) {
                    val part = a.readUpTo(position, BLOCK_SIZE)
                    if (part.isEmpty() || !part.contentEquals(b.readUpTo(position, BLOCK_SIZE))) return false
                    position += part.size
                }
                true
            }
        }

        private fun filesOf(ftp: ConsoleFtp, remotePath: String, operation: Operation): List<FtpEntry> {
            val name = RemotePath.nameOf(remotePath)
            val all = ftp.list(RemotePath.folderOf(remotePath), operation).filter { !it.isFolder }
            if (all.none { it.name == name }) return emptyList()
            return all.filter { it.name == name || it.name == name + JOURNAL || it.name == name + SHARED_MEMORY }.sortedBy { it.name }
        }

        /** The files that show whether the console has written something. The shared memory file changes with every access and has no data of its own. */
        private fun compared(files: List<FtpEntry>): List<FtpEntry> = files.filter { !it.name.endsWith(SHARED_MEMORY) }

        private fun remove(ftp: ConsoleFtp, path: String, operation: Operation) {
            // Also after a cancel nothing should stay on the console.
            val own = Operation()
            try {
                if (ftp.exists(path, own)) ftp.deleteFile(path, own)
            } catch (error: UserException) {
                operation.log(t("The test file {0} could not be deleted: {1}", path, error.message))
            }
        }

        private fun <R> use(file: File, work: (SqlDatabase) -> R): R {
            if (!file.isFile) throw UserException(t("The file {0} does not exist.", file.name))
            val mode = modeOf(file)
            val result = try {
                SqlDatabases.open(file).use(work)
            } catch (error: SqlException) {
                throw UserException(Texts.titled(file.name, explain(error)), error)
            }
            restoreMode(file, mode)
            return result
        }

        /** Two bytes in the header tell how changes are kept: in a rollback file or in a "-wal" file. */
        private const val MODE = 18L

        private fun modeOf(file: File): ByteArray = DiskFile(file).open().use { it.readUpTo(MODE, 2) }

        /** Android changes the mode of the files that it opens. The console expects its own one. */
        private fun restoreMode(file: File, mode: ByteArray) {
            if (mode.size != 2 || mode[0] !in 1..2 || mode[1] !in 1..2 || File(file.path + JOURNAL).length() > 0 || modeOf(file).contentEquals(mode)) return
            RandomAccessFile(file, "rw").use {
                it.seek(MODE)
                it.write(mode)
            }
        }

        private fun explain(error: SqlException): String = when (error.code) {
            5, 6 -> t("The file is in use by another program.")
            8 -> t("The file is write-protected.")
            11 -> t("The database is damaged.")
            26 -> t("This is not an SQLite database.")
            else -> error.message.orEmpty()
        }

        private fun check(database: SqlDatabase, file: File) {
            val problems = database.problems()
            if (problems.isNotEmpty()) throw UserException(t("{0} is damaged: {1}", file.name, problems.joinToString("; ")))
        }
    }
}
