package com.psmultitools.core.io

import com.psmultitools.core.TestValues
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class IniFileTest {
    private val values = TestValues("ps5/reference.txt")

    @Test
    fun `reads and changes a file like the desktop program`() {
        val ini = IniFile.parse(values["ini.in"])
        assertEquals(values["ini.sections"], ini.sections.joinToString("|"))
        assertEquals(values["ini.first"], ini.entries("first").joinToString("|") { "${it.first}=${it.second}" })
        assertEquals(values["ini.values"], listOf("" to "TOP", "First" to "a", "first" to "B", "Second" to "x", "Empty" to "last").joinToString("|") { (section, key) -> ini[section, key] ?: "null" })
        ini["First", "a"] = "changed"
        ini["First", "new"] = "after"
        ini["Second", "s"] = "in second"
        ini["Third", "t"] = "3"
        ini["", "top"] = null
        ini["", "root"] = "r"
        ini["Empty", "missing"] = null
        assertEquals(values["ini.out"], ini.toString())
    }

    @Test
    fun `writes another separator`() {
        val ini = IniFile(" = ")
        ini["A", "x"] = "1"
        ini["B", "y"] = "2"
        assertEquals(values["ini.spaced"], ini.toString())
        assertNull(ini["A", "y"])
        assertNull(ini["C", "x"])
    }
}
