package com.psmultitools.core.json

import com.psmultitools.core.Expected
import com.psmultitools.core.at
import com.psmultitools.core.int
import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.parseHex
import com.psmultitools.core.items
import com.psmultitools.core.string
import com.psmultitools.core.strings
import com.psmultitools.core.textAt
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Random

class JsonFileTest {
    private val sample = "{\r\n  \"a\": [1, {\"b\": -2.5e3}],\r\n  \"ü\": \"x\\n\\u00e9\",\r\n  \"c\": true\r\n}\r\n"

    /** The desktop program shows the English texts of .NET for these errors. Here they are plain texts that can be translated. */
    private fun messageFor(text: String): String = when {
        "instead reached end of data" in text && "string" !in text && "digit" !in text || "Expected depth to be zero" in text -> JsonReader.TOO_SHORT
        "Expected end of string" in text -> JsonReader.NO_QUOTE
        "start of a property name" in text -> JsonReader.NO_NAME
        "after a property name" in text -> JsonReader.NO_COLON
        "invalid start of a value" in text || "invalid JSON literal" in text -> JsonReader.NO_VALUE
        "hex digit following" in text || "escapable character" in text -> JsonReader.BACKSLASH
        "is invalid within a JSON string" in text -> JsonReader.CONTROL_SIGN
        "number" in text || "digit" in text || "leading zero" in text -> JsonReader.NO_NUMBER
        "without a matching open" in text -> JsonReader.WRONG_BRACKET
        "after a single JSON value" in text -> JsonReader.BEHIND_END
        "maximum configured depth" in text -> "Too many brackets are inside each other."
        else -> text
    }

    private fun compare(text: String, expected: List<Int>, messages: List<String>, differences: MutableList<String>) {
        val result = JsonFile.tryParse(text)
        val shown = "<" + text.replace("\r", "\\r").replace("\n", "\\n").take(90) + ">"
        when (expected[0]) {
            1, 2 -> {
                val file = result.file
                if (file == null) differences += "$shown is refused: ${result.problem}" else assertEquals(shown, expected[0] == 2, file.hasExtras)
            }
            0 -> {
                val problem = result.problem
                val wanted = JsonProblem(messageFor(messages[expected[3]]), expected[1], expected[2])
                if (problem == null) differences += "$shown is read" else if (problem != wanted) differences += "$shown: $problem, expected: $wanted"
            }
            else -> assertNotNull(shown, result.problem)
        }
    }

    @Test
    fun `finds the same errors at the same places`() {
        val expected = Expected.read("json/errors.json")
        val messages = expected.at("messages").strings
        val differences = ArrayList<String>()
        for (entry in expected.at("single").items) compare(entry.items[0].string, entry.items.drop(1).map { it.int }, messages, differences)
        val cuts = expected.at("cuts").items.iterator()
        for (i in sample.indices) {
            val changed = listOf(sample.take(i), sample.removeRange(i, i + 1)) + listOf("x", ",", "\"", "}").map { sample.substring(0, i) + it + sample.substring(i) }
            changed.forEach { text -> compare(text, cuts.next().items.map { it.int }, messages, differences) }
        }
        // The desktop program stops at comments, although it can read them, and does not know the place of a half character.
        val better = listOf("{\"\\ud83d\":1}", "{\"\\ude00\\ud83d\":1}", "{}/* c", "/*", "//", "{/")
        assertEquals("", differences.filterNot { line -> better.any { line.startsWith("<$it>") } }.joinToString("\n"))
        assertEquals(better.size, differences.size)
    }

    @Test
    fun `changes only what was edited`() {
        val texts = Expected.read("json/texts.json")
        for (case in Expected.read("json/edits.json").items) {
            val name = case.textAt("name")!!
            val script = case.at("script").strings
            val file = JsonFile.parse(texts.textAt(name)!!)
            val error = try {
                script.chunked(2).forEach { (path, value) -> edit(file.root, path.split('|'), value) }
                null
            } catch (problem: UserException) {
                problem.message
            }
            assertEquals("$name $script", case.textAt("error"), error)
            // The desktop program writes { } and [ ] without the blank.
            if (error == null) assertEquals("$name $script", case.textAt("text"), file.toText().replace("[ ]", "[]").replace("{ }", "{}"))
        }
    }

    private fun edit(root: JsonGroup, path: List<String>, value: String) {
        when (value[0]) {
            '-' -> root.take(path)
            '+' -> (root.find(path) as? JsonList)?.items?.add(JsonNode.parse(value.substring(1)))
            '*' -> (root.find(path) as? JsonList)?.items?.removeAt(value.substring(1).toInt())
            '"' -> root.put(path, JsonValue.of(JsonNode.parse(value).asText))
            else -> root.put(path, JsonNode.parse(value))
        }
    }

