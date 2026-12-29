package com.psmultitools.core.updates

import com.psmultitools.core.io.UserException
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class UpdateCheckTest {
    private fun find(own: String, list: String?): NewVersion? = UpdateCheck.find(own, null) { _, _ -> list }

    @Test
    fun `compares versions by their numbers`() {
        for ((newer, older) in listOf("17.0.1" to "17.0.0", "17.10" to "17.9.9", "18" to "17.99", "17.0.0.1" to "17.0", " 17.1 " to "17.0", "17.0.0" to "16.9.9-test", "1.0" to "unknown")) {
            assertTrue("$newer $older", UpdateCheck.isNewer(newer, older))
            assertFalse("$older $newer", UpdateCheck.isNewer(older, newer))
        }
        for ((a, b) in listOf("17.1" to "17.1.0", "17.0.0" to "17.0.0", "17.1.0" to "17.1.0-test")) assertFalse(UpdateCheck.isNewer(a, b) || (UpdateCheck.isNewer(b, a)))
        for (damaged in listOf("", "x", "17.x", "17..1", "-17.1", "17.1.2.3.4", "99999999999", "\u0661\u0668.0")) assertFalse(damaged, UpdateCheck.isNewer(damaged, "1.0"))
    }

    @Test
    fun `finds a newer version in the list`() {
        val list = """{ "version": "17.1.0", "notes": " New: Android \n", "packages": { "win-x64": { "url": "https://example.invalid/win.zip" }, "android": { "url": "https://example.invalid/app.apk", "sha256": "00" } } }"""
        assertEquals(NewVersion("17.1.0", "New: Android", "https://example.invalid/app.apk"), find("17.0.0", list))
        assertNull(find("17.1.0", list))
        assertNull(find("17.2.0", list))
    }

    @Test
    fun `a version without a file for Android is no update`() {
        val list = """{ "version": "17.1.0", "packages": { "win-x64": { "url": "https://example.invalid/win.zip" }, "android": { "url": "https://example.invalid/app.apk" } } }"""
        assertEquals("https://example.invalid/app.apk", find("1.0.0", list)?.file)
        assertNull(find("1.0.0", """{ "version": "17.1.0" }"""))
        assertNull(find("1.0.0", list.replace("\"android\"", "\"other\"")))
        assertNull(find("1.0.0", list.replace("https://example.invalid/app", "http://example.invalid/app")))
        assertNull(find("1.0.0", list.replace("\"android\": {", "\"android\": 5, \"x\": {")))
    }

    @Test
    fun `says what is wrong with the list`() {
        assertEquals("The version information is not available.", assertThrows(UserException::class.java) { find("17.0.0", null) }.message)
        for (damaged in listOf("", "{", "[]", "{}", """{ "version": "new" }""", "<html></html>")) {
            assertEquals(damaged, "The version information is damaged.", assertThrows(UserException::class.java) { find("17.0.0", damaged) }.message)
        }
    }

    @Test
    fun `asks for the list of the project`() {
        val asked = mutableListOf<String>()
        UpdateCheck.find("17.0.0", null) { url, _ -> asked += url; """{ "version": "1.0" }""" }
        assertEquals(listOf("https://raw.githubusercontent.com/SvenGDK/PS-Multi-Tools/main/LatestBuild.json"), asked)
    }
}
