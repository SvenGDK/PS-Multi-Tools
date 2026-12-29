package com.psmultitools.core.json

import com.psmultitools.core.Expected
import com.psmultitools.core.at
import com.psmultitools.core.int
import com.psmultitools.core.items
import com.psmultitools.core.strings
import com.psmultitools.core.textAt
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class JsonKeysTest {
    private val type = mapOf("param" to JsonFileType.param, "manifest" to JsonFileType.manifest)

    @Test
    fun `knows the same keys as the desktop program`() {
        val expected = Expected.read("json/types.json")
        for ((name, type) in type) {
            assertEquals(expected.at(name).textAt("FileName"), type.fileName)
            val groups = expected.at(name).at("groups").items
            assertEquals(groups.map { it.textAt("Name") }, type.groups.map { it.name })
            for ((group, own) in groups.zip(type.groups)) {
                val keys = group.at("keys").items
                assertEquals(keys.map { it.textAt("Path") }, own.keys.map { it.path })
                for ((key, mine) in keys.zip(own.keys)) {
                    assertEquals(key.textAt("Label"), mine.label)
                    assertEquals(key.textAt("type"), mine.type.name)
                    assertEquals(key.textAt("Help"), mine.help)
                    assertEquals(key.at("choices").strings, mine.choices.map { "${it.json}=${it.label}=${it.text}" })
                    assertEquals(key.at("EntryLength").int, mine.entryLength)
                    val start = key.textAt("start")
                    if (start == null) assertNull(mine.problemOf(mine.createStart())) else assertEquals(mine.path, shown(JsonNode.parse(start)), shown(mine.createStart()))
                }
            }
            val templates = expected.at(name).at("templates").items
            assertEquals(templates.size, type.templates.size)
            for ((template, mine) in templates.zip(type.templates)) {
                assertEquals(template.textAt("Name"), mine.name)
                assertEquals(template.textAt("Description"), mine.description)
                assertEquals(template.textAt("text"), mine.createText().replace(Regex("[0-9]{4}(-[0-9]{2}){2} [0-9]{2}(:[0-9]{2}){2}"), "DATE"))
            }
        }
    }

    /** .NET writes a plus as \u002B, which is the same text. */
    private fun shown(node: JsonNode): String = if (node is JsonValue) "${node.kind} ${node.asText}" else node.toReadableText()

    @Test
    fun `knows the same languages and countries`() {
        val expected = Expected.read("json/regions.json")
        assertEquals(expected.at("languages").strings, JsonRegions.languages.map { it.toString() })
        assertEquals(expected.at("countries").strings, JsonRegions.countries.map { it.toString() })
        assertEquals(expected.at("names").strings, listOf("en-US", "xx-XX", "").map { JsonRegions.languageName(it) })
        assertEquals(expected.at("places").strings, listOf("default", "DE", "XX").map { JsonRegions.countryName(it) })
    }

    @Test
    fun `checks the forms of values`() {
        val expected = Expected.read("json/rules.json")
        for (case in expected.at("numbers").items) assertEquals(case.toString(), case.textAt("value")?.toLong(), JsonRules.parseNumber(case.textAt("text")!!))
        for (case in expected.at("firmware").items) assertEquals(case.toString(), case.textAt("value"), JsonRules.toFirmware(case.textAt("text")!!))
        for (case in expected.at("versions").items) assertEquals(case.toString(), case.textAt("value"), JsonRules.firmwareText(case.textAt("text")!!))
        for (case in expected.at("forms").items) {
            val text = case.textAt("text")!!
            val checks = mapOf("titleId" to JsonRules::titleId, "contentId" to JsonRules::contentId, "serviceId" to JsonRules::serviceId, "version" to JsonRules::version,
                "masterVersion" to JsonRules::masterVersion, "digits" to JsonRules::digits, "firmware" to JsonRules::firmware, "age" to JsonRules::age)
            for ((name, check) in checks) assertEquals("$name of $text", case.textAt(name), check(text))
        }
        assertEquals(expected.at("licenses").strings, listOf("standard", "free", "other", "").map { JsonParamKeys.licenseName(it) })
        assertEquals("", JsonParamKeys.licenseName(null))
    }

    @Test
    fun `finds the same problems and unknown values`() {
        for (case in Expected.read("json/checks.json").items) {
            val root = JsonFile.parse(case.textAt("text")!!).root
            assertEquals(case.at("param").strings, JsonFileType.param.check(root).map { "${it.path}|${it.text}" })
            assertEquals(case.at("others").strings, JsonFileType.param.findUnknown(root).map { it.joinToString("|") })
            assertEquals(case.at("manifest").strings, JsonFileType.manifest.check(root).map { "${it.path}|${it.text}" })
            assertEquals(case.at("unknown").strings, JsonFileType.manifest.findUnknown(root).map { it.joinToString("|") })
        }
    }
}
