package com.psmultitools.core.downloads

import com.psmultitools.core.Expected
import com.psmultitools.core.at
import com.psmultitools.core.io.HttpStatusException
import com.psmultitools.core.io.JsonText
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.items
import com.psmultitools.core.string
import com.psmultitools.core.strings
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Test
import java.util.concurrent.CancellationException

class DownloadResolverTest {
    private val catalog = DownloadCatalog(Expected.text("downloads/downloads.json"))
    private val expected = Expected.read("downloads/resolver.json")

    private fun textsOf(element: JsonElement?): List<String?>? = if (element == null || element is JsonNull) null else element.items.map { if (it is JsonNull) null else it.string }

    @Test
    fun `chooses the same release as the desktop program`() {
        val releases = expected.at("releases") as JsonObject
        for (step in expected.at("chosen").items) {
            val found = DownloadResolver.choose(JsonText.parse(releases[step.at("name").string]!!.string), step.at("pattern").string, step.at("finished").string == "true")
            assertEquals("${step.at("name")} ${step.at("pattern")} ${step.at("finished")}", textsOf(step.at("result")), found?.let { listOf(it.url, it.version, it.fileName, it.sha256) })
        }
        for ((label, short) in expected.at("labels").items.map { it.strings }) assertEquals(short, DownloadResolver.shortLabel(label))
        for ((tag, version, short) in expected.at("versions").items.map { it.strings }) {
            assertEquals(version, DownloadResolver.versionOf(tag, "2024-12-31T00:00:00Z"))
            assertEquals(short, DownloadResolver.versionOf(tag, "2024"))
        }
    }

    @Test
    fun `finds the same addresses as the desktop program`() {
        val answers = expected.at("answers") as JsonObject
        var name = ""
        // Releases are remembered over all steps, as in the desktop program.
        val resolver = DownloadResolver { url, _ ->
            val answer = (answers[name] as JsonObject)[url] ?: throw HttpStatusException(500)
            if ((answer as JsonPrimitive).content == "error") throw HttpStatusException(403)
            if (answer is JsonNull) null else answer.content
        }
        for (step in expected.at("found").items) {
            name = step.at("name").string
            val entry = catalog.entries[step.at("entry").string.toInt()]
            val server = step.at("server").let { if (it is JsonNull) null else it.string }
            val found = try {
                val address = resolver.resolve(entry, server)
                listOf(address.url, address.titleOf(entry), address.fileName ?: entry.fileName, address.sha256)
            } catch (error: UserException) {
                // The desktop program puts the title in front of the message.
                listOf(entry.title + ": " + error.message)
            }
            val request = textsOf(step.at("request")) ?: listOf(step.at("error").string)
            assertEquals("$name ${entry.title} $server", request, found)
        }
    }

    @Test
    fun `uses the fixed address when the answer is damaged`() {
        val entry = catalog.entries.first { it.repo == "brad-lin/FreePSXBoot" }
        val fixed = ResolvedDownload(entry.url, entry.version, entry.fileName)
        for (answer in listOf("", "{", "<html></html>", "{}", "[1,null,{}]", """[{"assets":5}]""", """[{"assets":[5,{},{"name":"freepsxboot-3.zip"}]}]""", null)) {
            assertEquals(fixed, DownloadResolver { _, _ -> answer }.resolve(entry, null))
        }
        assertNull(DownloadResolver { _, _ -> "[]" }.latestRelease("a/b", "*"))
        assertThrows(UserException::class.java) { DownloadResolver { _, _ -> null }.latestRelease("a/b", "*") }
    }

    @Test
    fun `refuses damaged lists of Sony`() {
        val lists = listOf(
            "", "<a", "<html></html>", "<!DOCTYPE a [<!ENTITY b SYSTEM \"file:///c:/windows/win.ini\">]><a>&b;</a>", "<list><system_pup label=\"1\" /></list>", "<list><version label=\"1\" /></list>",
            "<list><version label=\"1\"><image> </image></version></list>",
        )
        for (entry in catalog.entries.filter { it.isFirmwareFeed }) for (list in lists) {
            val error = assertThrows(UserException::class.java) { DownloadResolver { _, _ -> list }.resolve(entry, null) }
            assertEquals(if (entry.url == "sony:ps3") "The update list of the PS3 has an unknown format." else "The update list has an unknown format.", error.message)
        }
    }

    @Test
    fun `stops when the user cancels`() {
        val entry = catalog.entries.first { it.repo != null }
        val operation = Operation()
        val resolver = DownloadResolver { _, _ ->
            operation.cancel()
            throw java.io.IOException("The connection is closed.")
        }
        assertThrows(CancellationException::class.java) { resolver.resolve(entry, null, operation) }
    }
}
