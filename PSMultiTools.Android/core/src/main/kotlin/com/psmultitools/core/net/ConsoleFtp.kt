package com.psmultitools.core.net

import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.Counts
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.PendingFile
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.describe
import com.psmultitools.core.io.i32be
import com.psmultitools.core.io.quietly
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.requireSpace
import com.psmultitools.core.io.walk
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import java.io.ByteArrayOutputStream
import java.io.Closeable
import java.io.IOException
import java.util.Timer
import java.util.concurrent.CancellationException
import java.util.concurrent.TimeUnit
import java.util.concurrent.locks.ReentrantLock
import kotlin.concurrent.schedule
import kotlin.concurrent.withLock

/** Address and login of an FTP server on a console. */
data class FtpAddress(val host: String, val port: Int, val user: String = "anonymous", val password: String = "anonymous")

/** A file or folder that could not be transferred. */
data class FtpFailure(val path: String, val reason: String)

/** What a folder transfer has done. */
data class FtpFolderResult(val files: Int, val bytes: Long, val skipped: Int, val failures: List<FtpFailure>)

/**
 * FTP connection to a console. Plain FTP, passive, UTF-8. Commands of several callers run one after the other.
 * Works with ftpsrv, etaHEN, FTPS5, GoldHEN and webMAN MOD: it only uses commands that all of them know, and it asks for sizes
 * with a folder list, because some of these servers answer SIZE in a wrong format.
 */
class ConsoleFtp private constructor(private val address: FtpAddress) : Closeable {
    private val gate = ReentrantLock()
    private var control: FtpControl? = null

    @Volatile private var isClosed = false

    val host: String get() = address.host
    val port: Int get() = address.port

    /** Files and folders of a folder, folders first, sorted by name. Fails when the folder does not exist. */
    fun list(folder: String, operation: Operation, withRights: Boolean = false): List<FtpEntry> =
        run(t("{0} could not be listed.", folder), operation) { list(it, RemotePath.clean(folder), operation, withRights) }

    /** The entry of a path, or null when it does not exist. */
    fun find(path: String, operation: Operation): FtpEntry? = run(t("{0} could not be checked.", path), operation) { find(it, RemotePath.clean(path), operation) }

    fun exists(path: String, operation: Operation): Boolean = find(path, operation) != null

    /** A small file in memory, or null when it does not exist. */
    fun read(path: String, operation: Operation, maxSize: Int = 32 shl 20): ByteArray? {
        val full = RemotePath.clean(path)
        return run(t("{0} could not be read.", full), operation) { c ->
            val data = ByteArrayOutputStream()
            try {
                receive(c, full, 0, operation) { buffer, count ->
                    data.write(buffer, 0, count)
                    if (data.size() > maxSize) throw UserException(t("{0} is larger than {1}.", full, ByteSize.format(maxSize.toLong())))
                }
                data.toByteArray()
            } catch (error: FtpRefusal) {
                if (!error.isFinal || error.reply.code < 500) throw error
                if (error.saysMissing || find(c, full, operation) == null) null else throw error
            }
        }
    }

    /** Writes a small file directly under its name, so an existing file keeps its owner and permissions. Creates missing folders and checks the size afterwards. */
    fun write(path: String, data: ByteArray, operation: Operation) {
        val full = RemotePath.clean(path)
        run(t("{0} could not be written.", full), operation) { c ->
            storeWithFolder(c, full, MemorySource(data), operation) {}
            checkSize(c, full, data.size.toLong(), isSelf(data), operation)
        }
    }

    /** Downloads one file into a folder. A broken connection is continued where it stopped. */
    fun downloadFile(remote: String, folder: StorageFolder, name: String, operation: Operation): StorageFile {
        val entry = find(remote, operation) ?: throw UserException(t("{0} does not exist on the console.", remote))
        if (entry.isFolder) throw UserException(t("{0} is a folder, not a file.", remote))
        operation.report(0, maxOf(1, entry.size), t("Downloading {0}", entry.name))
        folder.requireSpace(entry.size)
        val file = download(entry, folder.create(name), TransferStatus(operation, entry.size), entry.name)
        operation.report(1, 1)
        return file
    }

