package com.psmultitools.core.downloads

import com.psmultitools.core.io.JsonText
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.asText
import com.psmultitools.core.io.list
import com.psmultitools.core.io.quietly
import com.psmultitools.core.io.text
import com.psmultitools.core.net.Web
import com.psmultitools.core.text.t
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import org.w3c.dom.Document
import org.w3c.dom.Element
import org.xml.sax.InputSource
import org.xml.sax.SAXException
import org.xml.sax.helpers.DefaultHandler
import java.io.IOException
import java.io.StringReader
import java.util.concurrent.ConcurrentHashMap
import javax.xml.parsers.DocumentBuilderFactory

/** The real address of a list entry at the time of the download. */
data class ResolvedDownload(val url: String, val version: String, val fileName: String? = null, val sha256: String? = null) {
    /** Name of the download for the user: the title, with the version when the title does not have it. */
    fun titleOf(entry: DownloadEntry): String = t(entry.title).let { title -> if (version.isEmpty() || version in title) title else "$title $version" }
}

/**
 * Finds the address of an entry: the newest release on GitHub, the newest firmware from Sony or the fixed address. It remembers the releases that it has found.
 * @param read Reads a page, null when it does not exist.
 */
class DownloadResolver(private val read: (url: String, operation: Operation?) -> String? = { url, operation -> Web.text(url, operation) }) {
    private val known = ConcurrentHashMap<String, ResolvedDownload>()

    /** @param mirror Address of the own download server, or null, see [DownloadCatalog.mirrorOr]. */
    fun resolve(entry: DownloadEntry, mirror: String?, operation: Operation? = null): ResolvedDownload {
        if (entry.isMirror) {
            if (mirror == null) throw UserException(t("This build has no address for the download server. Enter it in the settings under Downloads."))
            return ResolvedDownload(mirror.trimEnd('/') + entry.url.substring(DownloadCatalog.MIRROR.length), entry.version, entry.fileName)
        }
        if (entry.isFirmwareFeed) return firmware(entry.url, operation)
        val fixed = ResolvedDownload(entry.url, entry.version, entry.fileName)
        if (entry.repo == null || entry.asset == null) return fixed
        // GitHub allows only a limited number of requests, and projects move. The address in the list still works then.
        return try {
            // The list shows the newest version of each project, also when it is a test version.
            latestRelease(entry.repo, entry.asset, operation, prefersFinished = false)?.let { it.copy(fileName = entry.fileName ?: it.fileName) } ?: fixed
        } catch (_: IOException) {
            operation?.throwIfCancelled()
            fixed
        } catch (_: UserException) {
            fixed
        }
    }

    /**
     * The newest release that contains a matching file. Null when no release has one.
     * @param asset Name of the file. * stands for any text, ? for one character.
     * @param prefersFinished Takes a test version only from projects that have no finished one.
     */
    fun latestRelease(repo: String, asset: String, operation: Operation? = null, prefersFinished: Boolean = true): ResolvedDownload? {
        val key = "$repo|$asset|$prefersFinished"
        known[key]?.let { return it }
        val address = "https://api.github.com/repos/$repo/releases?per_page=8"
        val text = read(address, operation) ?: throw UserException(t("Nothing found at {0}.", address))
        val releases = try {
            JsonText.parse(text)
        } catch (error: SerializationException) {
            throw IOException("The answer of the server is damaged.", error)
        }
        return choose(releases, asset, prefersFinished)?.also { known[key] = it }
    }

    /** Reads the update lists that the consoles use themselves. */
    private fun firmware(address: String, operation: Operation?): ResolvedDownload {
        val parts = address.split(':')
        val type = parts.getOrElse(2) { "system" }
        return when (parts[1]) {
            "ps3" -> ps3(operation)
            "psvita" -> vita(operation)
            "ps4" -> ps4or5("PS4UPDATE", "http://fus01.ps4.update.playstation.net/update/ps4/list/us/ps4-updatelist.xml", type, null, operation)
            else -> ps4or5(
                "PS5UPDATE", "http://fus01.ps5.update.playstation.net/update/ps5/official/tJMRE80IbXnE9YuG0jzTXgKEjIMoabr6/list/us/updatelist.xml", type,
                "https://www.playstation.com/en-us/support/hardware/ps5/system-software/", operation,
            )
        }
    }

    private fun ps3(operation: Operation?): ResolvedDownload {
        val list = readList("http://fus01.ps3.update.playstation.net/update/ps3/list/us/ps3-updatelist.txt", operation)
        val match = PS3_UPDATE.findAll(list).lastOrNull() ?: throw UserException(t("The update list of the PS3 has an unknown format."))
        val version = match.groupValues[1].trimEnd('0')
        return ResolvedDownload(match.groupValues[2], version, "PS3UPDAT $version.PUP")
    }

