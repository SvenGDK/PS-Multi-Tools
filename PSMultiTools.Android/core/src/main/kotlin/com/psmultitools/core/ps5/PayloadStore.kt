package com.psmultitools.core.ps5

import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.FolderWriter
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.TargetStream
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.asInputStream
import com.psmultitools.core.io.describe
import com.psmultitools.core.io.i32be
import com.psmultitools.core.io.quietly
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.walk
import com.psmultitools.core.text.t
import java.io.BufferedInputStream
import java.io.EOFException
import java.io.FilterInputStream
import java.io.IOException
import java.io.InputStream
import java.util.zip.ZipException
import java.util.zip.ZipInputStream

/** A file on the release page of a project. The SHA-256 value is null when the page does not tell it. */
data class ReleaseFile(val name: String, val url: String, val version: String, val sha256: String? = null)

/** Finds and loads files of release pages. The app uses GitHub, the tests have their own pages. */
interface ReleaseSource {
    /**
     * The newest release that contains a matching file, null when there is none.
     * @param repo "owner/name" on GitHub.
     * @param asset Name of the file. * stands for any text.
     */
    fun find(repo: String, asset: String, operation: Operation): ReleaseFile?

    /** Loads a file into a folder and checks it. An interrupted download is continued the next time. */
    fun load(file: ReleaseFile, folder: StorageFolder, name: String, operation: Operation): StorageFile
}

/**
 * Loads payloads from the release page of their project and keeps the newest version, so it also works without internet later.
 * @param root Folder for the files. They can be loaded again, so it can be a cache.
 */
class PayloadStore(private val root: StorageFolder, private val source: ReleaseSource) {
    /**
     * The newest version of a file. Without internet, or when the project has moved, the version that was loaded last is used.
     * @param asset Name of the file in the release. * stands for any text. From an archive the payload inside is taken.
     */
    fun get(repo: String, asset: String, operation: Operation): StorageFile {
        operation.begin(t("Looking for the newest version of {0}", repo))
        val release = try {
            source.find(repo, asset, operation)
        } catch (error: IOException) {
            operation.throwIfCancelled()
            noteFailure(repo, error, operation)
        } catch (error: UserException) {
            noteFailure(repo, error, operation)
        }
        // A release can have several payloads, so each of them has a folder of its own.
        val folder = root.folder(FileNames.clean("${repo.replace('/', ' ')} ${FileNames.stem(asset).replace("*", "")}"))
        if (release == null) return earlier(folder, repo, asset, operation)

        val version = FileNames.clean(release.version, "newest")
        (folder.find(version) as? StorageFolder)?.let { findPayload(it, asset, operation) }?.let { return it }
        operation.log(t("Downloading {0} {1} from {2}", release.name, release.version, repo))
        // An interrupted download stays in this folder and is continued the next time.
        val work = folder.folder(version + UNFINISHED)
        val file = source.load(release, work, FileNames.clean(release.name), operation)
        if (isArchive(file)) {
            extract(file, work, operation)
            file.delete()
        }
        if (findPayload(work, asset, operation) == null) throw UserException(t("{0} contains no payload.", release.name))
        folder.find(version)?.delete()
        val complete = work.rename(version) as StorageFolder
        // Older versions are not needed any more. Some have more than 300 MB.
        folder.list().filter { it is StorageFolder && it.name != complete.name }.forEach { quietly { it.delete() } }
        return findPayload(complete, asset, operation) ?: throw UserException(t("{0} contains no payload.", release.name))
    }

    private fun noteFailure(repo: String, error: Exception, operation: Operation): ReleaseFile? {
        operation.log(t("The newest version of {0} could not be looked up. {1}", repo, describe(error)))
        return null
    }

    private fun earlier(folder: StorageFolder, repo: String, asset: String, operation: Operation): StorageFile {
        for (known in folder.list().filterIsInstance<StorageFolder>().filterNot { it.name.endsWith(UNFINISHED) }.sortedByDescending { it.modified }) {
            val file = findPayload(known, asset, operation) ?: continue
            operation.log(t("Version {0} from an earlier download is used.", known.name))
            return file
        }
        throw UserException(t("{0} could not be downloaded from {1} on GitHub. Check the internet connection.", asset, repo))
    }

    /** The file whose name fits best to the wanted one. Null when the folder has none. */
    private fun findPayload(folder: StorageFolder, asset: String, operation: Operation): StorageFile? {
        val words = FileNames.stem(asset).split(' ', '-', '_', '.', '*').filter { it.isNotEmpty() }
        fun wordsIn(path: String) = words.count { path.substringAfterLast('/').contains(it, ignoreCase = true) }
        return folder.walk(operation).filter { (_, entry) -> entry is StorageFile && isWanted(entry.name) }
            .sortedWith(compareByDescending<Pair<String, Any>> { wordsIn(it.first) }.thenBy { it.first.length }.thenBy { it.first.lowercase() })
            .firstOrNull()?.second as? StorageFile
    }

    private fun isWanted(name: String): Boolean = PayloadFiles.isPayload(name) || FileNames.extension(name) == ".dat"

    private fun isArchive(file: StorageFile): Boolean = file.open().use { it.readUpTo(0, 4) }.let { it.size == 4 && it.i32be(0) == 0x504B0304 }

    /** Takes the payloads and data files out of a ZIP archive. */
    private fun extract(file: StorageFile, target: StorageFolder, operation: Operation) {
        operation.begin(t("Unpacking {0}", file.name))
        val writer = FolderWriter(target)
        try {
            file.open().use { source ->
                val counter = CountingStream(source.asInputStream())
                ZipInputStream(BufferedInputStream(counter, BLOCK)).use { zip ->
                    val buffer = ByteArray(BLOCK)
                    while (true) {
                        operation.throwIfCancelled()
                        val entry = zip.nextEntry ?: break
                        if (entry.isDirectory || !isWanted(entry.name)) continue
                        writer.create(entry.name).use { pending ->
                            TargetStream(pending.target).use { output ->
                                while (true) {
                                    operation.throwIfCancelled()
                                    val read = zip.read(buffer)
                                    if (read < 0) break
                                    output.write(buffer, 0, read)
                                    operation.report(counter.count, source.size)
                                }
                            }
                            pending.commit()
                        }
                    }
                }
            }
        } catch (error: Exception) {
            // Java reports names in an unknown character set as an IllegalArgumentException.
            if (error !is ZipException && error !is EOFException && error !is IllegalArgumentException) throw error
            throw UserException(t("{0} is not a readable archive.", file.name), error)
        }
    }

    private class CountingStream(input: InputStream) : FilterInputStream(input) {
        var count = 0L
            private set

        override fun read(): Int = super.read().also { if (it >= 0) count++ }

        override fun read(buffer: ByteArray, offset: Int, length: Int): Int = super.read(buffer, offset, length).also { if (it > 0) count += it }
    }

    private companion object {
        /** End of the name of a folder whose files are not complete yet. */
        const val UNFINISHED = ".new"
        const val BLOCK = 1 shl 18
    }
}
