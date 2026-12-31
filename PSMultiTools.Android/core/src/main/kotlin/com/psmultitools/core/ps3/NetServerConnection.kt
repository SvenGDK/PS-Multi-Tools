package com.psmultitools.core.ps3

import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.PendingFile
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.describe
import com.psmultitools.core.io.i64be
import com.psmultitools.core.io.putI32be
import com.psmultitools.core.io.putI64be
import com.psmultitools.core.io.putU16be
import com.psmultitools.core.io.quietly
import com.psmultitools.core.io.readFully
import com.psmultitools.core.io.u16be
import com.psmultitools.core.io.u32be
import com.psmultitools.core.net.ConsoleText
import com.psmultitools.core.text.t
import java.io.BufferedInputStream
import java.io.Closeable
import java.io.EOFException
import java.io.IOException
import java.net.Socket
import java.util.concurrent.CancellationException
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicLong

/** The files behind the paths of the protocol. For any number of threads. */
internal class NetServerFiles(share: NetServerShare) : Closeable {
    val tree = SharedTree(share)

    /** Ends long work, such as reading a large game folder, when the server stops. */
    val work = Operation()

    private class Disc(val key: String, val disc: FolderDisc, val created: Long)

    /** Game folders that were read last. A console opens them several times in a row. */
    private val discs = ArrayDeque<Disc>()

    /**
     * Opens a file, or a folder as disc image. Null when it does not exist.
     * webMAN MOD writes a mark in front of the folders: PS3 games get the disc header of the console, other folders become a plain data disc.
     */
    fun open(path: String): OpenFile? {
        val mark = listOf(GAME_MARK, DATA_MARK).firstOrNull { path.startsWith(it) }
        val names = tree.namesOf(path.substring(mark?.length ?: 0)) ?: return null
        val entry = tree.find(names)
        if (mark == null && entry?.isFolder != true) return openFile(names)
        if (entry == null || !entry.isFolder || names.isEmpty()) return null
        val isGame = if (mark == null) null else mark == GAME_MARK
        val key = "$mark/" + names.joinToString("/").lowercase()
        val now = System.nanoTime()
        synchronized(discs) { discs.firstOrNull { it.key == key && now - it.created < KEEP_TIME } }?.let { return OpenFile(it.disc, entry.modified) }
        val disc = FolderDisc.create(entry.folders, entry.name, isGame, work)
        synchronized(discs) {
            discs.removeAll { it.key == key }
            discs.addFirst(Disc(key, disc, System.nanoTime()))
            while (discs.size > 2) discs.removeLast()
        }
        return OpenFile(disc, entry.modified)
    }

    private fun openFile(names: List<String>): OpenFile? {
        val file = tree.open(names) ?: return null
        val name = names.last()
        // The list of the encrypted areas is at the start of an image, so a later part alone cannot be decrypted.
        val isImage = SplitFiles.joinedName(name).endsWith(".iso", ignoreCase = true) && !SplitFiles.isLaterPart(name)
        if (names.size < 2 || !names[0].equals("PS3ISO", ignoreCase = true) || !isImage) return file
        val key = SharedKeys.find(tree, names) ?: return file
        try {
            return OpenFile(EncryptedDisc.open(file.source, key), file.modified)
        } catch (error: Exception) {
            quietly { file.source.close() }
            throw error
        }
    }

    override fun close() = work.cancel()

    companion object {
        const val GAME_MARK = "/***PS3***"
        const val DATA_MARK = "/***DVD***"
        private const val KEEP_TIME = 60_000_000_000L
    }
}

