package com.psmultitools.core.extract

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.PendingFile
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.quietly
import com.psmultitools.core.io.readFully
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import java.io.EOFException
import java.util.concurrent.Executors
import java.util.concurrent.Future
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException

/** A file in a package. The path has "/" between the folders, for example "sce_sys/param.json". */
data class PackedFile(val path: String, val size: Long)

/** A file that was packed in a way that nobody can read any more. The other files of the package are fine. */
internal class UnreadableFileException : Exception()

/**
 * A file that can be extracted.
 * @property size Its size. It is null when only [open] can tell it.
 * @property place Place in the image. Files are read in this order, because the next bytes of a drive are the fastest ones.
 * @property open Gives its content. It is called in one of the threads that read.
 */
internal class PackedSource(val path: String, val size: Long?, val place: Long, val open: () -> RandomSource)

/**
 * Extracts files. Up to four threads read them, because this means to decrypt and decompress, which takes longer than writing. The calling thread
 * writes everything in the right order. An error ends the extraction at its file, and all files in front of it are complete. One object is for one list of files.
 * @param total Bytes for the progress.
 * @param create Creates the target of a file.
 */
internal class ParallelExtraction(private val operation: Operation, private val total: Long, private val create: (PackedSource) -> PendingFile) {
    /** A file from its first part to its last one. */
    private class OpenFile(val file: PackedSource) {
        private val opened = lazy { file.open() }
        val source: RandomSource by opened
        val size: Long by lazy(LazyThreadSafetyMode.NONE) { file.size ?: source.size }
        var isUnreadable = false

        fun close() {
            if (opened.isInitialized()) quietly { source.close() }
        }
    }

    private class Part(val file: OpenFile, val position: Long, val offset: Int, val count: Int, val isLast: Boolean, var error: Throwable? = null)

    /** The work for one thread: a part of a large file or some small files. */
    private class Group {
        val data = ByteArray(GROUP_SIZE)
        val parts = ArrayList<Part>()
        var result: Future<*>? = null
    }

    /** Bytes that are finished. */
    var done = 0L
        private set

    /** Number of written files. */
    var written = 0
        private set

    /** The file that was written last. */
    var lastFile: StorageFile? = null
        private set

    /** Paths of the files that nobody can read any more. */
    val unreadable = ArrayList<String>()

    @Volatile private var isStopped = false
    private var target: PendingFile? = null

    fun run(files: List<PackedSource>) {
        check(!isStopped)
        val threads = minOf(MOST_THREADS, Runtime.getRuntime().availableProcessors())
        val workers = Executors.newFixedThreadPool(threads) { Thread(it, "Extraction").apply { isDaemon = true } }
        // One group is written while each thread works on one and has the next one waiting.
        val groups = arrayOfNulls<Group>(2 * threads + 1)
        val parts = partsOf(files.sortedBy { it.place }).iterator()
        var next = if (parts.hasNext()) parts.next() else null
        var started = 0L
        var finished = 0L
        try {
            while (true) {
                while (next != null && started - finished < groups.size) {
                    val place = (started % groups.size).toInt()
                    val group = groups[place] ?: Group().also { groups[place] = it }
                    group.parts.clear()
                    var used = 0
                    while (next != null && next.count <= GROUP_SIZE - used && group.parts.size < MOST_PARTS) {
                        group.parts.add(Part(next.file, next.position, used, next.count, next.isLast, next.error))
                        used += next.count
                        next = if (parts.hasNext()) parts.next() else null
                    }
                    group.result = workers.submit { read(group) }
                    started++
                }
                if (finished == started) break
                val group = groups[(finished % groups.size).toInt()]!!
                waitFor(group.result!!)
                operation.throwIfCancelled()
                group.parts.forEach { write(it, group.data) }
                finished++
            }
        } finally {
            // The threads are not interrupted, because this would close the package for the next job, too. They end after the block they are working on.
            isStopped = true
            workers.shutdown()
            quietly { target?.close() }
            quietly { workers.awaitTermination(1, TimeUnit.SECONDS) }
            // After an error some files are still open.
            for (group in groups) group?.parts?.forEach { it.file.close() }
            next?.file?.close()
        }
    }

    /** Large files are cut into parts, which start at a multiple of the part size, like the packed blocks. */
    private fun partsOf(files: List<PackedSource>): Sequence<Part> = sequence {
        for (file in files) {
            val open = OpenFile(file)
            val size = try {
                open.size
            } catch (error: Exception) {
                // The files in front of this one have to be written first.
                yield(Part(open, 0, 0, 0, true, error))
                continue
            }
            var position = 0L
            do {
                val count = minOf(GROUP_SIZE.toLong(), size - position).toInt()
                yield(Part(open, position, 0, count, position + count >= size))
                position += count
            } while (position < size)
        }
    }

    private fun read(group: Group) {
        for (part in group.parts) {
            // The calling thread looks at the same marks before it uses the data.
            if (isStopped || operation.isCancelled) return
            if (part.error != null || part.count == 0) continue
            try {
                part.file.source.readFully(part.position, group.data, part.offset, part.count)
            } catch (error: UnreadableFileException) {
                part.error = error
            } catch (error: Throwable) {
                part.error = error
                return
            }
        }
    }

    private fun waitFor(result: Future<*>) {
        while (true) {
            try {
                result.get(100, TimeUnit.MILLISECONDS)
                return
            } catch (_: TimeoutException) {
                operation.throwIfCancelled()
            }
        }
    }

    private fun write(part: Part, data: ByteArray) {
        val open = part.file
        val error = part.error
        if (error is EOFException) throw UserException(t(mark("LibProsperoPkg", "{0} is not completely in the package."), open.file.path), error)
        if (error != null && error !is UnreadableFileException) throw error
        if (part.position == 0L) operation.report(done, total, t("Extracting {0}", open.file.path))
        if (error != null && !open.isUnreadable) {
            open.isUnreadable = true
            unreadable.add(open.file.path)
            target?.close()
            target = null
        }
        if (!open.isUnreadable) {
            val file = target ?: create(open.file).also { target = it }
            if (part.count > 0) file.target.write(part.position, data, part.offset, part.count)
        }
        done += part.count
        operation.report(done, total)
        if (!part.isLast) return
        open.close()
        if (open.isUnreadable) return
        lastFile = target!!.commit()
        target = null
        written++
    }

    private companion object {
        const val MOST_THREADS = 4
        const val GROUP_SIZE = 1 shl 20

        /** Without a limit a million empty files would be one group. */
        const val MOST_PARTS = 1024
    }
}
