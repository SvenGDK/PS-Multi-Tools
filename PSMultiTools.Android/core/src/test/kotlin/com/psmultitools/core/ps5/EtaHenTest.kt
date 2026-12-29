package com.psmultitools.core.ps5

import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.net.TestFtpServer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

class EtaHenTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val server = TestFtpServer()
    private val log = ArrayList<String>()
    private val operation = Operation { log += it }
    private val values = Ps5Samples.values
    private val editor by lazy { newEditor() }

    @After
    fun close() = server.close()

    private fun newEditor() = EtaHenEditor(ConsoleBackups(DiskFolder(File(temporary.root, "backups")), temporary.root), DiskFolder(File(temporary.root, "copies")))

    private fun errorOf(block: () -> Unit): String = assertThrows(UserException::class.java) { block() }.message.orEmpty()

    private fun option(key: String) = EtaHenConfig.options.first { it.key == key }

    private fun item(key: String) = editor.state.value.items.first { it.option.key == key }

    @Test
    fun `changes the file like the desktop program`() {
        for (i in values.samples("etahen")) {
            val config = EtaHenConfig.parse(values["etahen.$i.in"].toByteArray())
            assertEquals(values["etahen.$i.values"], listOf("FTP", "Klog", "StartOption", "last", "unknown").joinToString("|") { config[it] ?: "null" })
            for (change in values["etahen.$i.changes"].split('|')) config[change.substringBefore('=')] = change.substringAfter('=')
            assertEquals(values["etahen.$i.out"], config.toBytes().toString(Charsets.UTF_8))
        }
    }

    @Test
    fun `has the options of the desktop program`() {
        val lines = EtaHenConfig.options.sortedBy { it.key }.map { "${it.group}|${it.key}|${it.label}|${it.kind}|${it.fallback}|${it.choices.joinToString(",")}|${it.minimum}|${it.maximum}|${it.help}" }
        assertEquals(values["etahen.options"], lines.joinToString("\n"))
        assertEquals(36, EtaHenConfig.options.size)
    }

    @Test
    fun `keeps text in other character sets`() {
        val data = "; gr\u00f6\u00dfe\r\n[Settings]\r\nFTP=1\r\n".toByteArray(Charsets.ISO_8859_1)
        val config = EtaHenConfig.parse(data)
        config["FTP"] = "0"
        assertEquals("; gr\u00f6\u00dfe\r\n[Settings]\r\nFTP=0\r\n", config.toBytes().toString(Charsets.ISO_8859_1))
    }

    @Test
    fun `checks numbers`() {
        for (option in EtaHenConfig.options.filter { it.kind == EtaHenOptionKind.Number }) {
            assertNull(EtaHenConfig.check(option, option.minimum.toString()))
            assertNull(EtaHenConfig.check(option, option.maximum.toString()))
            for (text in listOf("", "x", "-1", "1.5", (option.maximum + 1).toString(), "99999999999")) assertTrue(option.key, EtaHenConfig.check(option, text) != null)
        }
    }

    @Test
    fun `loads changes and saves settings`() {
        assertEquals("The console has no /data/etaHEN/config.ini. Start etaHEN once to create the file.", errorOf { editor.load(server.address, operation) })
        val number = EtaHenConfig.options.first { it.kind == EtaHenOptionKind.Number }
        val choice = EtaHenConfig.options.first { it.kind == EtaHenOptionKind.Choice }
        val text = "[Settings]\nFTP=1\nKlog=0\n${number.key}=0${number.minimum}\n${choice.key}=77\nown=x\n"
        server.put(EtaHenConfig.REMOTE_PATH, text)
        editor.load(server.address, operation)
        assertTrue(editor.state.value.isLoaded && editor.state.value.source.startsWith("Loaded from 127.0.0.1 at "))
        assertEquals("No changes", editor.state.value.changeText)
        assertNull(editor.loadQuestion())
        assertEquals("Nothing was changed.", errorOf { editor.save(server.address, operation) })
        assertEquals("Other value (77)", item(choice.key).choices.last())
        assertEquals(choice.choices.size, item(choice.key).index)

        editor.setSwitch(option("FTP"), true)
        editor.setNumber(number, "")
        editor.choose(choice, choice.choices.size)
        assertEquals(0, editor.state.value.changes)
        editor.setSwitch(option("FTP"), false)
        editor.setNumber(number, "abc")
        editor.choose(choice, 1)
        assertEquals("3 changes", editor.state.value.changeText)
        assertEquals("3 changes on this page will be lost.", editor.loadQuestion())
        assertEquals(item(number.key).problem, errorOf { editor.save(server.address, operation) })
        editor.undo(number)
        editor.setSwitch(option("Klog"), true)

        // etaHEN has written something since the file was loaded.
        server.put(EtaHenConfig.REMOTE_PATH, text + "new=1\n")
        val (message, backup) = editor.save(server.address, operation)
        assertEquals("The settings were saved on the console. etaHEN uses them the next time it starts.", message)
        assertEquals("[Settings]\nFTP=0\nKlog=1\n${number.key}=0${number.minimum}\n${choice.key}=1\nown=x\nnew=1\n", server.text(EtaHenConfig.REMOTE_PATH))
        assertEquals("3 etaHEN settings changed", backup!!.reason)
        assertTrue("FTP: 1 -> 0" in log)
        assertEquals(0, editor.state.value.changes)
        assertTrue(editor.state.value.source.startsWith("Saved on 127.0.0.1 at "))

        val copy = newEditor().also { it.loadCopy(" 127.0.0.1 ") }.state.value
        assertTrue(copy.isLoaded && copy.source.startsWith("Safety copy from "))
        assertFalse(copy.items.first { it.option.key == "FTP" }.isOn)
        assertFalse(newEditor().also { it.loadCopy("other") }.state.value.isLoaded)

        assertTrue(editor.restoreQuestion(backup, "console").endsWith("will be written to the PS5 at console."))
        assertEquals("The old settings are back on the console. etaHEN uses them the next time it starts.", editor.restore(backup, server.address, operation))
        assertEquals(text + "new=1\n", server.text(EtaHenConfig.REMOTE_PATH))
        assertTrue(item("FTP").isOn)
    }

    @Test
    fun `creates the file of a new console`() {
        editor.setSwitch(option("Klog"), true)
        val (_, backup) = editor.save(server.address, operation)
        assertNull(backup)
        assertEquals("[Settings]\nKlog=1\n", server.text(EtaHenConfig.REMOTE_PATH))
        assertEquals(listOf("The console has no settings file yet. It will be created.", "Klog: not set -> 1"), log)
        assertEquals("Startup", editor.state.value.groups.first().first)
        assertEquals(36, editor.state.value.groups.sumOf { it.second.size })
        editor.setSwitch(option("Klog"), false)
        editor.setSwitch(option("FTP"), false)
        editor.undoAll()
        assertEquals(0, editor.state.value.changes)
    }
}