    /**
     * Downloads the content of a folder. All files are tried. Files that failed end up in the result when [keepGoing] is set, otherwise an error names them at the end.
     * Links are left out.
     * @param filter Returns false for files and folders to leave out.
     * @param skipComplete Leaves out files that exist already with the same size, to continue an earlier download.
     */
    fun downloadFolder(remote: String, target: StorageFolder, operation: Operation, keepGoing: Boolean = false, skipComplete: Boolean = false, filter: (FtpEntry) -> Boolean = { true }): FtpFolderResult {
        val root = RemotePath.clean(remote)
        val entries = listTree(root, operation, filter)
        val files = entries.filter { !it.isFolder && !it.isLink }
        entries.filter { it.isLink }.forEach { operation.log(t("{0} is a link and was left out.", it.path)) }
        val total = files.sumOf { it.size }
        target.requireSpace(total)
        val writer = com.psmultitools.core.io.FolderWriter(target)
        entries.filter { it.isFolder }.forEach {
            operation.throwIfCancelled()
            writer.folder(RemotePath.relative(root, it.path))
        }

        val targets = FileNames.distinct(files.map { FileNames.partsInside(RemotePath.relative(root, it.path)).joinToString("/") })
        val status = TransferStatus(operation, total)
        val failures = mutableListOf<FtpFailure>()
        var copied = 0L
        var count = 0
        var skipped = 0
        files.forEachIndexed { i, file ->
            operation.throwIfCancelled()
            val folder = writer.folder(targets[i].substringBeforeLast('/', ""))
            val name = targets[i].substringAfterLast('/')
            if (skipComplete && (folder.find(name) as? StorageFile)?.size == file.size) {
                skipped++
                status.skip(file.size)
                return@forEachIndexed
            }
            val before = status.done
            try {
                download(file, saving { folder.create(name) }, status, t("{0} ({1} of {2})", file.name, i + 1, files.size))
                count++
                copied += file.size
            } catch (error: UserException) {
                if (!isAlive(operation)) throw error
                failures += FtpFailure(file.path, error.message.orEmpty())
                operation.log(Texts.titled(file.path, error.message.orEmpty()))
            }
            status.done = before + file.size
        }
        if (failures.isNotEmpty() && !keepGoing) {
            throw UserException(summary(failures, t(failures.size, "{0} of {1} files could not be downloaded.", "{0} of {1} files could not be downloaded.", failures.size, files.size)))
        }
        operation.report(1, 1)
        return FtpFolderResult(count, copied, skipped, failures)
    }

    /** Uploads one file. While it runs the data is in "name.part", so an existing file is only replaced by a complete one. Creates missing folders. */
    fun uploadFile(source: RandomSource, remote: String, operation: Operation) {
        val path = RemotePath.clean(remote)
        val name = RemotePath.nameOf(path)
        operation.report(0, maxOf(1, source.size), t("Uploading {0}", name))
        upload(source, path, TransferStatus(operation, source.size), name)
        operation.report(1, 1)
    }

    /** Uploads the content of a folder into a folder on the console, which is created when it is missing. Existing files are replaced. */
    fun uploadFolder(local: StorageFolder, remote: String, operation: Operation, keepGoing: Boolean = false): FtpFolderResult {
        val root = RemotePath.clean(remote)
        operation.begin(t("Reading {0}", local.name))
        val entries = local.walk(operation).toList()
        createFolder(root, operation)
        for ((path, entry) in entries) if (entry is StorageFolder) createFolder(RemotePath.combine(root, path), operation)
        val files = entries.mapNotNull { (path, entry) -> (entry as? StorageFile)?.let { RemotePath.combine(root, path) to it } }

        val status = TransferStatus(operation, files.sumOf { it.second.size })
        val failures = mutableListOf<FtpFailure>()
        var copied = 0L
        files.forEachIndexed { i, (target, file) ->
            operation.throwIfCancelled()
            val before = status.done
            try {
                val source = try {
                    file.open()
                } catch (error: IOException) {
                    throw UserException(t("{0} could not be read. {1}", file.name, describe(error)), error)
                }
                source.use { upload(it, target, status, t("{0} ({1} of {2})", file.name, i + 1, files.size)) }
                copied += file.size
            } catch (error: UserException) {
                if (!isAlive(operation)) throw error
                failures += FtpFailure(target, error.message.orEmpty())
                operation.log(Texts.titled(target, error.message.orEmpty()))
            }
            status.done = before + file.size
        }
        if (failures.isNotEmpty() && !keepGoing) {
            throw UserException(summary(failures, t(failures.size, "{0} of {1} files could not be uploaded.", "{0} of {1} files could not be uploaded.", failures.size, files.size)))
        }
        operation.report(1, 1)
        return FtpFolderResult(files.size - failures.size, copied, 0, failures)
    }

