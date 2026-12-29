// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.builder

import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.readAll
import com.psmultitools.core.io.readUpTo

/**
 * A file for a package. The build reads the content when it needs it, so a large file is never in memory.
 * @property path Its path in the package, with "/".
 * @property isModule An executable module, which is never packed.
 * @property open Opens the content. The threads that pack the files call it.
 */
internal class SourceFile(val path: String, val size: Long, val isModule: Boolean = false, val open: () -> RandomSource) {
    constructor(path: String, data: ByteArray, isModule: Boolean = false) : this(path, data.size.toLong(), isModule, { MemorySource(data) })
    constructor(path: String, file: StorageFile) : this(path, file.size, false, file::open)

    fun read(): ByteArray = open().use { it.readAll() }

    /** Reads the first bytes, fewer when the file is shorter. */
    fun readStart(count: Int): ByteArray = if (size == 0L) ByteArray(0) else open().use { it.readUpTo(0, count) }

    /** The same file as a module or as another file. */
    fun asModule(isModule: Boolean) = if (isModule == this.isModule) this else SourceFile(path, size, isModule, open)
}

/**
 * The files a package is made of. Files can get another content or be left out. The folder itself is never changed.
 * @property folders All folders, also the ones without files.
 */
internal class SourceTree(val folders: List<String>, val files: List<SourceFile>) {
    /** The file with a path in upper or lower case, null when there is none. */
    fun find(path: String): SourceFile? = files.firstOrNull { it.path.equals(path, ignoreCase = true) }

    /** The same files without a folder. */
    fun without(folder: String) = SourceTree(folders.filterNot { isIn(it, folder) }, files.filterNot { isIn(it.path, folder) })

    /** Changes files. The function gets every file and returns the one that takes its place, or null to leave it out. */
    fun change(change: (SourceFile) -> SourceFile?) = SourceTree(folders, files.mapNotNull(change))

    /** The same files with one more. A file with the same path is replaced. */
    fun with(file: SourceFile) = SourceTree(folders, files.filterNot { it.path.equals(file.path, ignoreCase = true) } + file)

    companion object {
        /** The folder with the files for the console. */
        const val SYSTEM_FOLDER = "sce_sys"

        /** True for the folder itself and everything in it. */
        fun isIn(path: String, folder: String) = path.startsWith(folder, ignoreCase = true) && (path.length == folder.length || path[folder.length] == '/')
    }
}
