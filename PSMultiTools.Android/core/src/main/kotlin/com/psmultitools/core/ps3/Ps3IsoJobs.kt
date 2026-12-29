package com.psmultitools.core.ps3

import com.psmultitools.core.discs.JobOutcome
import com.psmultitools.core.discs.Neighbours
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t

/** What the page for PS3 disc images can do. */
enum class Ps3IsoTask(private val title: String, private val explanation: String, private val button: String) {
    Create(mark("Create"), mark("Builds a disc image from a game folder."), mark("Create ISO")),
    Extract(mark("Extract"), mark("Writes the files of a disc image into a folder."), mark("Extract ISO")),
    Patch(mark("Patch"), mark("Lets a game start on older firmware."), mark("Patch ISO")),
    Split(mark("Split"), mark("Cuts a disc image into parts of 4 GB for FAT32 drives."), mark("Split ISO")),
    Join(mark("Join"), mark("Puts the parts of a disc image or of a large game file together."), mark("Join parts")),
    Decrypt(mark("Decrypt"), mark("Makes an encrypted disc image readable with the key of its disc."), mark("Decrypt ISO")),
    ;

    val label: String get() = t(title)

    val help: String get() = t(explanation)

    /** Text of the button that starts the task. */
    val action: String get() = t(button)
}

/** Creates, extracts, patches, splits, joins and decrypts PS3 disc images, with suggested names, questions and the results in words. */
object Ps3IsoJobs {
    /** The task that fits to a chosen file or folder. */
    fun taskFor(entry: StorageEntry, current: Ps3IsoTask): Ps3IsoTask = when {
        entry is StorageFolder -> Ps3IsoTask.Create
        SplitFiles.isPart(entry.name) -> Ps3IsoTask.Join
        current == Ps3IsoTask.Create || current == Ps3IsoTask.Join -> Ps3IsoTask.Extract
        else -> current
    }

    /** Title, size and picture of a chosen disc image or game folder. Stops when it is no PS3 game. */
    fun readGame(entry: StorageEntry, near: Neighbours = Neighbours.None, operation: Operation? = null): Ps3GameSummary = Ps3GameSummary.read(entry, near, operation)
        ?: throw UserException(if (entry is StorageFolder) t("This folder is not a disc game. Choose the folder that contains PS3_GAME.") else t("This is not a PS3 disc image."))

    /** Suggested name for the image of a game folder. */
    fun imageName(game: Ps3GameSummary): String = Ps3GameFolder.isoName(game.title, game.titleId) + ".iso"

    /** Suggested name of the folder for the files of an image. */
    fun folderName(image: String): String = FileNames.stem(SplitFiles.joinedName(image))

    /** Text to ask before files are written into a folder that is not empty, or null. */
    fun questionBeforeExtracting(folder: StorageFolder): String? =
        if (folder.list().isEmpty()) null else t("{0} already contains files. Files with the same name are replaced.", folder.location)

    /** Text to ask before the parts of an image are written again, or null. [name] is the name of the complete image. */
    fun questionBeforeSplitting(folder: StorageFolder, name: String): String? {
        val first = folder.find("$name.0") as? StorageFile ?: return null
        return t("{0} is already in {1}. The parts will be written again.", first.name, folder.location)
    }

    /** @param split Writes parts of 4 GB for FAT32 drives. */
    fun create(gameFolder: StorageFolder, folder: StorageFolder, name: String, split: Boolean, operation: Operation): JobOutcome {
        val files = Ps3IsoBuilder.create(gameFolder, folder, name, split, operation)
        val text = if (files.size == 1) t("The ISO file was created.") else t(files.size, "The ISO file was created in {0} part.", "The ISO file was created in {0} parts.", files.size)
        return JobOutcome(text, files)
    }

    /**
     * Extracts all files. The result has [JobOutcome.isWarning] for an encrypted image: then offer to decrypt it.
     * @param splitLargeFiles Writes files over 4 GB in parts for FAT32 drives.
     */
    fun extract(image: StorageFile, near: Neighbours, folder: StorageFolder, splitLargeFiles: Boolean, operation: Operation): JobOutcome = Ps3Iso.open(image, near).use { iso ->
        val count = Ps3IsoTools.extract(iso, folder, splitLargeFiles, operation)
        val isEncrypted = iso.isEncrypted == true
        val problem = if (isEncrypted) t("The image is encrypted, so the game files cannot be used until the image is decrypted.") else null
        JobOutcome(Texts.sentences(t(count, "{0} file was extracted.", "{0} files were extracted.", count), problem), listOf(folder), isWarning = isEncrypted)
    }

    /** Changes the image itself. [version] is one of [Ps3IsoTools.patchVersions]. */
    fun patch(image: StorageFile, near: Neighbours, version: String, operation: Operation): JobOutcome = Ps3Iso.open(image, near, writable = true).use { iso ->
        val result = Ps3IsoTools.patch(iso, version, operation)
        for (program in result.programs) operation.log(t("Changed {0}", program))
        val count = result.programs.size
        val text = if (!result.parametersChanged && count == 0) {
            t("Nothing had to be changed. The game already starts on firmware {0}.", version)
        } else {
            Texts.sentences(t("The game asks for firmware {0} now.", version), t(count, "{0} program was changed.", "{0} programs were changed.", count))
        }
        JobOutcome(text, iso.parts)
    }

    fun split(image: StorageFile, folder: StorageFolder, operation: Operation): JobOutcome {
        val parts = SplitFiles.splitIso(image, folder, operation)
        return JobOutcome(t(parts.size, "The ISO file was split into {0} part.", "The ISO file was split into {0} parts.", parts.size), parts)
    }

    fun join(firstPart: StorageFile, near: Neighbours, folder: StorageFolder, name: String, operation: Operation): JobOutcome =
        JobOutcome(t("The parts were joined."), listOf(SplitFiles.join(firstPart, near, folder, name, operation)))

    /** [key] is the text of the key field: 32 hex characters. */
    fun decrypt(image: StorageFile, near: Neighbours, key: String, folder: StorageFolder, name: String, operation: Operation): JobOutcome =
        JobOutcome(t("The ISO file was decrypted."), listOf(Ps3IsoDecryption.decrypt(image, near, key, folder, name, operation)))

    /**
     * Searches the key of an image.
     * @param keyFolder Another folder with key files.
     * @param table The key table (dkeydb.html).
     * @return The key, or null, and a text that says where it was found or what to do without it.
     */
    fun findKey(image: StorageFile, near: Neighbours, keyFolder: StorageFolder? = null, table: StorageFile? = null): Pair<DiscKey?, String> {
        var titleId = ""
        val key = Ps3Iso.open(image, near).use { iso ->
            titleId = iso.readSfo()?.text("TITLE_ID").orEmpty()
            if (iso.isEncrypted == false) null else DiscKeys.find(image, near, titleId, iso.data.size, keyFolder, table)
        }
        return key to if (key != null) t("Found in {0}.", key.source) else t("No key was found for {0}. Enter it, or choose the .dkey file that belongs to this disc.", titleId.ifEmpty { image.name })
    }
}
