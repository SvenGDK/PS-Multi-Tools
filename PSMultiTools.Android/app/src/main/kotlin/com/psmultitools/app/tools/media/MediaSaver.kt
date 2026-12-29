package com.psmultitools.app.tools.media

import com.psmultitools.app.AppHost
import com.psmultitools.app.storage.FileActions
import com.psmultitools.app.storage.TemporaryFiles
import com.psmultitools.core.imaging.DdsImage
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.FolderWriter
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.RandomTarget
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.copyTo
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.write
import com.psmultitools.core.sound.SoundConverter
import java.io.File

/** Names that are free below a folder. This reads each folder once, because that can take long on Android. */
internal class FreePlaces(root: StorageFolder) {
    private val writer = FolderWriter(root)
    private val names = HashMap<String, FreeNames>()

    /** The folder for a relative path, and a name in it that no file has. */
    fun of(path: String): Pair<StorageFolder, String> {
        val parent = path.substringBeforeLast('/', "")
        val folder = writer.folder(parent)
        return folder to names.getOrPut(parent) { FreeNames(folder) }.next(FileNames.clean(path.substringAfterLast('/')))
    }
}

/** Writes files of a [MediaBrowser] into folders of the user. Existing files stay as they are. */
internal object MediaSaver {
    /**
     * Saves a file.
     * @param path Place below the folder.
     * @param toPng Textures become PNG pictures.
     * @param toWave AT9 sounds become WAV sounds.
     */
    fun save(item: MediaItem, path: String, places: FreePlaces, toPng: Boolean, toWave: Boolean, operation: Operation): StorageFile {
        val stem = path.dropLast(item.extension.length)
        if (item.isTexture && toPng) {
            val (folder, name) = places.of("$stem.png")
            val picture = item.open().use { DdsImage.decode(it.readUpTo(0, MAX_TEXTURE)) }
            operation.throwIfCancelled()
            return folder.write(name, picture.toPng())
        }
        if (item.isAtrac9 && toWave) {
            val (folder, name) = places.of("$stem.wav")
            return SoundConverter.toWave(item.file ?: ItemFile(item), folder, operation, name = name)
        }
        val (folder, name) = places.of(path)
        return item.open().use { source -> folder.write(name) { output -> source.copyTo(output, operation) } }
    }

    /** Copies for other apps, in formats that they know. The app deletes them at its next start. */
    fun copyForShare(items: List<MediaItem>, operation: Operation): List<StorageFile> {
        val places = FreePlaces(DiskFolder(File(TemporaryFiles.folder(AppHost.context), "shared/${System.nanoTime().toString(36)}").apply { mkdirs() }))
        return items.mapIndexed { index, item ->
            val file = item.file
            if (file != null && !item.isTexture && !item.isAtrac9 && FileActions.canShare(file)) file else save(item, item.name, places, toPng = true, toWave = true, operation.part(index.toDouble() / items.size, (index + 1.0) / items.size))
        }
    }

    /** Enough for the largest texture that the app decodes. Smaller versions of it follow behind. */
    private const val MAX_TEXTURE = (128 shl 20) + 256
}

/** A part of another file for functions that expect a file. */
private class ItemFile(private val item: MediaItem) : StorageFile {
    override val name: String get() = item.name
    override val size: Long get() = item.size
    override val modified: Long get() = 0
    override val location: String get() = item.path

    override fun open(): RandomSource = item.open()

    override fun edit(): RandomTarget = throw UnsupportedOperationException()

    override fun replace(data: ByteArray) = throw UnsupportedOperationException()

    override fun rename(name: String): StorageEntry = throw UnsupportedOperationException()

    override fun delete() = throw UnsupportedOperationException()
}
