package com.psmultitools.core.builder

import com.psmultitools.core.extract.Ps5Image
import com.psmultitools.core.io.Operation
import com.psmultitools.core.media.MemoryFile
import com.psmultitools.core.media.MemoryFolder
import com.psmultitools.core.media.bytes
import com.psmultitools.core.packages.CheckState
import com.psmultitools.core.packages.Ps5Executables
import com.psmultitools.core.packages.Ps5ImageContent
import com.psmultitools.core.packages.Ps5Package
import com.psmultitools.core.packages.Ps5PackageCheck
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Builds packages with real encryption and reads them with the parts of the app that check and extract packages of any program. */
class PackageReadingTest {
    private class Content(private val image: Ps5Image) : Ps5ImageContent {
        override val paths: List<String> get() = image.files.map { it.path }

        override fun readStart(path: String, count: Int): ByteArray = image.readFile(path, Operation()).let { it.copyOf(minOf(count, it.size)) }

        override fun close() = image.close()
    }

    @Test
    fun `a packed application can be checked and extracted`() = check("sizes", Ps5PackageOptions())

    @Test
    fun `an application that is not packed can be checked and extracted`() = check("sizes", Ps5PackageOptions(isPacked = false))

    @Test
    fun `mixed data comes back as it was`() = check("mixed", Ps5PackageOptions())

    @Test
    fun `an add-on can be checked and extracted`() = check("addon-key", Ps5PackageOptions(PASSCODE, isAddOn = true, entitlementKey = "00112233445566778899aabbccddeeff"))

    /** Builds a sample, checks the package in all ways and compares all files. */
    private fun check(name: String, options: Ps5PackageOptions) {
        val source = BuildData.folderOf(BuildData.case(name))
        val files = Ps5AppFiles.of(source, Operation())
        val target = MemoryFolder()
        val file = Ps5PackageBuilder.build(files, target, "$name.pkg", options, Operation()).file
        assertEquals(setOf("$name.pkg"), target.entries.keys)

        Ps5Package.open(file).use { pack ->
            assertEquals(CONTENT_ID, pack.contentId)
            assertEquals("01.002.003", pack.param!!.contentVersion)
            assertTrue(pack.isFakeSigned)
            val report = Ps5PackageCheck.run(pack, CONTENT_ID, withContent = true, Operation()) { Content(Ps5Image.open(file, options.passcode, Operation())) }
            assertEquals(report.lines.joinToString("\n") { "${it.state} ${it.name}: ${it.text}" }, CheckState.Right, report.state)
        }

        Ps5Image.open(file, options.passcode, Operation()).use { image ->
            val expected = files.tree.files.map { it.path }.filter { it != Ps5AppFiles.PARAM } + if (options.isAddOn) emptyList() else listOf("sce_sys/about/right.sprx", "sce_sys/keystone")
            assertEquals(expected.sorted(), image.files.map { it.path })
            val emptyFolders = files.tree.folders.filter { folder -> (expected + files.tree.folders).none { it.startsWith("$folder/") } }
            assertEquals(emptyFolders.sorted(), image.emptyFolders)
            for (sample in files.tree.files.filter { it.path != Ps5AppFiles.PARAM }) {
                val content = image.readFile(sample.path, Operation())
                if (ProgramSigner.hasProgramName(sample.path)) {
                    assertTrue(sample.path, Ps5Executables.canStart(MemoryFile(sample.path, content)))
                } else {
                    assertArrayEquals(sample.path, source.file(sample.path).bytes(), content)
                }
            }
        }
    }

    @Test
    fun `network files need the passcode of the package`() {
        val files = Ps5AppFiles.of(BuildData.folderOf(BuildData.case("passcode")), Operation())
        val file = Ps5PackageBuilder.build(files, MemoryFolder(), "a.pkg", Ps5PackageOptions(PASSCODE), Operation()).file
        Ps5Package.open(file).use { pack ->
            val entry = pack.entries.first { it.name == "nptitle.dat" }
            assertTrue(entry.isEncrypted)
            assertNull(pack.decrypt(entry, Ps5PackageOptions.DEFAULT_PASSCODE))
            assertArrayEquals(files.tree.find("sce_sys/nptitle.dat")!!.read(), pack.decrypt(entry, PASSCODE))
            assertNotNull(pack.entries.firstOrNull { it.name == "license.dat" })
            assertArrayEquals(files.tree.find("sce_sys/snd0.at9")!!.read(), pack.readFile("snd0.at9"))
        }
    }

    private companion object {
        const val CONTENT_ID = "UP9000-PPSA00000_00-PROSPERO00000000"
        const val PASSCODE = "abcdefghijklmnopqrstuvwxyz-_0123"
    }
}
