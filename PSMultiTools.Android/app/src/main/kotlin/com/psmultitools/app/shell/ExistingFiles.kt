package com.psmultitools.app.shell

import com.psmultitools.app.theme.*
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.uniqueName
import com.psmultitools.core.text.t
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** What the user wants to do with files that exist already. */
enum class Existing { KeepBoth, Replace }

/**
 * Asks what to do with files that exist already. Null when the user cancels.
 * @param free Name of the new file when the user keeps both.
 */
suspend fun Dialogs.askToReplace(title: String, text: String, free: String = ""): Existing? = choose(
    title,
    listOf(DialogChoice(Existing.Replace, t("Replace")) { AppIcons.Replace }, DialogChoice(Existing.KeepBoth, t("Keep both"), free) { AppIcons.Copy }),
    text,
)

/**
 * The name for a new file: [name], or another one when the user keeps an existing file. Null when the user cancels.
 * @param folder The folder for the new file, null when it does not exist yet.
 * @param find The entry that is in the way.
 * @param free Another name for the new file.
 */
suspend fun Dialogs.nameFor(
    folder: StorageFolder?,
    name: String,
    find: (StorageFolder) -> StorageEntry? = { it.find(name) },
    free: (StorageFolder) -> String = { it.uniqueName(name) },
): String? {
    if (folder == null) return name
    val (old, other) = withContext(Dispatchers.IO) { find(folder)?.let { it to free(folder) } } ?: return name
    // Android does not let the app replace files of another one, for example of an earlier installation. So there is nothing to ask.
    if (old is StorageFile && old.isLocked) return other
    return when (askToReplace(t("File already exists"), t("{0} is already in {1}.", old.name, folder.location), other)) {
        Existing.Replace -> name
        Existing.KeepBoth -> other
        null -> null
    }
}
