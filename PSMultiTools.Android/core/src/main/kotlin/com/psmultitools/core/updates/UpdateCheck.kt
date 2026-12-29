package com.psmultitools.core.updates

import com.psmultitools.core.io.JsonText
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.obj
import com.psmultitools.core.io.text
import com.psmultitools.core.net.Web
import com.psmultitools.core.text.t

/** A newer version of the app. */
data class NewVersion(
    /** For example 17.1.0. */
    val name: String,
    /** What is new, "" when the list has no notes. */
    val notes: String,
    /** Address of the file for Android. */
    val file: String,
)

/** Looks for new versions of the app. The user installs them, the app only tells about them. */
object UpdateCheck {
    const val RELEASES = "https://github.com/SvenGDK/PS-Multi-Tools/releases"
    private const val LIST = "https://raw.githubusercontent.com/SvenGDK/PS-Multi-Tools/main/LatestBuild.json"

    /**
     * The newer version, or null when this one is up to date. A version without a file for Android is no update for the app.
     * @param own Version of this app, for example 17.0.0.
     * @param read Reads a page, null when it does not exist.
     */
    fun find(own: String, operation: Operation? = null, read: (url: String, operation: Operation?) -> String? = { url, job -> Web.text(url, job) }): NewVersion? {
        val text = read(LIST, operation) ?: throw UserException(t("The version information is not available."))
        val list = JsonText.objectOf(text)
        val name = list?.text("version")?.trim().orEmpty()
        if (list == null || numbersOf(name) == null) throw UserException(t("The version information is damaged."))
        if (!isNewer(name, own)) return null
        val file = list.obj("packages")?.obj("android")?.text("url")?.takeIf { it.startsWith("https://") && Web.isAddress(it) } ?: return null
        return NewVersion(name, list.text("notes").trim(), file)
    }

    /** Compares versions by their numbers. 17.1 and 17.1.0 are the same. A text that is no version is never newer. */
    fun isNewer(version: String, than: String): Boolean {
        val a = numbersOf(version) ?: return false
        // Versions for tests can have a word behind the number, for example 17.0.0-test.
        val b = numbersOf(than) ?: numbersOf(than.trim().takeWhile { it in '0'..'9' || it == '.' }.trim('.')) ?: return true
        val place = (0 until maxOf(a.size, b.size)).firstOrNull { a.getOrElse(it) { 0 } != b.getOrElse(it) { 0 } } ?: return false
        return a.getOrElse(place) { 0 } > b.getOrElse(place) { 0 }
    }

    /** The 1 to 4 numbers of a version, null for other texts. */
    private fun numbersOf(version: String): List<Int>? {
        val parts = version.trim().split('.')
        if (parts.size > 4 || parts.any { part -> part.isEmpty() || part.any { it !in '0'..'9' } }) return null
        return parts.map { it.toIntOrNull() ?: return null }
    }
}
