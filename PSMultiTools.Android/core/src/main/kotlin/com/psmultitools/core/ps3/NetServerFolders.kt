package com.psmultitools.core.ps3

import com.psmultitools.core.io.JsonText
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.list
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** A folder that webMAN MOD looks for on a ps3netsrv server. */
class NetServerContent internal constructor(val name: String, private val text: String) {
    val description: String get() = t(text)
}

/** The folders of a ps3netsrv server. */
object NetServerFolders {
    /** All folders webMAN MOD knows. */
    val contents: List<NetServerContent> = listOf(
        NetServerContent("GAMES", mark("PS3 games as folders")),
        NetServerContent("PS3ISO", mark("PS3 disc images")),
        NetServerContent("PS2ISO", mark("PS2 disc images")),
        NetServerContent("PSXISO", mark("PS1 disc images")),
        NetServerContent("PSPISO", mark("PSP disc images")),
        NetServerContent("ROMS", mark("Games for emulators")),
        NetServerContent("GAMEI", mark("Installed PS3 games")),
        NetServerContent("PKG", mark("Packages")),
        NetServerContent("REDKEY", mark("Keys for encrypted PS3 images")),
        NetServerContent("BDISO", mark("Blu-ray movies")),
        NetServerContent("DVDISO", mark("DVD movies")),
        NetServerContent("PICTURE", mark("Pictures")),
        NetServerContent("MOVIES", mark("Movies")),
        NetServerContent("MUSIC", mark("Music")),
    )

    /** Creates the folders that webMAN MOD looks for. Returns the names of the folders that did not exist. */
    fun createStructure(folder: StorageFolder): List<String> {
        val present = folder.list().associateBy { it.name.uppercase() }
        return contents.map { it.name }.filter { name ->
            when (present[name]) {
                is StorageFolder -> false
                is StorageFile -> throw UserException(t("{0} is a file, not a folder.", name))
                null -> {
                    folder.folder(name)
                    true
                }
            }
        }
    }

    /** What to tell the user after [createStructure]. */
    fun structureText(created: List<String>): String =
        if (created.isEmpty()) t("All subfolders already exist.") else t(created.size, "{0} subfolder was created.", "{0} subfolders were created.", created.size)
}

/**
 * The folder lists of the user. With them, folders from different drives appear as one folder on the PS3.
 * @property folders The folders of each list, for example of "PS3ISO", in the form in which the app saves them.
 */
class NetServerLists(val folders: Map<String, List<String>> = emptyMap()) {
    val isEmpty: Boolean get() = folders.values.all { it.isEmpty() }

    fun of(name: String): List<String> = folders[name].orEmpty()

    /** The lists with one more folder. [shown] is the place of the folder for the user. */
    fun plus(name: String, folder: String, shown: String = folder): NetServerLists {
        if (folder in of(name)) throw UserException(t("{0} is already on the list.", shown))
        return NetServerLists(folders + (name to of(name) + folder))
    }

    fun minus(name: String, folder: String): NetServerLists = NetServerLists(folders + (name to of(name) - folder))

    /** Which lists are used, for the page of the server. */
    fun summary(): String {
        val used = NetServerFolders.contents.map { it.name to of(it.name).size }.filter { it.second > 0 }.map { (name, count) -> "$name ($count)" }
        return if (used.isEmpty()) t("The lists are empty. With them, folders from different drives appear as one folder on the PS3.") else t("These folders are on the lists: {0}.", Texts.listOf(used))
    }

    /**
     * Opens the folders for the server. Folders that [open] cannot open are left out, for example when their drive is not connected, and [missing] gets them.
     * Fails when no folder is left.
     */
    fun open(open: (String) -> StorageFolder, missing: (String, Exception) -> Unit = { _, _ -> }): NetServerShare {
        if (isEmpty) throw UserException(t("The folder lists are empty. Add folders to them first."))
        var problem: Exception? = null
        val lists = NetServerFolders.contents.associate { content ->
            content.name to of(content.name).mapNotNull { folder ->
                try {
                    open(folder)
                } catch (error: Exception) {
                    problem = error
                    missing(folder, error)
                    null
                }
            }
        }.filterValues { it.isNotEmpty() }
        if (lists.isEmpty()) throw problem ?: UserException(t("The folder lists are empty. Add folders to them first."))
        return NetServerShare(lists = lists)
    }

    /** Text for the settings of the app. */
    fun toJson(): String = JsonObject(folders.filterValues { it.isNotEmpty() }.mapValues { (_, list) -> JsonArray(list.map { JsonPrimitive(it) }) }).toString()

    companion object {
        /** Reads the text of [toJson]. Damaged texts and unknown names give empty lists. */
        fun parse(json: String?): NetServerLists {
            val root = json?.let { JsonText.objectOf(it) } ?: return NetServerLists()
            val lists = NetServerFolders.contents.associate { content -> content.name to root.list(content.name).mapNotNull { (it as? JsonPrimitive)?.content }.distinct() }
            return NetServerLists(lists.filterValues { it.isNotEmpty() })
        }
    }
}

/**
 * What a server shares.
 * @property folder A folder with the subfolders of [NetServerFolders], null when only lists are shared.
 * @property lists Folders whose content appears together in a subfolder such as "PS3ISO".
 */
class NetServerShare(val folder: StorageFolder? = null, val lists: Map<String, List<StorageFolder>> = emptyMap()) {
    /** The place for the user: the shared folder, or the names of the lists. */
    val location: String get() = folder?.location ?: Texts.listOf(lists.filterValues { it.isNotEmpty() }.keys)

    /** The path of a shared file or folder on the server, for example "/PS3ISO/game.iso". Null when it is not shared. */
    fun pathOf(entry: StorageEntry): String? = folder?.let { below(it, entry) }
        ?: lists.entries.firstNotNullOfOrNull { (name, folders) -> folders.firstNotNullOfOrNull { folder -> below(folder, entry)?.let { "/$name$it" } } }

    private fun below(folder: StorageFolder, entry: StorageEntry): String? {
        val root = folder.location.replace('\\', '/').trimEnd('/') + "/"
        val path = entry.location.replace('\\', '/')
        return if (path.startsWith(root, ignoreCase = true)) path.substring(root.length - 1) else null
    }
}