    @Test
    fun `keeps an unchanged file byte for byte`() {
        val texts = Expected.read("json/texts.json")
        for (name in listOf("real", "sorted", "compact", "padded", "one", "two", "single", "spaced", "wide")) {
            val data = texts.textAt(name)!!.toByteArray()
            assertArrayEquals(name, data, JsonFile.read(data, "param.json").toBytes())
        }
    }

    @Test
    fun `leaves comments out everywhere`() {
        val file = JsonFile.parse("{\n  /* a */ \"a\": /* b */ 1, // c\n  \"b\": 2,\n}")
        assertTrue(file.hasExtras)
        file.root.put(listOf("c"), JsonValue.of(3))
        assertEquals("{\n  \"a\": 1,\n  \"b\": 2,\n  \"c\": 3\n}", file.toText())
        assertFalse(JsonFile.parse(file.toText()).hasExtras)
    }

    @Test
    fun `names the real error when a file has comments too`() {
        assertEquals(JsonProblem(JsonReader.NO_COMMA, 4, 3), JsonFile.tryParse("// names\n{\n  \"a\": 1\n  \"b\": 2\n}").problem)
        assertEquals("Line 1, column 7: ${JsonReader.TOO_SHORT}", JsonFile.tryParse("{}/* c").problem.toString())
        assertEquals(JsonProblem("The name of a key contains an incomplete character.", 2, 2), JsonFile.tryParse("{\n \"\\ud83d\": 1}").problem)
    }

    @Test
    fun `reads the encodings of other editors`() {
        for (case in Expected.read("json/decode.json").items) {
            val data = parseHex(case.textAt("data")!!)!!
            val error = try {
                assertEquals(case.textAt("text"), JsonFile.decode(data, "param.json"))
                null
            } catch (problem: UserException) {
                problem.message
            }
            assertEquals(case.textAt("error"), error)
            val readError = try {
                assertNotNull(JsonFile.read(data, "param.json"))
                null
            } catch (problem: UserException) {
                problem.message
            }
            assertEquals(case.textAt("readError"), readError)
        }
    }

    @Test
    fun `refuses files that are too large`() {
        val error = assertThrows(FormatException::class.java) { JsonFile.read(ByteArray((8 shl 20) + 1) { ' '.code.toByte() }, "big.json") }
        assertEquals("big.json is too large for this file type.", error.message)
    }

    @Test
    fun `never fails with a system error`() {
        val random = Random(5)
        val signs = "{}[]\",:\\/*u01.-+eE tfn\n\ud83d\ude00ü\u0000"
        repeat(20_000) {
            val text = StringBuilder(sample)
            repeat(1 + random.nextInt(4)) {
                val place = random.nextInt(text.length)
                if (random.nextBoolean()) text.insert(place, signs[random.nextInt(signs.length)]) else text.setCharAt(place, signs[random.nextInt(signs.length)])
            }
            val file = JsonFile.tryParse(text.toString()).file ?: return@repeat
            assertNotNull(JsonFile.parse(file.toText()))
        }
    }

    @Test
    fun `reads and changes values by their path`() {
        val root = JsonFile.parse("""{"a":{"b":"x","n":5,"f":1.5,"z":null},"list":[1],"on":true}""").root
        assertEquals("x", root.text("a", "b"))
        assertEquals("5", root.text("a", "n"))
        assertEquals("true", root.text("on"))
        assertEquals("", root.text("list"))
        assertEquals("", root.text("a", "z"))
        assertEquals(5L, root.number("a", "n"))
        assertNull(root.number("a", "f"))
        assertNull(root.number("a", "b"))
        assertTrue(root.has("a", "z"))
        assertFalse(root.has("a", "b", "c"))
        assertNull(root.find("a", "x"))
        assertFalse(root.take(listOf("a", "x")))
        assertEquals("\"list\" holds a single value in this file. Remove it first.", assertThrows(UserException::class.java) { root.put(listOf("list", "x"), JsonValue.of(1)) }.message)
        listOf("b", "n", "f", "z").forEach { assertTrue(root.take(listOf("a", it))) }
        assertFalse(root.has("a"))
    }

    @Test
    fun `shows a value on several lines`() {
        assertEquals("{\n  \"a\": [\n    1,\n    {}\n  ],\n  \"b\": \"ü\"\n}", JsonNode.parse("""{"a":[1,{}],"b":"ü"}""").toReadableText())
        assertEquals("[]", JsonNode.parse(" [ ] ").toReadableText())
        assertEquals("5", JsonNode.parse("5").toReadableText())
        val error = assertThrows(FormatException::class.java) { JsonNode.parse("abc") }
        assertEquals("The text is not valid JSON. Line 1, column 1: ${JsonReader.NO_VALUE}", error.message)
    }
}
