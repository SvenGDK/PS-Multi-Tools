package com.psmultitools.core.library

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.json.JsonRules
import com.psmultitools.core.net.Web
import com.psmultitools.core.net.WebAddress
import com.psmultitools.core.text.HtmlTree
import java.io.IOException
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Semaphore

/**
 * Finds the icons of PS5 titles on prosperopatches.com, for backups and packages without an own icon.
 * @param read Reads a page, null when it does not exist.
 */
class Ps5Covers(private val read: (url: String, operation: Operation?) -> String? = { url, operation -> Web.text(url, operation) }) {
    private val known = ConcurrentHashMap<String, String>()
    private val slots = Semaphore(2)

    /** Address of the icon, null when the site does not know the title or cannot be reached. */
    fun find(titleId: String, operation: Operation? = null): String? {
        if (JsonRules.titleId(titleId) != null || !titleId.startsWith("PPSA")) return null
        // Several entries can belong to one title. The page is read once per title.
        known[titleId]?.let { return it.ifEmpty { null } }
        return slots.hold(operation) {
            known[titleId] ?: try {
                read(SITE + titleId, operation)?.let(::iconAddress).orEmpty().also { known[titleId] = it }
            } catch (_: IOException) {
                operation?.throwIfCancelled()
                ""
            } catch (_: UserException) {
                ""
            }
        }.ifEmpty { null }
    }

    internal companion object {
        private const val SITE = "https://prosperopatches.com/"

        /** The address stands in the head of the page: <meta name="twitter:image" content="...">. */
        fun iconAddress(page: String): String? {
            val meta = HtmlTree(page).nodes.firstOrNull { it.name == "meta" && (it.attribute("name") == "twitter:image" || it.attribute("property") == "og:image") } ?: return null
            val address = WebAddress.clean(meta.attribute("content")) ?: return null
            return address.takeIf { it.startsWith("https://") && "icon0" in it.substringAfter("://").substringAfter('/', "").substringBefore('?') }
        }
    }
}
