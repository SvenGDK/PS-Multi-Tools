package com.psmultitools.core.ps5

import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.Operation
import com.psmultitools.core.net.ConsoleText
import com.psmultitools.core.net.HtmlPage
import com.psmultitools.core.net.Web
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t

/** What the update site tells about a title. */
data class UpdateTitle(val titleId: String, val name: String, val contentId: String, val publisher: String, val region: String, val coverUrl: String?) {
    /** The second line below the name. */
    val details: String get() = Texts.listOf(listOf(titleId, t(region), publisher, contentId))
}

/**
 * The public title pages of prosperopatches.com. The list of updates and the downloads are protected against programs, so the user opens them
 * in the page itself. Only the data at the top of the page is read here.
 */
object UpdateSite {
    const val ADDRESS = "https://prosperopatches.com/"

    /** Hides the parts of the page that take away space: its menu, footer, share buttons. It runs in the web view after a page is loaded. */
    const val LAYOUT_SCRIPT = "(function () {\n" +
        "  var style = document.createElement('style');\n" +
        "  style.textContent = 'header.navbar, footer.bd-footer, .share-icon, .skippy { display: none !important; }';\n" +
        "  document.head.appendChild(style);\n" +
        "})();\n"

    private val webPath = Regex("https?://[^/?#\\s]+/([^?#]*).*", setOf(RegexOption.IGNORE_CASE, RegexOption.DOT_MATCHES_ALL))
    private val spaces = Regex("[\\s\\u00A0]+")

    fun pageOf(titleId: String): String = ADDRESS + titleId

    /** File name of a package address, null when the address leads to something else. */
    fun packageName(address: String): String? {
        val path = webPath.matchEntire(address.trim())?.groupValues?.get(1) ?: return null
        if (!path.endsWith(".pkg", ignoreCase = true)) return null
        // A plus sign in a path is a plus sign.
        return FileNames.clean(ConsoleText.decode(ConsoleText.unescape(path.substringAfterLast('/').replace("+", "%2B"))), "update.pkg")
    }

    /** Data of a title, or null when the site does not know it. */
    fun find(titleId: String, operation: Operation? = null): UpdateTitle? = Web.text(pageOf(titleId), operation)?.let { parse(it, titleId) }

    /** Reads the name, the cover and the list "Title ID", "Content ID" ... at the side of the page. */
    internal fun parse(html: String, titleId: String): UpdateTitle? {
        val page = HtmlPage.parse(html)
        val values = HashMap<String, String>()
        for (item in page.all("li").filter { "bd-links-group" in it.attribute("class") }) {
            val heading = item.elements.firstOrNull { it.name == "strong" } ?: continue
            // The heading can contain a link such as "View" behind its text.
            val key = clean(heading.ownText).lowercase()
            val value = clean(item.textWithout(heading))
            if (key.isNotEmpty() && key !in values) values[key] = value
        }
        val name = clean(page.all("h1").firstOrNull { "bd-title" in it.attribute("class") }?.text.orEmpty())
        if (name.isEmpty() && "title id" !in values) return null
        val cover = page.all("meta").firstOrNull { it.attribute("name") == "twitter:image" }?.attribute("content")
        return UpdateTitle(
            values["title id"]?.ifEmpty { null } ?: titleId, name, values["content id"].orEmpty(), values["publisher"].orEmpty(), values["region"].orEmpty(),
            cover?.takeIf { it.startsWith("https://", ignoreCase = true) && Web.isAddress(it) },
        )
    }

    private fun clean(text: String): String = spaces.replace(text, " ").trim()
}
