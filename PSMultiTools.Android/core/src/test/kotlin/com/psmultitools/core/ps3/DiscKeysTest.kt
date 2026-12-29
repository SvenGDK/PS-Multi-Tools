package com.psmultitools.core.ps3

import com.psmultitools.core.discs.Neighbours
import com.psmultitools.core.discs.Samples
import com.psmultitools.core.discs.Samples.attempt
import com.psmultitools.core.discs.Samples.with
import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.parseHex
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class DiscKeysTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val expected = Samples.expected("ps3.txt")
    private val key = "0123456789ABCDEFABCDEF0011223344"

    @Test
    fun `reads keys from a text`() {
        for ((name, value) in expected.filterKeys { it.startsWith("key ") }) {
            val text = name.substring(4).replace("\\t", "\t")
            val wanted = when {
                // Without folders there are no paths of key files.
                "does not exist" in value -> "null ! This is not a disc key. A key has 32 characters from 0 to 9 and A to F."
                else -> value
            }
            assertEquals(name, wanted, "${DiscKeys.parse(text)} ${attempt { DiscKeys.fromInput(text) }}")
        }
    }

    @Test
    fun `reads key files`() {
        for ((line, value) in expected.filterKeys { it.startsWith("keyfile ") }) {
            val (_, name, hex, size) = line.split(' ')
            assertEquals(line, value, attempt { DiscKeys.readFile(DiskFile(temporary.root.with(name, parseHex(hex)!!.copyOf(size.toInt())))) })
        }
    }

    @Test
    fun `reads the table with the keys`() {
        val table = DiskFile(temporary.root.with("dkeydb.html", Samples.resource("ps3/dkeydb.html")))
        assertEquals(expected["table"], DiscKeys.readTable(table).joinToString("\n") { "${it.titleId}|${it.name}|${it.size}|${it.key}" })
        for ((line, value) in expected.filterKeys { it.startsWith("find ") }) {
            val (name, id, size) = line.substring(5).split('|')
            if (name in listOf("a.iso", "d.iso")) continue
            val found = DiscKeys.find(DiskFile(temporary.root.with(name, ByteArray(0))), Neighbours.None, id, size.toLong(), table = table)
            assertEquals(line, value, if (found == null) "null" else "${found.key} ${found.source}")
        }
    }

    @Test
    fun `finds key files next to the image and in other folders`() {
        val root = temporary.newFolder("games")
        val iso = DiskFile(root.with("Game.iso.0", ByteArray(0)))
        val other = temporary.newFolder("keys")
        fun find() = DiscKeys.find(iso, Neighbours(DiskFolder(root)), "BLES01234", 1, DiskFolder(other), null)
        assertNull(find())
        other.with("Game.key", Samples.noise(1, 16))
        assertEquals("Game.key", find()?.source?.takeLast(8))
        root.with("REDKEY/Game.dkey", key.lowercase().toByteArray())
        assertEquals(key, find()?.key)
        // A damaged file does not hide the good one.
        root.with("Game.dkey", "nothing".toByteArray())
        assertEquals(key, find()?.key)
        root.with("Game.key", Samples.noise(2, 16))
        assertEquals("Game.key", find()?.source?.takeLast(8))
    }
}
