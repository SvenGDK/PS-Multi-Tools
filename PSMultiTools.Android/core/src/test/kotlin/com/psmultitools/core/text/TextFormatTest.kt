package com.psmultitools.core.text

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class TextFormatTest {
    private val text = "[Settings]\nName=Gerät 日本語 \uD83C\uDFAE\nFTP=1"

    private fun bytes(vararg values: Int): ByteArray = ByteArray(values.size) { values[it].toByte() }

    private fun checkKept(data: ByteArray, expected: String, name: String) {
        val (read, format) = TextFormat.read(data)!!
        assertEquals(expected, read)
        assertEquals(name, format.name)
        assertArrayEquals(data, format.write(read))
    }

    @Test
    fun `every encoding comes back byte for byte`() {
        checkKept(text.toByteArray(), text, "UTF-8")
        checkKept(bytes(0xEF, 0xBB, 0xBF) + text.toByteArray(), text, "UTF-8")
        checkKept(bytes(0xFF, 0xFE) + text.toByteArray(Charsets.UTF_16LE), text, "UTF-16LE")
        checkKept(bytes(0xFE, 0xFF) + text.toByteArray(Charsets.UTF_16BE), text, "UTF-16BE")
        checkKept("Größe=1\n".toByteArray(Charsets.ISO_8859_1), "Größe=1\n", "ISO 8859-1")
        checkKept(ByteArray(0), "", "UTF-8")
    }

    @Test
    fun `the editor sees simple line ends and the file keeps its own`() {
        checkKept("a\r\nb\r\n".toByteArray(), "a\nb\n", "UTF-8")
        val (_, format) = TextFormat.read("a\r\nb".toByteArray())!!
        assertEquals("a\r\nb\r\nc", String(format.write("a\nb\nc")))
        assertEquals("a\r\nb", String(format.toUtf8().write("a\nb")))
    }

    @Test
    fun `mixed line ends stay as they are`() {
        for (mixed in listOf("a\r\nb\nc", "a\rb\r\nc", "a\r\nb\r", "a\rb")) checkKept(mixed.toByteArray(), mixed, "UTF-8")
    }

    @Test
    fun `a file with zeros is no text`() {
        assertNull(TextFormat.read(bytes(0x7F, 0x45, 0x4C, 0x46, 2, 1, 1, 0, 0)))
    }

    @Test
    fun `it names the first character that the encoding does not have`() {
        val (_, latin) = TextFormat.read("Größe".toByteArray(Charsets.ISO_8859_1))!!
        assertNull(latin.missingIn("Übergröße ÿ"))
        assertEquals("€", latin.missingIn("5 € für 日本"))
        assertEquals("\uD83C\uDFAE", latin.missingIn("Spiel \uD83C\uDFAE"))
        assertNull(latin.toUtf8().missingIn(text))
        assertNull(TextFormat.read(text.toByteArray())!!.second.missingIn(text))
    }
}