    /** Creates a folder with all missing parents. An existing folder is fine. */
    fun createFolder(path: String, operation: Operation) = run(t("The folder {0} could not be created.", path), operation) { createFolder(it, RemotePath.clean(path), operation) }

    /** Renames or moves a file or folder. An existing file with the new name is replaced. */
    fun rename(from: String, to: String, operation: Operation) {
        val source = RemotePath.clean(from)
        val target = RemotePath.clean(to)
        change(t("{0} could not be renamed.", from), operation, { find(it, source, operation) == null && find(it, target, operation) != null }) { rename(it, source, target, operation) }
    }

    fun deleteFile(path: String, operation: Operation) {
        val full = RemotePath.clean(path)
        change(t("{0} could not be deleted.", path), operation, { find(it, full, operation) == null }) { it.command("DELE $full") }
    }

    /** Deletes a folder with everything in it. Links are removed, the files behind them stay. */
    fun deleteFolder(path: String, operation: Operation) {
        val root = RemotePath.clean(path)
        if (root == "/") throw UserException(t("The root folder of the console cannot be deleted."))
        operation.begin(t("Deleting {0}", RemotePath.nameOf(root)))
        var count = 0

        fun delete(folder: String, depth: Int) {
            // The servers list a link to a folder like a real folder. DELE removes such a link and fails for a folder with content, so nothing behind a link is touched.
            var isGone = false
            change(t("{0} could not be deleted.", folder), operation, { c -> (find(c, folder, operation) == null).also { isGone = it } }) { isGone = it.attempt("DELE $folder") }
            if (isGone) return
            if (depth > MAX_DEPTH) throw UserException(t("{0} is nested too deeply.", folder))
            for (entry in list(folder, operation)) {
                if (entry.isFolder) {
                    delete(entry.path, depth + 1)
                    continue
                }
                deleteFile(entry.path, operation)
                if (++count % 10 == 0) operation.begin(t(count, "Deleting {0}, {1} file deleted", "Deleting {0}, {1} files deleted", RemotePath.nameOf(root), count))
            }
            change(t("{0} could not be deleted.", folder), operation, { find(it, folder, operation) == null }) { it.command("RMD $folder") }
        }
        delete(root, 0)
    }

    /** All files and folders below a folder. Folders come before their content. */
    fun listTree(folder: String, operation: Operation, filter: (FtpEntry) -> Boolean = { true }): List<FtpEntry> {
        val root = RemotePath.clean(folder)
        val found = mutableListOf<FtpEntry>()
        operation.begin(t("Reading {0}", root))

        fun read(path: String, depth: Int) {
            for (entry in list(path, operation)) {
                if (!filter(entry)) continue
                found += entry
                if (found.size % 200 == 0) operation.begin(Texts.listOf(listOf(t("Reading {0}", root), Counts.entries(found.size))))
                if (!entry.isFolder || entry.isLink) continue
                // Links that point to a parent folder would never end.
                if (depth >= MAX_DEPTH) operation.log(t("{0} is nested too deeply and was left out.", entry.path)) else read(entry.path, depth + 1)
            }
        }
        read(root, 0)
        return found
    }

    /** Sends a raw command such as "SITE CHMOD 755 /data/x" and returns the text of the answer. Fails when the console refuses it. */
    fun sendCommand(command: String, operation: Operation): String = run(t("The console refused the command {0}.", command.substringBefore(' ')), operation) { it.command(command, FtpControl.SLOW_TIME).text }