/** One connection of a console: a file that is read, a folder that is listed and a file that is written. */
internal class NetServerConnection(
    private val socket: Socket,
    val address: String,
    private val files: NetServerFiles,
    private val allowsWriting: Boolean,
    private val log: (String) -> Unit,
    private val sent: AtomicLong,
    private val onEnd: (NetServerConnection) -> Unit,
) : Closeable {
    private val thread = Thread(::run, "Net server client").apply { isDaemon = true }
    private val command = ByteArray(NetIsoProtocol.COMMAND_SIZE)
    private var buffer = ByteArray(1 shl 16)
    private var source: RandomSource? = null
    private var sourcePath = ""
    private var layout: SectorLayout? = null
    private var listed: List<SharedEntry>? = null
    private var listedNames = 0
    private var pending: PendingFile? = null
    private var pendingPath = ""
    private var written = 0L

    /** Time of the last command. */
    @Volatile
    var lastUse = System.nanoTime()
        private set

    fun start() = thread.start()

    override fun close() = quietly { socket.close() }

    fun waitForEnd(until: Long) {
        val left = TimeUnit.NANOSECONDS.toMillis(until - System.nanoTime())
        if (left > 0) thread.join(left)
    }

    private fun run() {
        try {
            val input = BufferedInputStream(socket.getInputStream(), 1 shl 16)
            while (input.readCommand() && input.answer()) lastUse = System.nanoTime()
            // The console has finished properly, so the last written file is complete.
            finishWriting()
        } catch (_: IOException) {
            // The console ends connections at any time.
        } catch (_: CancellationException) {
            // The server stops.
        } catch (error: Exception) {
            log("$address: ${describe(error)}")
        } catch (error: OutOfMemoryError) {
            log("$address: ${describe(error)}")
        } finally {
            quietly { socket.close() }
            closeFile()
            pending?.let { quietly { it.close() } }
            onEnd(this)
        }
    }

    /** False when the console has closed the connection between two commands. */
    private fun BufferedInputStream.readCommand(): Boolean {
        val first = read()
        if (first < 0) return false
        command[0] = first.toByte()
        readFully(command, 1, command.size - 1)
        return true
    }

    private fun BufferedInputStream.readFully(target: ByteArray, offset: Int, count: Int) {
        var done = 0
        while (done < count) done += read(target, offset + done, count - done).also { if (it < 0) throw EOFException() }
    }

    private fun BufferedInputStream.readPath(): String {
        val path = ByteArray(command.u16be(2))
        readFully(path, 0, path.size)
        return ConsoleText.decode(path).trimEnd('\r', '\n', '\u0000').replace('\\', '/')
    }

    /** Runs one command. False for commands that nobody knows: their length is not known, so the connection cannot go on. */
    private fun BufferedInputStream.answer(): Boolean {
        val number = command.u16be(0)
        if (number != NetIsoProtocol.WRITE_FILE) finishWriting()
        when (number) {
            NetIsoProtocol.OPEN_FILE -> openFile(readPath())
            NetIsoProtocol.READ_FILE_CRITICAL -> return readFile(command.u32be(4), command.i64be(8), isCritical = true)
            NetIsoProtocol.READ_FILE -> return readFile(command.u32be(4), command.i64be(8), isCritical = false)
            NetIsoProtocol.READ_CD_2048_CRITICAL -> return readSectors(command.u32be(4), command.u32be(8))
            NetIsoProtocol.OPEN_DIR -> openFolder(readPath())
            NetIsoProtocol.READ_DIR -> sendFolder()
            NetIsoProtocol.READ_DIR_ENTRY -> sendEntry(withTimes = false)
            NetIsoProtocol.READ_DIR_ENTRY_V2 -> sendEntry(withTimes = true)
            NetIsoProtocol.STAT_FILE -> sendStatus(readPath())
            NetIsoProtocol.GET_DIR_SIZE -> sendSize(readPath())
            NetIsoProtocol.CREATE_FILE -> change(readPath()) { createFile(it) }
            NetIsoProtocol.WRITE_FILE -> writeFile(command.u32be(4))
            NetIsoProtocol.DELETE_FILE -> change(readPath()) { names -> files.tree.find(names)?.file?.delete() != null }
            NetIsoProtocol.MKDIR -> change(readPath()) { createFolder(it) }
            NetIsoProtocol.RMDIR -> change(readPath()) { deleteFolder(it) }
            else -> return false
        }
        return true
    }

    /** Runs work on the files of this device. Its errors belong to the user of the device, the console only learns that it did not work. */
    private inline fun <R : Any> attempt(path: String, work: () -> R?): R? = try {
        work()
    } catch (error: CancellationException) {
        throw error
    } catch (error: Exception) {
        log("$address: $path: ${describe(error)}")
        null
    }

    private fun namesOf(path: String): List<String>? = files.tree.namesOf(path).also { if (it == null) log(t("{0}: {1} is outside of the shared folders", address, path)) }

    private fun send(count: Int) {
        socket.getOutputStream().write(buffer, 0, count)
        sent.addAndGet(count.toLong())
    }

    private fun sendNumber(value: Int) {
        buffer.putI32be(0, value)
        send(4)
    }

    private fun need(size: Int) {
        if (buffer.size < size) buffer = ByteArray(maxOf(size, minOf(buffer.size * 2, MOST_AT_ONCE)))
    }

    // --- Reading files ---

    private fun openFile(path: String) {
        closeFile()
        val file = if (path.isEmpty() || path == CLOSE) null else attempt(path) { if (namesOf(path) == null) null else files.open(path) }
        source = file?.source
        sourcePath = path
        if (file != null) log("$address: $path (${ByteSize.format(file.source.size)})")
        buffer.putI64be(0, file?.source?.size ?: -1)
        buffer.putI64be(8, (file?.modified ?: 0) / 1000)
        send(16)
    }

    private fun closeFile() {
        source?.let { quietly { it.close() } }
        source = null
        layout = null
    }

    /**
     * Sends a part of the open file. The critical form has no answer in front of the data, so the only way to report a problem is to end the connection.
     * The other form tells how many bytes follow, which are less at the end of the file.
     */
    private fun readFile(count: Long, position: Long, isCritical: Boolean): Boolean {
        val file = source
        val available = if (file == null || position < 0) -1 else (file.size - position).coerceIn(0, count)
        if (isCritical && available < count) return false
        if (file == null || available < 0 || !isCritical && count > MOST_AT_ONCE) {
            sendNumber(-1)
            return true
        }
        var head = if (isCritical) 0 else 4
        var done = 0L
        do {
            val part = minOf(available - done, BLOCK.toLong()).toInt()
            need(head + part)
            val isRead = attempt(sourcePath) {
                file.readFully(position + done, buffer, head, part)
                true
            }
            if (isRead == null) {
                if (head == 0) return false
                sendNumber(-1)
                return true
            }
            if (head > 0) buffer.putI32be(0, available.toInt())
            send(head + part)
            head = 0
            done += part
        } while (done < available)
        return true
    }

    /** Sends the files of a CD without the checksums that images of CDs contain. */
    private fun readSectors(first: Long, count: Long): Boolean {
        val file = source ?: return false
        if (count * SectorLayout.DATA > MOST_AT_ONCE) return false
        var done = 0
        while (done < count) {
            val part = minOf(count - done, (BLOCK / SectorLayout.DATA).toLong()).toInt()
            need(part * SectorLayout.DATA)
            attempt(sourcePath) {
                val sectors = layout ?: SectorLayout.of(file).also { layout = it }
                sectors.read(file, first + done, part, buffer, 0)
                true
            } ?: return false
            send(part * SectorLayout.DATA)
            done += part
        }
        return true
    }

    // --- Folders ---

    /** Two slashes in the path ask for all files of the folder and of its subfolders at once. */
    private fun openFolder(path: String) {
        listedNames = 0
        listed = attempt(path) {
            namesOf(path)?.let { names ->
                val entries = files.tree.list(names)
                if (entries == null || "//" !in path) entries else entries.flatMap { entry ->
                    if (!entry.isFolder) listOf(entry.named("/${entry.name}"))
                    else files.tree.list(names + entry.name).orEmpty().filter { !it.isFolder }.map { it.named("/${entry.name}/${it.name}") }
                }
            }
        }
        if (listed != null) log("$address: $path")
        sendNumber(if (listed == null) -1 else 0)
    }

    private fun SharedEntry.named(name: String) = SharedEntry(name, file, folders, size, modified)

    /** The whole folder in one answer. The console keeps it in its small memory, so very large folders are cut off. */
    private fun sendFolder() {
        val entries = listed.orEmpty().map { it to it.name.toByteArray() }.filter { it.second.size < MAX_NAME }
        listed = null
        val count = minOf(entries.size, MOST_ENTRIES)
        if (count < entries.size) log(t("{0}: The folder has {1} entries. The console sees only the first {2}.", address, entries.size, count))
        val size = 8 + count * NetIsoProtocol.ENTRY_SIZE
        need(size)
        buffer.fill(0, 0, size)
        buffer.putI64be(0, count.toLong())
        for (i in 0 until count) {
            val (entry, name) = entries[i]
            val start = 8 + i * NetIsoProtocol.ENTRY_SIZE
            buffer.putI64be(start, entry.size)
            buffer.putI64be(start + 8, entry.modified / 1000)
            buffer[start + 16] = if (entry.isFolder) 1 else 0
            name.copyInto(buffer, start + 17)
        }
        send(size)
    }

    /** The next entry of the open folder. Behind the last one the size is -1. */
    private fun sendEntry(withTimes: Boolean) {
        val entry = listed?.getOrNull(listedNames++)
        val name = entry?.name?.toByteArray() ?: ByteArray(0)
        val head = if (withTimes) 35 else 11
        need(head + name.size)
        buffer.fill(0, 0, head)
        buffer.putI64be(0, entry?.size ?: -1)
        if (withTimes && entry != null) for (i in 1..3) buffer.putI64be(i * 8, entry.modified / 1000)
        buffer.putU16be(head - 3, name.size)
        buffer[head - 1] = if (entry?.isFolder == true) 1 else 0
        name.copyInto(buffer, head)
        if (entry == null) listed = null
        send(head + name.size)
    }

    private fun sendStatus(path: String) {
        val entry = attempt(path) { namesOf(path)?.let { files.tree.find(it) } }
        buffer.fill(0, 0, 33)
        buffer.putI64be(0, entry?.size ?: -1)
        if (entry != null) for (i in 1..3) buffer.putI64be(i * 8, entry.modified / 1000)
        buffer[32] = if (entry?.isFolder == true) 1 else 0
        send(33)
    }

    private fun sendSize(path: String) {
        val size = attempt(path) { namesOf(path)?.let { names -> files.tree.find(names)?.let { if (it.isFolder) sizeOf(names) else it.size } } }
        buffer.putI64be(0, size ?: -1)
        send(8)
    }

    /** Size of all files in a folder as the console sees them. Lists can join several folders, and what the first one hides does not count. */
    private fun sizeOf(folder: List<String>): Long {
        files.work.throwIfCancelled()
        return files.tree.list(folder).orEmpty().sumOf { if (it.isFolder) sizeOf(folder + it.name) else it.size }
    }

    // --- Changes ---

    private fun change(path: String, work: (List<String>) -> Boolean) {
        if (!allowsWriting && path != CLOSE) log(t("{0}: {1} stays as it is, because the console may only read", address, path))
        val isDone = if (path == CLOSE) true else allowsWriting && attempt(path) { namesOf(path)?.takeIf { it.isNotEmpty() }?.let(work) } == true
        if (allowsWriting) files.tree.forget()
        sendNumber(if (isDone) 0 else -1)
    }

    /** Names that a drive cannot store are refused, because a changed name would only confuse the console. */
    private fun folderFor(names: List<String>) = if (FileNames.clean(names.last()) == names.last()) files.tree.find(names.dropLast(1))?.folders?.firstOrNull() else null

    private fun createFile(names: List<String>): Boolean {
        if (files.tree.find(names)?.isFolder == true) return false
        written = 0
        pendingPath = "/" + names.joinToString("/")
        pending = folderFor(names)?.create(names.last())
        return pending != null
    }

    private fun createFolder(names: List<String>): Boolean {
        if (files.tree.find(names) != null) return false
        return folderFor(names)?.folder(names.last()) != null
    }

    private fun deleteFolder(names: List<String>): Boolean {
        // The folders of the lists belong to the user, also when they are empty.
        val folder = files.tree.find(names)?.folders?.singleOrNull()?.takeIf { names.size > 1 || !files.tree.isList(names[0]) } ?: return false
        if (folder.list().isNotEmpty()) return false
        folder.delete()
        return true
    }

    private fun BufferedInputStream.writeFile(count: Long) {
        var left = count
        var isDone = pending != null
        while (left > 0) {
            val part = minOf(left, BLOCK.toLong()).toInt()
            need(part)
            readFully(buffer, 0, part)
            val file = pending
            if (file != null && isDone) {
                isDone = attempt(pendingPath) {
                    file.target.write(written, buffer, 0, part)
                    true
                } ?: false
                written += part
            }
            left -= part
        }
        sendNumber(if (isDone) count.toInt() else -1)
    }

    /** Gives the written file its final name. */
    private fun finishWriting() {
        val file = pending ?: return
        pending = null
        attempt(pendingPath) { file.use { it.commit() } }
        files.tree.forget()
    }

    private companion object {
        /** Not a file, but the request to close the open one. */
        const val CLOSE = "/CLOSEFILE"
        const val BLOCK = 1 shl 20

        /** The largest piece of a file in one answer. The original server has the same limit. */
        const val MOST_AT_ONCE = 4 shl 20
        const val MOST_ENTRIES = 4096
        const val MAX_NAME = 512
    }
}
