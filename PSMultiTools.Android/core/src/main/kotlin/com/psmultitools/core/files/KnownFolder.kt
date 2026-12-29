package com.psmultitools.core.files

import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.text.t

/**
 * A folder with its entries as they were when it was listed. Looking for a name does not ask the drive again, because that takes long on Android.
 * [path] is its place below the folder that the user has chosen, "" for this folder itself.
 */
internal class KnownFolder(val folder: StorageFolder, val path: String, entries: List<StorageEntry>) {
    private val byName = entries.associateByTo(HashMap()) { it.name }

    /** The drives of Android do not tell upper and lower case apart. Folders of other apps can do it. */
    private val names = entries.associateTo(HashMap()) { it.name.lowercase() to it.name }

    val near = NearbyFiles(folder, entries.filterIsInstance<StorageFile>())

    /** The entry with a name in upper or lower case. The exact name counts first. */
    fun find(name: String): StorageEntry? = byName[name] ?: names[name.lowercase()]?.let { byName[it] }

    fun pathOf(name: String): String = if (path.isEmpty()) name else "$path/$name"

    /** Gives an entry another name. An existing entry is never replaced. */
    fun rename(from: String, to: String) {
        val entry = find(from) ?: throw UserException(t("{0} does not exist.", from))
        // The drive counts here, because another program may have written a file since the folder was listed.
        if (!from.equals(to, ignoreCase = true) && folder.find(to) != null) throw UserException(t("{0} already exists.", to))
        val renamed = entry.rename(to)
        byName -= entry.name
        names -= entry.name.lowercase()
        byName[to] = renamed
        names[to.lowercase()] = to
    }
}
