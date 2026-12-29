package com.psmultitools.core.discs

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder

/** Finds many entries below a folder by their paths. Every folder is only listed once, because that is slow on USB drives. */
class FolderIndex(private val root: StorageFolder, private val operation: Operation? = null) {
    private val folders = HashMap<List<String>, Content>()

    /** The entry at a path, in upper or lower case letters. Null when it does not exist. */
    fun find(path: List<String>): StorageEntry? = if (path.isEmpty()) root else content(path.dropLast(1)).find(path.last())

    /** Content of a folder, empty when it does not exist. */
    fun list(path: List<String>): List<StorageEntry> = content(path).entries

    /** Those of the paths, written with "/", at which there is a file already. */
    fun existing(paths: List<String>): List<String> = paths.filter { find(it.split('/')) is StorageFile }

    private fun content(path: List<String>): Content = folders[path] ?: run {
        operation?.throwIfCancelled()
        Content((find(path) as? StorageFolder)?.list().orEmpty()).also { folders[path] = it }
    }

    private class Content(val entries: List<StorageEntry>) {
        private val byName = entries.associateBy { it.name }
        private val byLetters = entries.associateBy { it.name.lowercase() }

        fun find(name: String): StorageEntry? = byName[name] ?: byLetters[name.lowercase()]
    }
}