    /** Sends a raw command. The first value tells whether the console accepted it. */
    fun tryCommand(command: String, operation: Operation): Pair<Boolean, String> = run(t("The command failed."), operation) { c -> c.execute(command, FtpControl.SLOW_TIME).let { it.isSuccess to it.text } }

    /** Tells a lost connection from an error with one file. Tries to connect again first. */
    fun isAlive(operation: Operation): Boolean = try {
        run("", operation) { it.attempt("NOOP") || true }
    } catch (_: UserException) {
        false
    }

    override fun close() {
        isClosed = true
        // A console that was switched off must not hold up the page.
        val old = control ?: return
        control = null
        quietly {
            old.socket.soTimeout = 800
            old.execute("QUIT", 800)
        }
        quietly { old.close() }
    }

    private fun open(operation: Operation): FtpControl {
        drop()
        try {
            val fresh = FtpControl(operation.connect(host, port, 5000) { it.keepAlive = true })
            control = fresh
            operation.watch(fresh) { it.login(address.user.ifEmpty { "anonymous" }, address.password) }
            return fresh
        } catch (error: IOException) {
            drop()
            operation.throwIfCancelled()
            throw UserException(t("No connection to {0}:{1}. Start the FTP payload on the console and check the address.", host, port), error)
        } catch (error: Exception) {
            drop()
            throw error
        }
    }

    private fun drop() {
        val old = control
        control = null
        quietly { old?.close() }
    }

    /**
     * Runs one command. Lost connections are opened again and the command is repeated once. After every other error than a refusal by the server
     * the connection is dropped, because answers of the interrupted command may still be on the way.
     */
    private fun <R> run(failure: String, operation: Operation, repeat: Boolean = true, command: (FtpControl) -> R): R = locked(operation) {
        var attempt = 1
        while (true) {
            if (isClosed) throw UserException(t("The connection to {0}:{1} was lost.", host, port))
            val c = control ?: open(operation)
            try {
                return operation.watch(c, command)
            } catch (error: CancellationException) {
                drop()
                throw error
            } catch (error: FtpRefusal) {
                if (error.isFinal) throw UserException(Texts.sentences(failure, t("The console answered: {0}", "${error.reply.code} ${error.reply.text}".trim())), error)
                drop()
                if (!repeat || attempt > 1) throw UserException(Texts.sentences(failure, t("The connection to {0}:{1} was lost.", host, port)), error)
            } catch (error: IOException) {
                drop()
                if (!repeat || attempt > 1) throw UserException(Texts.sentences(failure, t("The connection to {0}:{1} was lost.", host, port)), error)
            } catch (error: Exception) {
                // Answers of the interrupted command may still be on the way.
                drop()
                throw error
            }
            attempt++
        }
        @Suppress("UNREACHABLE_CODE")
        error("unreachable")
    }

    /** Waits until other jobs have finished with the connection. Such a job can take long, so the wait ends when this one is cancelled. */
    private inline fun <R> locked(operation: Operation, block: () -> R): R {
        while (!gate.tryLock(100, TimeUnit.MILLISECONDS)) operation.throwIfCancelled()
        return try {
            block()
        } finally {
            gate.unlock()
        }
    }

    /**
     * Runs a command that changes something. A connection is often lost while the answer is on its way, so before the command is repeated
     * [isDone] checks whether the console has done it already.
     */
    private fun change(failure: String, operation: Operation, isDone: (FtpControl) -> Boolean, command: (FtpControl) -> Unit) {
        var isRepeated = false
        run(failure, operation) { c ->
            val skip = isRepeated && isDone(c)
            isRepeated = true
            if (!skip) command(c)
        }
    }

