package com.psmultitools.core.io

import com.psmultitools.core.TestValues
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class ExactJsonTest {
    private val values = TestValues("ps5/reference.txt")

    @Test
    fun `writes the same text as the desktop program`() {
        val samples = values.samples("json")
        assertTrue(samples.size >= 4)
        for (i in samples) {
            val element = ExactJson.parse(values["json.$i.in"], "test")
            assertEquals(values["json.$i.compact"], ExactJson.write(element))
            assertEquals(values["json.$i.spaces"], ExactJson.write(element, "  "))
            assertEquals(values["json.$i.tabs"], ExactJson.write(element, "\t", "\r\n"))
        }
    }

    @Test
    fun `escapes the same characters as the desktop program`() {
        val expected = HashSet<Int>()
        for (range in values["json.escaped"].split(',')) expected += range.substringBefore('-').toInt(16)..range.substringAfter('-').toInt(16)
        var newer = 0
        for (code in 0..0xFFFF) {
            val c = code.toChar()
            if (c.isSurrogate()) continue
            val isEscaped = ExactJson.write(JsonPrimitive(c.toString())).length != 3
            // The two systems know different versions of Unicode, so only one of them may know the character.
            if (isEscaped != code in expected && c.category == CharCategory.UNASSIGNED == isEscaped) newer++
            else assertEquals("%04X".format(code), code in expected, isEscaped)
        }
        assertTrue("$newer characters differ", newer < 300)
        assertEquals("\"\\uD83D\\uDE00 \\uFFFD\"", ExactJson.write(JsonPrimitive("\uD83D\uDE00 \uD83D")))
    }

    @Test
    fun `keeps numbers and the order of names`() {
        val text = """{"z":1.50,"a":-0,"big":123456789012345678901234567890,"e":1E+2,"text":"1.50","n":null}"""
        val root = ExactJson.parse(text, "test") as JsonObject
        assertEquals(listOf("z", "a", "big", "e", "text", "n"), root.keys.toList())
        assertEquals(JsonNull, root["n"])
        assertEquals(text, ExactJson.write(root))
    }

    @Test
    fun `names the line of an error`() {
        val damaged = listOf(
            "" to 1, "{" to 1, "{\n\"a\": \n" to 3, "{\"a\":1}}" to 1, "{\"a\":1\n,\n\"a\":2}" to 3, "[1,\n2,\nx]" to 3, "[01]" to 1, "[1.]" to 1, "[+1]" to 1, "[NaN]" to 1, "\"\\x\"" to 1, "\"\\u12g4\"" to 1,
            "\"\\u12" to 1, "\"a\nb\"" to 1, "{a:1}" to 1, "{\"a\" 1}" to 1, "[1 2]" to 1, "[,]" to 1, "{\"a\":1}\n/* open" to 2, "tru" to 1, "[1]\u0000x" to 1, "'a'" to 1, "/" to 1,
        )
        for ((text, line) in damaged) {
            val error = assertThrows(text, FormatException::class.java) { ExactJson.parse(text, "a.json") }
            assertEquals(text, "The data in a.json cannot be read. Check line $line.", error.message)
        }
        assertEquals("[[1]]", ExactJson.write(ExactJson.parse("// note\n[ [1 /* one */, ], ] // end", "test")))
    }

    @Test
    fun `refuses a very deep text`() {
        ExactJson.parse("[".repeat(64) + "]".repeat(64), "test")
        for (text in listOf("[".repeat(65) + "]".repeat(65), "[".repeat(1_000_000), "{\"a\":".repeat(100_000))) {
            assertThrows(FormatException::class.java) { ExactJson.parse(text, "test") }
        }
    }
}
