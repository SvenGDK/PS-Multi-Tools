package com.psmultitools.core.ps5

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.write
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

/** Release pages in memory: the version and the file of every project. */
internal class TestReleases(private val files: MutableMap<String, Pair<String, ByteArray>>) : ReleaseSource {
    var loads = 0

    /** Fails with this error when the newest version is looked up. */
    var problem: Exception? = null

    /** Ends the next download half way. */
    var breaks = false

    override fun find(repo: String, asset: String, operation: Operation): ReleaseFile? {
        problem?.let { throw it }
        return files[repo]?.let { (version, _) -> ReleaseFile(asset.replace("*", "x"), "https://example.org/$repo", version) }
    }

    override fun load(file: ReleaseFile, folder: StorageFolder, name: String, operation: Operation): StorageFile {
        loads++
        val data = files.getValue(file.url.removePrefix("https://example.org/")).second
        if (breaks) {
            folder.write("$name.part", data.copyOf(data.size / 2)).let { throw IOException("connection lost") }
        }
        return folder.write(name, data)
    }

    companion object {
        fun zip(vararg entries: Pair<String, String>): ByteArray = ByteArrayOutputStream().also { output ->
            ZipOutputStream(output).use { zip ->
                for ((name, text) in entries) {
                    zip.putNextEntry(ZipEntry(name))
                    zip.write(text.toByteArray())
                }
            }
        }.toByteArray()
    }
}