    private fun list(c: FtpControl, folder: String, operation: Operation, withRights: Boolean = false): List<FtpEntry> {
        // ftpsrv 0.23 ignores the folder in "MLSD folder" and lists the current one. Changing the current folder first works with all servers.
        c.command("CWD $folder")
        var entries: List<FtpEntry>? = null
        if (c.hasMlsd) entries = try {
            readList(c, "MLSD", operation).mapNotNull { FtpList.parseMlsd(folder, it) }
        } catch (error: FtpRefusal) {
            if (error.reply.code !in setOf(500, 501, 502, 504)) throw error
            null
        }
        val result = entries ?: readList(c, "LIST", operation).mapNotNull { FtpList.parseUnix(folder, it) }
        // ftpsrv sends exact times with MLSD, but permissions and owners only with LIST, which has no years.
        val rights = if (withRights && entries != null && entries.isNotEmpty() && entries.all { it.mode == null }) {
            readList(c, "LIST", operation).mapNotNull { FtpList.parseUnix(folder, it) }.associateBy { it.name }
        } else {
            emptyMap()
        }
        return result.map { entry -> rights[entry.name]?.let { entry.copy(mode = it.mode, owner = it.owner) } ?: entry }
            .sortedWith(compareByDescending<FtpEntry> { it.isFolder }.thenBy(String.CASE_INSENSITIVE_ORDER) { it.name })
    }

    private fun readList(c: FtpControl, command: String, operation: Operation): List<String> {
        val text = ByteArrayOutputStream()
        transfer(c, command, operation) { data ->
            val input = data.getInputStream()
            val buffer = ByteArray(1 shl 14)
            while (true) {
                val read = input.read(buffer)
                if (read < 0) break
                text.write(buffer, 0, read)
            }
        }
        return text.toString("UTF-8").split('\n').map { it.trimEnd('\r') }.filter { it.isNotEmpty() }
    }

    private fun find(c: FtpControl, path: String, operation: Operation): FtpEntry? {
        if (path == "/") return FtpEntry("/", "/", true)
        return try {
            list(c, RemotePath.folderOf(path), operation).firstOrNull { it.path == path }
        } catch (error: FtpRefusal) {
            if (error.isFinal) null else throw error
        }
    }

    private fun createFolder(c: FtpControl, path: String, operation: Operation) {
        if (path == "/") return
        try {
            c.command("MKD $path")
            return
        } catch (error: FtpRefusal) {
            if (!error.isFinal) throw error
            val existing = find(c, path, operation)
            if (existing != null) {
                if (existing.isFolder || existing.isLink) return
                throw UserException(t("{0} is a file, not a folder.", path))
            }
            val parent = RemotePath.folderOf(path)
            if (find(c, parent, operation) != null) throw error
            createFolder(c, parent, operation)
        }
        c.command("MKD $path")
    }

    private fun rename(connection: FtpControl, from: String, to: String, operation: Operation) {
        connection.command("RNFR $from")
        if (connection.attempt("RNTO $to")) return
        // Some file systems do not replace an existing file while they rename. FTPS5 also sends a second answer after the error, so a new connection is needed.
        val c = open(operation)
        operation.watch(c) {
            if (find(c, to, operation)?.isFolder != false || find(c, from, operation)?.isFolder != false) {
                throw UserException(t("{0} could not be renamed to {1}. The console refused it.", from, RemotePath.nameOf(to)))
            }
            c.command("DELE $to")
            c.command("RNFR $from")
            c.command("RNTO $to")
        }
    }

    /** Reads a file from an offset to its end and passes each block on. */
    private fun receive(c: FtpControl, path: String, offset: Long, operation: Operation, onData: (ByteArray, Int) -> Unit) {
        // ftpsrv decrypts system files before it answers.
        transfer(c, "RETR $path", operation, offset) { data ->
            val input = data.getInputStream()
            val buffer = ByteArray(BUFFER_SIZE)
            while (true) {
                val read = input.read(buffer)
                if (read < 0) break
                onData(buffer, read)
            }
        }
    }

    private fun store(c: FtpControl, path: String, source: RandomSource, offset: Long, operation: Operation, onData: (Int) -> Unit) {
        transfer(c, (if (offset > 0) "APPE " else "STOR ") + path, operation) { data ->
            val output = data.getOutputStream()
            val buffer = ByteArray(BUFFER_SIZE)
            var position = offset
            while (position < source.size) {
                val read = try {
                    source.read(position, buffer)
                } catch (error: IOException) {
                    throw LocalError(Texts.sentences(t("The file could not be read."), describe(error)))
                }
                if (read <= 0) break
                output.write(buffer, 0, read)
                position += read
                onData(read)
            }
            output.flush()
        }
    }

