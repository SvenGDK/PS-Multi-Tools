package com.psmultitools.core.cards

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder

/** A PS2 memory card. All paths use "/", "" is the root folder. */
interface MemoryCard {
    /** Name for the page. */
    val name: String

    fun info(operation: Operation = Operation()): CardInfo

    /** Files and folders of a folder in the order of the card. */
    fun list(folder: String, operation: Operation = Operation()): List<CardEntry>

    /** Copies a file from the card to the device. An existing file is replaced. */
    fun extract(entry: CardEntry, folder: StorageFolder, name: String, operation: Operation): StorageFile

    /** Copies files into a folder of the card. Files with the same name are replaced. After an error no file is changed. */
    fun add(files: List<StorageFile>, folder: String, operation: Operation)

    fun createFolder(path: String, operation: Operation)

    /** Deletes a file, or a folder with everything inside. */
    fun delete(entry: CardEntry, operation: Operation)

    /** Deletes everything on the card. */
    fun format(operation: Operation)

    /** Saves the complete card as an image file. Its extension tells for which program, see [ImageCard.wantsEcc]. */
    fun saveImage(folder: StorageFolder, name: String, operation: Operation): StorageFile
}
