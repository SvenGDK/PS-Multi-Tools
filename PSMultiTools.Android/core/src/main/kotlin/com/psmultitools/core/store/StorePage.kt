package com.psmultitools.core.store

import com.psmultitools.core.files.BLANKS
import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.asText
import com.psmultitools.core.io.obj
import com.psmultitools.core.library.TitleTexts
import com.psmultitools.core.net.ConsoleText
import com.psmultitools.core.net.Web
import com.psmultitools.core.net.WebAddress
import com.psmultitools.core.text.HtmlNode
import com.psmultitools.core.text.HtmlTree
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.math.BigDecimal
import java.util.Locale

/** A country page of the PlayStation Store. */
class Store internal constructor(private val country: String, val locale: String) {
    val name: String get() = t(country)

    override fun toString(): String = locale
}

/** What the PlayStation Store shows about a product. Missing values are "". */
data class StoreEntry(
    val name: String,
    /** Address of the page. */
    val address: String,
    val description: String = "",
    /** For example "Full Game", "Demo" or "Add-On", in the language of the store. */
    val category: String = "",
    val sku: String = "",
    val price: String = "",
    val pictureUrl: String? = null,
    val platforms: String = "",
    val released: String = "",
    val publisher: String = "",
    val genres: String = "",
    val languages: String = "",
)

/**
 * Reads the product pages of the PlayStation Store. The store sends the data inside of the page, so no browser is needed.
 * @param readPage Reads a page, null when it does not exist.
 * @param readFile Loads a picture, null when it does not exist.
 */
class StorePage(
    private val readPage: (url: String, operation: Operation?) -> String? = { url, operation -> Web.text(url, operation) },
    private val readFile: (url: String, operation: Operation?) -> ByteArray? = { url, operation -> Web.bytes(url, operation) },
) {
    /** The entry of a product. Fails when this store does not sell it. */
    fun find(contentId: String, store: Store, operation: Operation? = null): StoreEntry {
        val address = addressOf(contentId, store)
        return readPage(address, operation)?.let { parse(it, address) } ?: throw UserException(t("The store for {0} does not sell this product. Try the store of its region.", store.name))
    }

    /** The cover in a size that fits the page, null when there is none. The store keeps pictures with up to 4 MB. */
    fun findPicture(entry: StoreEntry, operation: Operation? = null): ByteArray? {
        val address = WebAddress.clean(entry.pictureUrl ?: return null) ?: return null
        return readFile(if ('?' in address) address else "$address?w=512", operation)?.takeIf { it.isNotEmpty() }
    }

    companion object {
        private const val ROOT = "https://store.playstation.com/"

        private val contentIdForm = Regex("[A-Z]{2}[0-9]{4}-[A-Z]{4}[0-9]{5}_[0-9]{2}-[A-Z0-9]{16}")
        private val breaks = Regex("<br[$BLANKS]*/?>|</p>|</li>|<[uo]l(?:[$BLANKS][^>]*)?>", RegexOption.IGNORE_CASE)
        private val tags = Regex("<[^>]+>")
        private val emptyLines = Regex("\n{3,}")

        /** Products are only found in the stores of their region. */
        val stores: List<Store> = listOf(
            Store(mark("United States"), "en-us"), Store(mark("United Kingdom"), "en-gb"), Store(mark("Germany"), "de-de"), Store(mark("France"), "fr-fr"), Store(mark("Spain"), "es-es"),
            Store(mark("Italy"), "it-it"), Store(mark("Japan"), "ja-jp"), Store(mark("Hong Kong"), "en-hk"), Store(mark("Korea"), "ko-kr"),
        )

        /** The store where a product with this content ID is sold. */
        fun storeFor(contentId: String): Store {
            val locale = when (TitleTexts.contentIdRegion(contentId.trim().uppercase())) {
                "Europe" -> "en-gb"
                "Japan" -> "ja-jp"
                "Asia" -> "en-hk"
                "Korea" -> "ko-kr"
                else -> "en-us"
            }
            return stores.first { it.locale == locale }
        }

        /** True for texts such as UP0000-CUSA00000_00-0000000000000000. */
        fun isContentId(text: String): Boolean = contentIdForm.matches(text)

        fun addressOf(contentId: String, store: Store): String = "$ROOT${store.locale}/product/$contentId"

        /** The message for a package or folder that cannot be looked up. */
        fun missingContentId(title: String): String = t("{0} has no content ID, so it cannot be looked up in the store.", title)

        /** The entry of a page, null when the page is one for unknown products. */
        internal fun parse(html: String, address: String): StoreEntry? {
            val page = HtmlTree(html)
            val text = page.find("id", "mfe-jsonld-tags")?.html?.ifBlank { null } ?: return null
            val product = try {
                Json.parseToJsonElement(text) as? JsonObject
            } catch (error: SerializationException) {
                throw FormatException(t("The PlayStation Store has changed its pages. The data cannot be read anymore. Open the page in the browser instead."), error)
            }
            // The page for unknown products has the same element without a name.
            val name = product?.words("name").orEmpty()
            if (product == null || name.isEmpty()) return null
            fun part(name: String): HtmlNode? = page.find("data-qa", name)
            fun info(name: String): String = part("gameInfo#releaseInformation#$name-value")?.text?.trim().orEmpty()
            return StoreEntry(
                name, address, part("mfe-game-overview#description")?.let { paragraphsOf(it.html) }.orEmpty().ifEmpty { product.words("description") }, product.words("category"), product.words("sku"),
                priceOf(product), product.words("image").takeIf { it.startsWith("https://") }, info("platform"), info("releaseDate"), info("publisher"), info("genre"), info("subtitles").ifEmpty { info("voice") },
            )
        }

        private fun JsonObject.words(name: String): String = (this[name] as? JsonPrimitive)?.takeIf { it.isString }?.let { ConsoleText.decodeHtml(it.content).trim() }.orEmpty()

        private fun priceOf(product: JsonObject): String {
            val offer = product.obj("offers") ?: return ""
            val price = numberOf(offer["price"]) ?: return ""
            if (price.signum() == 0) return t(mark("price", "Free"))
            val locale = if (Texts.current.isRightToLeft) Locale.US else Texts.current.locale
            return "${String.format(locale, "%.2f", price)} ${offer.words("priceCurrency")}".trim()
        }

        private fun numberOf(value: JsonElement?): BigDecimal? = (value as? JsonPrimitive)?.takeIf { !it.isString }?.asText()?.takeIf { it.length < 30 }?.toBigDecimalOrNull()

        /** Text with the line breaks of the page. More than one empty line in a row is removed. */
        private fun paragraphsOf(html: String): String {
            val text = ConsoleText.decodeHtml(tags.replace(breaks.replace(html, "\n"), ""))
            return emptyLines.replace(text.split('\n').joinToString("\n") { it.trim() }, "\n\n").trim()
        }
    }
}