    /** Opens a data connection, moves the data and reads the final answer. */
    private fun transfer(c: FtpControl, command: String, operation: Operation, offset: Long = 0, move: (java.net.Socket) -> Unit) {
        FtpControl.checkText(command)
        val data = c.openData()
        var isOpen = false
        try {
            operation.guard(data) {
                if (offset > 0) c.command("REST $offset")
                val reply = c.execute(command, FtpControl.SLOW_TIME)
                if (reply.code !in 100..299) throw FtpRefusal(reply)
                isOpen = true
                move(data)
                // Some servers only notice the end of an upload when the connection is closed.
                data.close()
                if (reply.code >= 200) return@guard
                val end = c.readReply(FtpControl.SLOW_TIME)
                if (!end.isSuccess) throw FtpRefusal(end)
            }
        } catch (error: IOException) {
            if (!isOpen || error is FtpRefusal) throw error
            operation.throwIfCancelled()
            // The console often gives a reason, for example that its disk is full.
            val late = runCatching { c.readReply(FtpControl.BROKEN_TIME) }.getOrNull()
            if (late != null && late.code >= 400) throw FtpRefusal(late)
            throw error
        }
    }

    /** Stores a file and creates its folder when the first attempt is refused. */
    private fun storeWithFolder(c: FtpControl, path: String, source: RandomSource, operation: Operation, onData: (Int) -> Unit) {
        var isStarted = false
        val count = { bytes: Int ->
            isStarted = true
            onData(bytes)
        }
        try {
            store(c, path, source, 0, operation, count)
            return
        } catch (error: FtpRefusal) {
            if (!error.isFinal || isStarted) throw error
            val folder = RemotePath.folderOf(path)
            if (find(c, folder, operation) != null) throw error
            createFolder(c, folder, operation)
        }
        store(c, path, source, 0, operation, count)
    }

    private fun checkSize(c: FtpControl, path: String, size: Long, isSelf: Boolean, operation: Operation) {
        // ftpsrv lists signed programs with the size of the program inside.
        if (isSelf) return
        val entry = find(c, path, operation) ?: throw UserException(t("{0} is missing after the upload.", path))
        if (entry.size != size) throw UserException(t("Only {0} of {1} bytes of {2} arrived. Check the free space on the console.", entry.size, size, entry.name))
    }

    private fun download(file: FtpEntry, output: PendingFile, status: TransferStatus, label: String): StorageFile = output.use {
        val operation = status.operation
        val start = status.done
        var position = 0L
        var attempt = 1
        while (true) {
            val before = position
            status.done = start + before
            try {
                run(t("{0} could not be downloaded.", file.name), operation, repeat = false) { c ->
                    receive(c, file.path, before, operation) { buffer, count ->
                        saving { output.target.write(position, buffer, 0, count) }
                        position += count
                        status.add(count.toLong(), label)
                    }
                }
                break
            } catch (error: UserException) {
                val inner = error.cause
                if (attempt >= MAX_ATTEMPTS || inner !is IOException || (inner is FtpRefusal && inner.isFinal && before == 0L)) throw error
                // FTPS5 does not know REST and refuses to continue, so the file starts again.
                if (inner is FtpRefusal && inner.isFinal) position = 0 else if (position > before) attempt = 1
                operation.sleep(400L * attempt)
                attempt++
            }
        }
        output.target.truncate(position)
        // Files that change and system files that are decrypted while they are sent have another size than the list says.
        if (position != file.size && file.size > 0) operation.log(t("{0}: {1} bytes received, {2} bytes listed.", file.path, position, file.size))
        saving { output.commit() }
    }