    private fun vita(operation: Operation?): ResolvedDownload {
        val version = documentOf(readList("http://fus01.psp2.update.playstation.net/update/psp2/list/us/psp2-updatelist.xml", operation)).elements("version").firstOrNull() ?: throw unknownFormat()
        val label = version.getAttribute("label")
        return ResolvedDownload(imageOf(version), label, "PSP2UPDAT $label.PUP")
    }

    /** @param support Page with a link to the file for a reinstallation, which is not always in the list. */
    private fun ps4or5(name: String, list: String, type: String, support: String?, operation: Operation?): ResolvedDownload {
        val document = documentOf(readList(list, operation))
        val recovery = document.elements("recovery_pup").firstOrNull { it.getAttribute("type") == "default" }
        val system = document.elements("system_pup").firstOrNull { it.parentNode?.nodeName != "recovery_pup" }
        if (type == "recovery" && recovery == null && support != null) {
            val newest = shortLabel(system?.getAttribute("label").orEmpty())
            PS5_RECOVERY.find(readList(support, operation))?.let { return ResolvedDownload(it.value, newest, "$name $newest $type.PUP".replace("  ", " ")) }
        }
        val chosen = (if (type == "recovery") recovery else system) ?: throw unknownFormat()
        val label = shortLabel((if (type == "recovery") chosen.elements("system_pup").firstOrNull() else chosen)?.getAttribute("label").orEmpty())
        return ResolvedDownload(imageOf(chosen), label, "$name $label $type.PUP")
    }

    private fun readList(url: String, operation: Operation?): String = read(url, operation) ?: throw UserException(t("Sony's update list is not available."))

    internal companion object {
        private val PS3_UPDATE = Regex("SystemSoftwareVersion=([0-9.]+);CDN=(http\\S+?PS3UPDAT\\.PUP)")
        internal val PS5_RECOVERY = Regex("https://[^\"'\\s<>]+/rec_[0-9a-f]+/PS5UPDATE\\.PUP")
        private val PS5_LABEL = Regex("^[0-9]+\\.[0-9]+-[0-9]+\\.[0-9]+\\.[0-9]+")
        private val LEADING_V = Regex("^[vV]\\.?(?=[0-9])")

        /** @param releases The answer of GitHub, which has the newest release first. */
        fun choose(releases: JsonElement, asset: String, prefersFinished: Boolean): ResolvedDownload? {
            val pattern = Regex(asset.map { if (it == '*') ".*" else if (it == '?') "." else Regex.escape(it.toString()) }.joinToString(""), RegexOption.IGNORE_CASE)
            val all = (releases as? JsonArray).orEmpty().filterIsInstance<JsonObject>()
            for (release in if (prefersFinished) all.sortedBy { it["prerelease"].asText() == "true" } else all) {
                val file = release.list("assets").filterIsInstance<JsonObject>().firstOrNull { pattern.matches(it.text("name")) && it.text("browser_download_url").isNotEmpty() } ?: continue
                val digest = file.text("digest").takeIf { it.startsWith("sha256:") }?.substring(7)
                return ResolvedDownload(file.text("browser_download_url"), versionOf(release.text("tag_name"), file.text("updated_at")), file.text("name"), digest)
            }
            return null
        }

        /** "26.08-14.42.00.01-00.00.00.0.1" becomes "26.08-14.42.00", as the PS5 shows it. */
        fun shortLabel(label: String): String = PS5_LABEL.find(label)?.value ?: label

        /** "v1.2" becomes "1.2". Tags without a number, such as "latest", are replaced by the date of the file. */
        fun versionOf(tag: String, date: String): String = if (tag.none { it in '0'..'9' }) date.take(10) else LEADING_V.replace(tag, "")

        private fun imageOf(element: Element): String = element.elements("image").firstOrNull()?.textContent?.trim()?.takeIf { it.isNotEmpty() } ?: throw unknownFormat()

        private fun unknownFormat() = UserException(t("The update list has an unknown format."))

        private fun documentOf(text: String): Document {
            // The lists have no definitions of their own. Reading them could load other files.
            if ("<!DOCTYPE" in text) throw unknownFormat()
            try {
                val factory = DocumentBuilderFactory.newInstance()
                quietly { factory.isExpandEntityReferences = false }
                val builder = factory.newDocumentBuilder()
                // Without a handler Java writes the errors to the console.
                builder.setErrorHandler(DefaultHandler())
                return builder.parse(InputSource(StringReader(text.trimStart('\uFEFF', ' ', '\t', '\r', '\n'))))
            } catch (error: SAXException) {
                throw UserException(t("The update list has an unknown format."), error)
            }
        }

        private fun Document.elements(name: String): List<Element> = documentElement.elements(name)

        private fun Element.elements(name: String): List<Element> = getElementsByTagName(name).let { nodes -> List(nodes.length) { nodes.item(it) as Element } }
    }
}
