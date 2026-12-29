package com.psmultitools.core.ps5

import com.psmultitools.core.TestValues
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.JsonText
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.fileAt
import com.psmultitools.core.io.readAll
import com.psmultitools.core.net.ConsoleFtp
import com.psmultitools.core.net.TestFtpServer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.time.OffsetDateTime
import java.time.ZoneId

class ConsoleBackupTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val root get() = File(temporary.root, "backups")
    private val backups get() = ConsoleBackups(DiskFolder(root), temporary.root)
    private val values = TestValues("ps5/reference.txt")

    @Test
    fun `reads a backup of the desktop program and writes the same form`() {
        val file = File(root, values["backup.folder"] + "/backup.json")
        assertTrue(file.parentFile!!.mkdirs())
        file.writeText(values["backup.json"])
        val backup = backups.list("ps5.test").single()
        assertEquals("192.168.1.20", backup.host)
        assertEquals("a \"test\" ä", backup.reason)
        assertEquals(listOf(BackupFile("user/param.json", "/user/appmeta/PPSA01650/param.json"), BackupFile("app.db", "/system_data/priv/mms/app.db", true)), backup.files)
        val date = Regex("\"date\": \"(.*?)\"").find(values["backup.json"])!!.groupValues[1]
        assertEquals(OffsetDateTime.parse(date).atZoneSameInstant(ZoneId.systemDefault()).toLocalDateTime(), backup.date)

        val own = backups.create(backup.host, backup.tool, backup.reason)
        own.add("user/param.json", "/user/appmeta/PPSA01650/param.json", "{}".toByteArray())
        own.register("app.db", "/system_data/priv/mms/app.db", isDatabase = true)
        val text = own.folder.fileAt("backup.json")!!.open().use { it.readAll() }.toString(Charsets.UTF_8)
        fun withoutDate(json: String) = JsonText.parse(json.replace(Regex("\"date\": \".*?\""), "\"date\": \"\""))
        assertEquals(withoutDate(values["backup.json"]), withoutDate(text))
        assertTrue(own.folder.location, Regex("PS5 192\\.168\\.1\\.20/\\d{4}-\\d\\d-\\d\\d \\d\\d-\\d\\d-\\d\\d$").containsMatchIn(own.folder.location.replace('\\', '/')))
    }

    @Test
    fun `lists the backups of a tool`() {
        assertEquals(emptyList<ConsoleBackup>(), backups.list("a"))
        assertEquals("There is no backup yet. One is made before every change.", ConsoleBackups.helpFor(emptyList()))
        val first = backups.create("one", "a", "first").also { it.add("x", "/x", ByteArray(1)) }
        Thread.sleep(5)
        val second = backups.create("one", "a", "second").also { it.add("x", "/x", ByteArray(1)) }
        assertNotEquals(first.folder.location, second.folder.location)
        backups.create("two", "b", "other tool").add("x", "/x", ByteArray(1))
        assertNull(backups.create("two", "a", "empty").find("x"))
        val damaged = listOf("", "{", "[]", "{\"tool\":\"a\",\"date\":\"yesterday\",\"files\":[{\"name\":\"x\",\"remotePath\":\"/x\"}]}", "{\"tool\":\"a\",\"date\":\"2026-01-01T00:00:00\",\"files\":[1,{}]}")
        damaged.forEachIndexed { i, text -> File(root, "PS5 two/$i").also { it.mkdirs() }.resolve("backup.json").writeText(text) }
        val found = backups.list("a")
        assertEquals(listOf("second", "first"), found.map { it.reason })
        assertTrue(found[0].title.endsWith(", second"))
        assertTrue(found[0].label.endsWith(", second (one)"))
        assertEquals("The original files from before the change.", ConsoleBackups.helpFor(found))
    }

    @Test
    fun `writes files back to the console`() {
        val operation = Operation()
        val backup = backups.create("console", "a", "test")
        backup.add("user/param.json", "/user/param.json", "old 1".toByteArray())
        backup.add("system/param.json", "/system/param.json", "old 2".toByteArray())
        backup.add("system/param.json", "/system/param.json", "old 3".toByteArray())
        assertEquals(2, backup.files.size)
        TestFtpServer().use { server ->
            server.put("/user/param.json", "new").put("/system/param.json", "new")
            ConsoleFtp.connect(server.address, operation).use { ftp ->
                backup.restore(ftp, operation)
                assertEquals("old 1", server.text("/user/param.json"))
                assertEquals("old 3", server.text("/system/param.json"))

                server.put("/user/param.json", "new")
                assertTrue(File(backup.folder.location, "system/param.json").delete())
                val error = assertThrows(UserException::class.java) { backup.restore(ftp, operation) }
                assertEquals("The backup is incomplete: ${backup.folder.location}/system/param.json is missing.", error.message)
                assertEquals("new", server.text("/user/param.json"))
            }
        }
    }

    @Test
    fun `finds nothing outside of its folder`() {
        val backup = backups.create("console", "a", "test")
        File(temporary.root, "secret").writeText("x")
        for (name in listOf("../../../secret", "/secret", "C:/secret", "..")) {
            val found = runCatching { backup.find(name) }
            assertTrue(name, found.isFailure && found.exceptionOrNull() is UserException || found.getOrNull() == null)
        }
    }
}
