package com.psmultitools.core.library

import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.readAll
import com.psmultitools.core.io.write
import java.io.IOException

/**
 * Remembers title IDs that only the search in the complete image found. This search takes long and is needed once per file.
 * @param folder A folder of the app.
 */
class FoundIds(private val folder: StorageFolder) {
    private var lines: List<String>? = null

    /** The ID of an unchanged file, or null. */
    @Synchronized
    fun find(file: StorageFile): String? = markOf(file).let { end -> read().firstOrNull { it.endsWith(end) }?.dropLast(end.length) }

    @Synchronized
    fun add(file: StorageFile, id: String) {
        val all = read().filter { !it.endsWith("\t" + placeOf(file)) } + (id + markOf(file))
        folder.write(FILE_NAME, all.joinToString("") { it + "\n" }.toByteArray())
        lines = all
    }

    private fun read(): List<String> = lines ?: (try {
        (folder.find(FILE_NAME) as? StorageFile)?.open()?.use { String(it.readAll(MAX_SIZE), Charsets.UTF_8) }.orEmpty().lines().filter { it.isNotEmpty() }
    } catch (_: IOException) {
        // The search can be repeated.
        emptyList()
    }).also { lines = it }

    private fun markOf(file: StorageFile): String = "\t${file.size}\t${file.modified}\t${placeOf(file)}"

    private fun placeOf(file: StorageFile): String = file.location.replace('\n', ' ').replace('\t', ' ')

    private companion object {
        const val FILE_NAME = "found-ids.txt"
        const val MAX_SIZE = 16 shl 20
    }
}
