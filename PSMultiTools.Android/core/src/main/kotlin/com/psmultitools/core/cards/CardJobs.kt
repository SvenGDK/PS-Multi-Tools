package com.psmultitools.core.cards

import com.psmultitools.core.Outcome
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.Counts
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t

/** Programs that a new card image can be made for. The PS3 accepts only 8 MB. */
enum class CardKind(private val text: String, val extension: String, val sizes: List<Int>) {
    Pcsx2(mark("PCSX2 (.ps2)"), ".ps2", listOf(8, 16, 32, 64)),
    Ps3(mark("PS2 games on the PS3 (.vm2)"), ".vm2", listOf(8)),
    OpenPs2Loader(mark("Open PS2 Loader (.bin)"), ".bin", listOf(8, 16, 32, 64));

    val label: String get() = t(text)

    companion object {
        /** Name of a size in megabytes. */
        fun sizeLabel(megabytes: Int): String = when (megabytes) {
            8 -> t("8 MB, works with all games")
            16 -> t("16 MB")
            32 -> t("32 MB")
            64 -> t("64 MB")
            else -> ByteSize.format(megabytes.toLong() shl 20)
        }
    }
}

/**
 * An open folder of a memory card with the values of the card.
 * @property entries Folders first, then sorted by name.
 */
class CardFolder(val info: CardInfo, val path: String, val entries: List<CardEntry>) {
    /** Size, free space and technical values of the card. */
    val facts: List<String>
        get() = listOf(
            t("Size: {0}", ByteSize.format(info.size)), t("Free: {0}", ByteSize.format(info.free)), t("Page: {0}", Counts.bytes(info.pageSize.toLong())),
            t("Block: {0}", t(info.pagesPerBlock, "{0} page", "{0} pages", info.pagesPerBlock)), t("ECC: {0}", if (info.hasEcc) t("yes") else t("no")),
        )

    /** Error text for the name of a new folder, or null. */
    fun problem(name: String): String? = CardPath.problem(name) ?: if (find(listOf(name)).isEmpty()) null else t("This name already exists.")

    /** The names of a list that are already in this folder. */
    fun find(names: List<String>): List<String> = names.mapTo(HashSet()) { it.uppercase() }.let { wanted -> entries.map { it.name }.filter { it.uppercase() in wanted } }
}

/** What the page for memory cards does, with its texts. */
object CardJobs {
    /** Extensions of card images. */
    val extensions = listOf(".ps2", ".vm2", ".bin", ".mc2", ".mcd", ".vmc")

    /** Reads the card and a folder. A folder that is gone leads to the root. */
    fun read(card: MemoryCard, folder: String, operation: Operation = Operation()): CardFolder {
        val info = card.info(operation)
        val path = CardPath.clean(folder)
        return try {
            CardFolder(info, path, sorted(card.list(path, operation)))
        } catch (error: UserException) {
            if (path.isEmpty()) throw error
            CardFolder(info, "", sorted(card.list("", operation)))
        }
    }

    private fun sorted(entries: List<CardEntry>): List<CardEntry> = entries.sortedWith(compareBy({ !it.isFolder }, { it.name.uppercase() }))

    /** Checks names and space before files are added. Fails with a text for the user. */
    fun check(sources: List<StorageEntry>, info: CardInfo) {
        for (source in sources) CardPath.problem(source.name)?.let { throw UserException(t("{0} cannot be stored on a memory card. {1}", source.name, it)) }
        val needed = CardTransfer.spaceFor(sources)
        if (needed > info.free) throw UserException(t("The files need {0}, but the memory card only has {1} free.", ByteSize.format(needed), ByteSize.format(info.free)))
    }

    fun add(card: MemoryCard, sources: List<StorageEntry>, folder: String, operation: Operation): Outcome {
        check(sources, card.info(operation))
        val count = CardTransfer.add(card, sources, folder, operation)
        return Outcome(t(count, "{0} file was added to the memory card.", "{0} files were added to the memory card.", count))
    }

    /** The names of entries that exist in a folder of the device already. */
    fun existing(entries: List<CardEntry>, folder: StorageFolder): List<String> = entries.map { it.name }.filter { folder.find(FileNames.clean(it)) != null }

    fun extract(card: MemoryCard, entries: List<CardEntry>, folder: StorageFolder, operation: Operation): Outcome {
        val count = CardTransfer.extract(card, entries, folder, operation)
        val single = entries.singleOrNull()?.let { folder.find(FileNames.clean(it.name)) }
        return Outcome(t(count, "{0} file was extracted.", "{0} files were extracted.", count), files = listOf(single ?: folder))
    }

    /**
     * Question before files are replaced.
     * @param folder Place on the device, null for the open folder of the memory card.
     */
    fun replaceQuestion(names: List<String>, folder: String?): String = Texts.sentences(
        when {
            names.size == 1 -> if (folder == null) t("{0} is already in this folder.", names[0]) else t("{0} is already in {1}.", names[0], folder)
            folder == null -> t(names.size, "{0} of these names is already in this folder.", "{0} of these names are already in this folder.", names.size)
            else -> t(names.size, "{0} of these names is already in {1}.", "{0} of these names are already in {1}.", names.size, folder)
        },
        t("Files with the same name are replaced."),
    )

    /** @param name Name of the new folder, see [CardFolder.problem]. */
    fun createFolder(card: MemoryCard, folder: String, name: String, operation: Operation): Outcome {
        card.createFolder(CardPath.join(CardPath.clean(folder), name), operation)
        return Outcome(t("The folder {0} was created.", name))
    }

    /** Question before entries are deleted. */
    fun deleteQuestion(entries: List<CardEntry>): String {
        val single = entries.singleOrNull()
        val text = when {
            single == null -> t(
                entries.size, "{0} entry will be deleted from the memory card. Folders are deleted with everything in them.",
                "{0} entries will be deleted from the memory card. Folders are deleted with everything in them.", entries.size,
            )
            single.isFolder -> t("The folder {0} and all files inside will be deleted from the memory card.", single.name)
            else -> t("{0} will be deleted from the memory card.", single.name)
        }
        return Texts.sentences(text, t("This cannot be undone."))
    }

    fun delete(card: MemoryCard, entries: List<CardEntry>, operation: Operation): Outcome {
        entries.forEachIndexed { i, entry ->
            operation.report(i.toLong(), entries.size.toLong(), t("Deleting {0}", entry.name))
            card.delete(entry, operation)
        }
        val single = entries.singleOrNull()
        return Outcome(if (single != null) t("{0} was deleted.", single.name) else t(entries.size, "{0} entry was deleted.", "{0} entries were deleted.", entries.size))
    }

    /** Question before a card is formatted. */
    fun formatQuestion(card: MemoryCard): String =
        Texts.sentences(t("Everything on the memory card ({0}) will be deleted, including all saved games.", card.name), t("This cannot be undone."))

    fun format(card: MemoryCard, operation: Operation): Outcome {
        operation.begin(t("Formatting the memory card"))
        card.format(operation)
        return Outcome(t("The memory card was formatted."))
    }

    /** @param name Name of the new image. Its extension tells for which program, see [ImageCard.wantsEcc]. */
    fun saveImage(card: MemoryCard, folder: StorageFolder, name: String, operation: Operation): Outcome {
        val saved = card.saveImage(folder, name, operation)
        return Outcome(t("{0} was saved.", saved.name), files = listOf(saved))
    }
}
