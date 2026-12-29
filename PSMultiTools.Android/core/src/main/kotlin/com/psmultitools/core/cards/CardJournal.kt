package com.psmultitools.core.cards

import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.RandomTarget
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.TargetStream
import com.psmultitools.core.io.asInputStream
import com.psmultitools.core.io.hasAt
import com.psmultitools.core.io.i32le
import com.psmultitools.core.io.i64le
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.putI64le
import com.psmultitools.core.io.quietly
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.sha256
import com.psmultitools.core.io.toHex
import java.io.BufferedInputStream
import java.io.Closeable
import java.io.DataInputStream
import java.util.concurrent.ConcurrentHashMap

/**
 * Makes a change of a card image complete or not at all. A chosen file cannot be replaced by a complete new one on Android, so the changed pages are
 * written into it. Before that they are saved in a private folder of the app. When the app ends in the middle, [finish] writes them again.
 *
 *     header   24 bytes  "PSMTCARD", size of the image (8), size of a page (4), number of pages (4)
 *     pages              number (4), old content, new content
 *
 * @param location Place of the image in words. Two images can have the same one, because other apps only tell the name of a file.
 */
internal class CardJournal(private val folder: StorageFolder, location: String) {
    private val place = sha256(location.toByteArray()).toHex(0, 8)

    init {
        // Files that were not complete when the app ended. At the first use in a run of the app nothing else can need them.
        if (cleaned.add(folder.location)) for (entry in folder.list()) if (entry.name.endsWith(".part")) quietly { entry.delete() }
    }

    /**
     * New content for pages of an image. It gets there with [commit].
     * @param pageCount Number of pages of the image.
     */
    inner class Change(private val image: RandomTarget, private val stride: Int, pageCount: Int) : Closeable {
        private val file = folder.create("${System.currentTimeMillis()}-${System.nanoTime().toString(36)}-$place$EXTENSION")
        private val output = TargetStream(file.target, HEADER_SIZE.toLong())
        private val record = ByteArray(recordSize(stride))
        private val numbers = IntArray(pageCount) { -1 }
        private var count = 0

        private fun positionOf(page: Int): Long = HEADER_SIZE + numbers[page].toLong() * record.size

        /** Saves the new content of a page. When the same page comes again, the last content counts. */
        fun put(page: Int, old: ByteArray, new: ByteArray) {
            if (numbers[page] < 0) numbers[page] = count++
            if (output.position != positionOf(page)) output.seek(positionOf(page))
            record.putI32le(0, page)
            old.copyInto(record, 4)
            new.copyInto(record, 4 + stride)
            output.write(record)
        }

        /** The saved content of a page, null when there is none. */
        fun read(page: Int): ByteArray? {
            if (numbers[page] < 0) return null
            output.flush()
            return file.target.readAt(positionOf(page) + 4 + stride, stride)
        }

        /** Writes all pages into the image. */
        fun commit() {
            if (count == 0) return
            val header = ByteArray(HEADER_SIZE)
            MAGIC.toByteArray().copyInto(header)
            header.putI64le(8, image.size)
            header.putI32le(16, stride)
            header.putI32le(20, count)
            output.seek(0)
            output.write(header)
            output.flush()
            val saved = file.commit()
            saved.open().use { Saved(it, image.size, stride, count).writeTo(image) }
            quietly { saved.delete() }
        }

        override fun close() = file.close()
    }

    /** Completes a change that was interrupted while it was written into the image. */
    fun finish(image: StorageFile) {
        val saved = folder.list().filter { it.name.endsWith(EXTENSION) }.sortedByDescending { it.name }
        saved.forEachIndexed { i, entry -> if (i >= MOST_SAVED || entry !is StorageFile || isDone(entry, image)) quietly { entry.delete() } }
    }

    /** @return True when the saved change is not needed any more. */
    private fun isDone(file: StorageFile, image: StorageFile): Boolean = file.open().use { source ->
        val saved = open(source) ?: return true
        when (image.open().use { saved.stateOf(it) }) {
            State.Other -> false
            // Nothing was written yet. The card is as before the change and stays so. In a copy of the image nothing has to be done.
            State.Before -> place in file.name
            State.Begun -> {
                image.edit().use { saved.writeTo(it) }
                true
            }
            State.Complete -> true
        }
    }

    /** What an image has to do with a saved change. */
    private enum class State { Other, Before, Begun, Complete }

    /** The pages of a complete file. */
    private class Saved(private val source: RandomSource, private val imageSize: Long, private val stride: Int, private val count: Int) {
        private inline fun forEach(action: (page: Int, record: ByteArray) -> Unit) {
            val input = DataInputStream(BufferedInputStream(source.asInputStream(HEADER_SIZE.toLong()), 1 shl 18))
            val record = ByteArray(recordSize(stride))
            repeat(count) {
                input.readFully(record)
                action(record.i32le(0), record)
            }
        }

        fun writeTo(image: RandomTarget) {
            val writer = PageWriter(image, stride)
            forEach { page, record -> System.arraycopy(record, 4 + stride, writer.buffer, writer.next(page), stride) }
            writer.flush()
        }

        fun stateOf(image: RandomSource): State {
            if (image.size != imageSize) return State.Other
            var isBegun = false
            var isComplete = true
            forEach { number, record ->
                val page = image.readUpTo(number.toLong() * stride, stride)
                if (page.size < stride) return State.Other
                // The app can end in the middle of a page. Then its first part is new and the rest is old.
                val new = page.sameAs(record, 4 + stride, 0)
                if (new < stride) isComplete = false
                if (page.sameAs(record, 4, 0) < stride) {
                    if (page.sameAs(record, 4, new) < stride) return State.Other
                    isBegun = true
                }
            }
            return if (!isBegun) State.Before else if (isComplete) State.Complete else State.Begun
        }

        /** Compares from a position on and returns the position of the first difference. */
        private fun ByteArray.sameAs(other: ByteArray, offset: Int, from: Int): Int {
            var i = from
            while (i < size && this[i] == other[offset + i]) i++
            return i
        }
    }

    private companion object {
        const val MAGIC = "PSMTCARD"
        const val EXTENSION = ".card"
        const val HEADER_SIZE = 24

        /** Saved changes for images that never came back. */
        const val MOST_SAVED = 10

        /** Folders that were looked through since the app was started. */
        val cleaned: MutableSet<String> = ConcurrentHashMap.newKeySet()

        fun recordSize(stride: Int): Int = 4 + 2 * stride

        /** Null for damaged files. */
        fun open(source: RandomSource): Saved? {
            val header = source.readUpTo(0, HEADER_SIZE)
            if (header.size < HEADER_SIZE || !header.hasAt(0, MAGIC)) return null
            val stride = header.i32le(16)
            val count = header.i32le(20)
            if (stride !in CardImage.PAGE_SIZE..CardImage.PAGE_SIZE + CardEcc.SIZE || source.size != HEADER_SIZE + count.toLong() * recordSize(stride)) return null
            return Saved(source, header.i64le(8), stride, count)
        }
    }
}
