package com.psmultitools.core.packages

import com.psmultitools.core.formats.SfoChecks
import com.psmultitools.core.formats.SfoFile
import com.psmultitools.core.formats.SfoPresets
import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.fileAt
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** Compares small functions with values that the desktop version has written: the input, a vertical line and the result. */
class PackageValuesTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val values = TestData.sections("values.txt")

    private fun lines(name: String): List<List<String>> = values.getValue(name).trimEnd('\n').lines().map { line -> line.split('|').map { plain(it) } }

    private fun plain(text: String): String = Regex("""\\(.)""").replace(text) { if (it.groupValues[1] == "n") "\n" else if (it.groupValues[1] == "0") "\u0000" else it.groupValues[1] }

    private fun ps5Package() = Ps5Package.open(MemorySource(TestData.read("ps5.pkg")), "ps5.pkg")

    @Test
    fun `knows the names of all entries`() {
        val ps4 = lines("names of PS4")
        assertEquals(ps4.map { it[1] }, ps4.map { EntryNames.ofPs4(it[0].toLong(16)) })
        val ps5 = lines("names of PS5")
        assertEquals(ps5.map { it[1] }, ps5.map { EntryNames.ofPs5(it[0].toLong(16)) })
        // No other number up to the end of the tables has a name.
        assertEquals(ps4.size, (0L..0x3000L).count { EntryNames.ofPs4(it) != null })
        val largest = ps5.maxOf { it[0].toLong(16) }
        assertEquals(ps5.map { it[0].toLong(16) }.toSet(), (0L..largest + 0x100).filter { EntryNames.ofPs5(it) != null }.toSet() - (EXTRA_NAMES - ps5.map { it[0].toLong(16) }.toSet()))
        for (id in listOf(-1L, 0xFFFFFFFFL)) {
            assertNull(EntryNames.ofPs4(id))
            assertNull(EntryNames.ofPs5(id))
        }
    }

    @Test
    fun `finds the region of a package`() {
        for ((contentId, titleId, region) in lines("regions")) assertEquals("$contentId $titleId", region, PackageRegions.of(contentId, titleId))
    }

    @Test
    fun `reads the parts of a content ID`() {
        for ((contentId, titleId, region, npTitleId) in lines("content ids")) {
            assertEquals(contentId, titleId, Ps5ParamInfo.titleIdOf(contentId))
            assertEquals(contentId, region, Ps5ParamInfo.regionOf(contentId))
            assertEquals(contentId, npTitleId, NpPackage.titleIdOf(contentId))
        }
    }

    @Test
    fun `writes the numbers of a firmware`() {
        for ((version, text) in lines("firmware")) assertEquals(version, text, Ps5ParamInfo.firmwareText(version))
        assertEquals("", Ps5ParamInfo.firmwareText("0x+900"))
    }

    @Test
    fun `names the categories of an app`() {
        for ((category, text) in lines("categories")) assertEquals(text, Ps5ParamInfo.describeCategory(category.toLong()))
    }

    @Test
    fun `creates the same parameter files`() {
        val expected = lines("presets")
        assertEquals(expected.map { it[0] }, SfoPresets.all.map { it.name })
        assertEquals(expected.map { it[1] }, SfoPresets.all.map { it.console.name })
        assertEquals(expected.map { it[2] }, SfoPresets.all.map { Dump.hash(it.create().toBytes()) })
    }

    @Test
    fun `finds wrong values of parameters`() {
        for ((key, value, result) in lines("checks")) {
            val sfo = SfoFile()
            sfo.set("TITLE_ID", "CUSA00001", 12)
            sfo.set("NUMBER", 1)
            sfo.set(key, value)
            assertEquals("$key $value", result, SfoChecks.check(sfo, key) ?: "null")
        }
        val sfo = SfoFile().apply { set("VERSION", 1) }
        assertNull(SfoChecks.check(sfo, "VERSION"))
        assertNull(SfoChecks.check(sfo, "TITLE"))
    }

    @Test
    fun `reads the configuration of a package`() {
        for ((xml, result) in lines("configurations")) {
            val actual = Dump.attempt {
                Ps5PackageTables.parse(xml).joinToString("") { table -> "[${table.title}: ${table.columns.joinToString(", ")}] ${table.rows.joinToString(" / ") { it.joinToString(", ") }} " }
            }
            assertEquals(xml, result, actual)
        }
        assertThrows(FormatException::class.java) { Ps5PackageTables.parse("") }
    }

    @Test
    fun `reads the parameters of an app`() {
        for ((json, result) in lines("parameters")) {
            val actual = Dump.attempt {
                val param = Ps5ParamInfo.parse(json)
                listOf(
                    param.title, param.titleId, param.contentId, param.conceptId, param.contentVersion, param.masterVersion, param.sdkVersion, param.requiredFirmware, param.drmType, param.deeplinkUri,
                    param.category?.toString() ?: "none", param.categoryText,
                ).joinToString(", ")
            }
            assertEquals(json, result, actual)
        }
    }

    @Test
    fun `writes the parameters of an app`() {
        val json = checkNotNull(ps5Package().use { it.param }).toJson()
        assertEquals(values.getValue("json").trimEnd(), json)
    }

    @Test
    fun `decrypts entries with the passcode`() {
        ps5Package().use { pack ->
            for ((name, digit, result) in lines("decrypted")) {
                val entry = checkNotNull(pack.find(name)) { name }
                assertEquals("$name $digit", result, Dump.hash(pack.decrypt(entry, digit.repeat(32))))
            }
        }
    }

    @Test
    fun `saves the installation data`() {
        val target = DiskFolder(temporary.root)
        ps5Package().use { pack ->
            val expected = lines("supplement")
            assertEquals(expected[0][1].toInt(), pack.extractSupplement(target, Operation()))
            for ((path, saved, read) in expected.drop(1)) {
                assertEquals(path, saved, Dump.hash((target.fileAt(path) as DiskFile).file.readBytes()))
                assertEquals(path, read, Dump.hash(pack.readSupplement(path)))
            }
            assertNull(pack.readSupplement("common/etc/missing.xml"))
            assertNull(pack.readSupplement("common/etc/pfsimage.xml", maxSize = 100))
        }
    }

    @Test
    fun `finds the sections of a program file`() {
        val expected = lines("sections")
        PbpFile.open(MemorySource(TestData.read("EBOOT.PBP")), "EBOOT.PBP").use { file ->
            assertEquals(expected, file.sections.map { listOf(it.name, it.offset.toString(), it.size.toString()) })
        }
    }

    private companion object {
        /** The desktop class for packages gives this entry its name, not the table of the library. */
        val EXTRA_NAMES = setOf(EntryNames.IMAGE_DIGESTS)
    }
}