    private fun upload(source: RandomSource, remote: String, status: TransferStatus, label: String) {
        val operation = status.operation
        val isSelf = isSelf(source.readUpTo(0, 4))
        val name = RemotePath.nameOf(remote)
        val part = RemotePath.combine(RemotePath.folderOf(remote), if (name.toByteArray().size <= 245) "$name.part" else System.nanoTime().toString(36) + ".part")
        val start = status.done
        try {
            var offset = 0L
            var attempt = 1
            while (true) {
                val before = offset
                var sent = before
                status.done = start + before
                try {
                    run(t("{0} could not be uploaded.", name), operation, repeat = false) { c ->
                        val count = { bytes: Int ->
                            sent += bytes
                            status.add(bytes.toLong(), label)
                        }
                        if (before > 0) store(c, part, source, before, operation, count) else storeWithFolder(c, part, source, operation, count)
                        checkSize(c, part, source.size, isSelf, operation)
                    }
                    break
                } catch (error: UserException) {
                    val inner = error.cause
                    if (attempt >= MAX_ATTEMPTS || inner !is IOException || (inner is FtpRefusal && inner.isFinal && before == 0L)) throw error
                    operation.sleep(400L * attempt)
                    // What the console has stored is kept. Servers without APPE start again.
                    val restart = isSelf || (inner is FtpRefusal && inner.isFinal)
                    val stored = if (restart) 0 else find(part, operation)?.size ?: 0
                    offset = if (stored in 1..sent) stored else 0
                    attempt = if (offset > before) 2 else attempt + 1
                }
            }
            rename(part, remote, operation)
        } catch (error: Exception) {
            removeQuietly(part)
            throw error
        }
    }

    /** Deletes a partial file after an error or a cancelled upload. A console that hangs must not hold up the page. */
    private fun removeQuietly(path: String) {
        val operation = Operation()
        val limit = Timer(true)
        limit.schedule(6000) { operation.cancel() }
        quietly { run("", operation, repeat = false) { it.attempt("DELE $path") } }
        limit.cancel()
    }

    private fun summary(failures: List<FtpFailure>, text: String): String =
        Texts.sentences(text, Texts.firstOf(failures.map { it.path }, 6) + ".", failures.first().reason)

    private inline fun <R> saving(block: () -> R): R = try {
        block()
    } catch (error: IOException) {
        throw LocalError(Texts.sentences(t("The file could not be saved."), describe(error)))
    }

    /** An error of the device. It carries no cause, because that would look like a lost connection and start the transfer again. */
    private class LocalError(message: String) : UserException(message)

    companion object {
        private const val BUFFER_SIZE = 1 shl 18
        private const val MAX_ATTEMPTS = 4
        private const val MAX_DEPTH = 60

        /** Connects and logs in. */
        fun connect(address: FtpAddress, operation: Operation): ConsoleFtp {
            val connection = ConsoleFtp(address.copy(host = address.host.trim()))
            connection.gate.withLock { connection.open(operation) }
            return connection
        }

        /** Connects to the first FTP server that answers: the port of the settings, then the usual ports 2121 (ftpsrv, GoldHEN) and 1337 (etaHEN, FTPS5). */
        fun connectToAny(address: FtpAddress, operation: Operation): ConsoleFtp {
            val target = Connections.resolve(address.host)
            Connections.binder?.requirePermission()
            val ports = listOf(address.port, 2121, 1337).filter { HostNames.isValidPort(it) }.distinct()
            val answers = arrayOfNulls<Boolean>(ports.size)
            val threads = ports.mapIndexed { i, port -> Thread { answers[i] = Connections.isOpen(target, port, 3000) }.apply { start() } }
            // All ports are asked at once. As soon as the first one of the list answers, the others do not matter.
            for (i in ports.indices) {
                threads[i].join()
                operation.throwIfCancelled()
                if (answers[i] == true) return connect(address.copy(port = ports[i]), operation)
            }
            throw UserException(t("No FTP server answers at {0}, ports {1}. Start the FTP payload on the console and check the address.", address.host.trim(), Texts.listOf(ports.map { it.toString() })))
        }

        internal fun isSelf(head: ByteArray): Boolean = head.size >= 4 && (head.i32be(0) == 0x4F153D1D || head.i32be(0) == 0x5414F5EE)
    }
}
