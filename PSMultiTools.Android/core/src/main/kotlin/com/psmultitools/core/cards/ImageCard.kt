package com.psmultitools.core.cards

import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.requireSpace
import com.psmultitools.core.io.write
import com.psmultitools.core.text.t
import java.time.LocalDateTime
import java.time.ZoneOffset

/** A memory card in an image file. Every change is written to the file at once. The file is only open while a function runs. */
class ImageCard private constructor(val file: StorageFile, folder: StorageFolder) : MemoryCard {
    private val journal = CardJournal(folder, file.location)

    /** The console and the adaptor store the time in UTC. Tests use a fixed time. */
    internal var now: () -> LocalDateTime = { LocalDateTime.now(ZoneOffset.UTC) }

    override val name: String get() = file.name

    override fun info(operation: Operation): CardInfo = read { CardInfo(it.size, it.freeSpace, CardImage.PAGE_SIZE, CardImage.PAGES_PER_BLOCK, it.hasEcc) }

    override fun list(folder: String, operation: Operation): List<CardEntry> = read { it.list(folder) }

    override fun extract(entry: CardEntry, folder: StorageFolder, name: String, operation: Operation): StorageFile {
        val file = read { image -> folder.write(name) { image.readFile(entry.path, it, operation) } }
        entry.modified?.let { file.setModified(it.toInstant(ZoneOffset.UTC).toEpochMilli()) }
        return file
    }

    override fun add(files: List<StorageFile>, folder: String, operation: Operation) = change { image ->
        files.forEachIndexed { i, source ->
            operation.report(i.toLong(), files.size.toLong(), t("Adding {0}", source.name))
            source.open().use { content ->
                if (content.size > image.size) throw UserException(t("{0} is larger than the memory card.", source.name))
                image.writeFile(CardPath.join(CardPath.clean(folder), source.name), content, now(), operation)
            }
        }
    }

    override fun createFolder(path: String, operation: Operation) = change { it.createFolder(path, now()) }

    override fun delete(entry: CardEntry, operation: Operation) = change { it.delete(entry.path) }

    override fun format(operation: Operation) {
        operation.throwIfCancelled()
        journal.finish(file)
        file.edit().use { target ->
            val old = CardImage.open(target, name)
            val new = NewCard((old.size shr 20).toInt(), old.hasEcc, now())
            journal.Change(target, new.stride, new.pageCount).use { change ->
                for (page in new.usedPages) change.put(page, target.readAt(page.toLong() * new.stride, new.stride), new.page(page))
                change.commit()
            }
            // With these pages the card is empty. The rest is only erased, so an interruption from here on does no harm.
            val used = new.usedPages.toHashSet()
            val writer = PageWriter(target, new.stride)
            for (page in 0 until new.pageCount) if (page !in used) writer.next(page).let { writer.buffer.fill(CardImage.ERASED, it, it + new.stride) }
            writer.flush()
            if (target.size > new.size) target.truncate(new.size)
        }
    }

    override fun saveImage(folder: StorageFolder, name: String, operation: Operation): StorageFile = read { image ->
        val withEcc = wantsEcc(name) ?: image.hasEcc
        folder.requireSpace(image.imageSize(withEcc))
        folder.write(name) { image.writeImage(it, withEcc, operation) }
    }

    private fun <R> read(action: (CardImage) -> R): R {
        journal.finish(file)
        return file.open().use { action(CardImage.open(it, name)) }
    }

    /** Changes the image. After an error it is as before. */
    private fun change(action: (CardImage) -> Unit) {
        journal.finish(file)
        file.edit().use { target ->
            val image = CardImage.open(target, name)
            journal.Change(target, image.stride, image.pageCount).use { change ->
                image.begin(change)
                action(image)
                image.commit()
            }
        }
    }

    companion object {
        /**
         * Opens an image. Fails when the file is something else.
         * @param changes A private folder of the app. Each change is saved there until it is complete in the image. When the app ends in the middle of
         * a change, the next use of the card completes it.
         */
        fun open(file: StorageFile, changes: StorageFolder): ImageCard = ImageCard(file, changes).also { card -> card.read {} }

        /**
         * Creates a formatted card. An existing file is replaced.
         * @param name Name with the extension of the program that will use the card, see [wantsEcc].
         * @param megabytes 8, 16, 32 or 64. Games are only made for 8 MB.
         */
        fun create(folder: StorageFolder, name: String, megabytes: Int, changes: StorageFolder, operation: Operation): ImageCard {
            val card = NewCard(megabytes, wantsEcc(name) != false, LocalDateTime.now(ZoneOffset.UTC))
            folder.requireSpace(card.size)
            return ImageCard(folder.write(name) { card.writeTo(it, operation) }, changes)
        }

        /**
         * Error correction data belongs into the files of PCSX2 (.ps2) and the PS3 (.vm2), but not into those of Open PS2 Loader (.bin).
         * Other names tell nothing.
         */
        fun wantsEcc(name: String): Boolean? = when (FileNames.extension(name)) {
            ".ps2", ".vm2" -> true
            ".bin" -> false
            else -> null
        }
    }
}
