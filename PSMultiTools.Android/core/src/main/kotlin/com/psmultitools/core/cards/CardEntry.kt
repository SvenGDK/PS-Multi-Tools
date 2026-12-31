package com.psmultitools.core.cards

import com.psmultitools.core.io.UserException
import com.psmultitools.core.text.t
import java.time.LocalDateTime

/**
 * A file or folder on a memory card.
 * @property path Path with "/", without one at the start.
 * @property size Size in bytes, null for folders.
 * @property modified Time of the last change as stored on the card (UTC), null when it is not valid.
 */
data class CardEntry(val path: String, val isFolder: Boolean, val size: Long?, val modified: LocalDateTime?) {
    val name: String get() = CardPath.split(path).second
}

/**
 * What is known about a memory card.
 * @property size Size in bytes without error correction data.
 * @property free Free space in bytes.
 * @property pagesPerBlock Pages that are erased together.
 * @property hasEcc True when the file also stores the error correction data of the pages.
 */
data class CardInfo(val size: Long, val free: Long, val pageSize: Int, val pagesPerBlock: Int, val hasEcc: Boolean)

/** Paths on a memory card. All of them use "/", "" is the root folder. */
object CardPath {
    const val MAX_NAME_LENGTH = 31

    internal fun parts(path: String): List<String> = path.split('/', '\\').filter { it.isNotEmpty() }

    /** "/A//B/" becomes "A/B". Names can begin and end with a space, so spaces stay. */
    fun clean(path: String): String = parts(path).joinToString("/")

    fun join(folder: String, name: String): String = if (folder.isEmpty()) name else "$folder/$name"

    /** The folder and the name. */
    fun split(path: String): Pair<String, String> {
        val clean = clean(path)
        return clean.substringBeforeLast('/', "") to clean.substringAfterLast('/')
    }

    fun parent(path: String): String = split(path).first

    /** Error text for a name that a memory card cannot store, or null. */
    fun problem(name: String): String? = when {
        name.isEmpty() -> t("Enter a name.")
        name.length > MAX_NAME_LENGTH -> t("Names on a memory card can have at most {0} characters.", MAX_NAME_LENGTH)
        name == "." || name == ".." -> t("This name is reserved.")
        name.any { it !in ' '..'~' || it in "/\\*?" } -> t("Only digits, simple symbols and letters without accents are allowed.")
        else -> null
    }

    internal fun checkName(name: String) {
        problem(name)?.let { throw UserException(t("\"{0}\" cannot be stored on a memory card. {1}", name, it)) }
    }
}
