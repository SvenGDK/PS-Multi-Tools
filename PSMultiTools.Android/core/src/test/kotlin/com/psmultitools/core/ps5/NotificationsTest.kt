package com.psmultitools.core.ps5

import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.TestDatabase
import com.psmultitools.core.io.UserException
import com.psmultitools.core.net.TestFtpServer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

class NotificationsTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val server = TestFtpServer()
    private val log = ArrayList<String>()
    private val operation = Operation { log += it }
    private val values = Ps5Samples.values
    private val editor by lazy { NotificationEditor(ConsoleBackups(DiskFolder(File(temporary.root, "backups")), temporary.newFolder("cache")), NotificationBookmark("Host", "http://192.168.1.2/")) }

    @Before
    fun register() = TestDatabase.register()

    @After
    fun close() = server.close()

    private fun errorOf(block: () -> Unit): String = assertThrows(UserException::class.java) { block() }.message.orEmpty()

    private fun putSample(name: String = "notification.new", path: String = NotificationDatabase.REMOTE_PATH) {
        val file = File(temporary.root, "sample.db")
        server.put(path, Ps5Samples.database(name, file).readBytes())
        assertTrue(file.delete())
    }

    @Test
    fun `writes the same text as the desktop program`() {
        assertEquals(values["notification.link"], NotificationDatabase.notification("Debug settings", listOf(NotificationBookmark("Open", "pssettings:play?function=debug_settings")), false))
        assertEquals(values["notification.special"], NotificationDatabase.notification("Größe \"A\" \\ <b> 😀", listOf(NotificationBookmark("Öffnen", "https://example.org/?a=1&b='2'")), false))
        assertEquals(values["notification.browser"], NotificationDatabase.notification("Web browser", listOf(NotificationBookmark("One", "https://one.example/"), NotificationBookmark("Two", "https://two.example/")), true))
    }

    @Test
    fun `changes both layouts like the desktop program`() {
        for (name in listOf("notification.old", "notification.new")) {
            val file = Ps5Samples.compare(name, temporary.root) { database, _ ->
                NotificationDatabase.addLink(database, listOf(268435456, 268435457), "Debug", "pssettings:play")
                NotificationDatabase.addBrowser(database, listOf(268435456), listOf(NotificationBookmark("One", "https://one.example/")))
                NotificationDatabase.remove(database, 9)
            }
            val lines = ConsoleDatabase.read(file) { database -> NotificationDatabase.list(database).map { "${it.id}|${it.user}|${it.text}|${it.address}" } + NotificationDatabase.users(database).joinToString("|") }
            assertEquals(values["$name.list"], lines.joinToString("\n"))
        }
    }

    @Test
    fun `refuses unknown layouts`() {
        fun problem(columns: String): String {
            val file = TestDatabase.create(File(temporary.root, "unknown.db"), "CREATE TABLE notification ($columns)")
            return errorOf { ConsoleDatabase.change(file) { NotificationDatabase.addLink(it, listOf(1), "a", "b:") } }.also { file.delete() }
        }
        val known = "id, user_id, " + (2..15).joinToString(", ") { "c$it" }
        assertEquals("The firmware of this console stores notifications in an unknown way (2 columns). Nothing was changed.", problem("id, user_id"))
        assertEquals("The firmware of this console stores notifications in an unknown way (16 columns). Nothing was changed.", problem(known.replace("user_id", "other")))
        assertEquals("The firmware of this console needs a value in the unknown column more. Nothing was changed.", problem("$known, title_icon, more NOT NULL"))
        val file = TestDatabase.create(File(temporary.root, "empty.db"), "CREATE TABLE a (b)", "CREATE TABLE notification ($known, more NOT NULL DEFAULT 1)")
        assertEquals("The notification does not exist anymore.", errorOf { ConsoleDatabase.change(file) { NotificationDatabase.remove(it, 5) } })
        assertEquals("Choose a user first.", errorOf { ConsoleDatabase.change(file) { NotificationDatabase.addLink(it, emptyList(), "a", "b:") } })
        assertEquals("Add at least one page for the web browser.", errorOf { ConsoleDatabase.change(file) { NotificationDatabase.addBrowser(it, listOf(1), emptyList()) } })
        ConsoleDatabase.change(file) { NotificationDatabase.addLink(it, listOf(1), "a", "b:") }
        val other = TestDatabase.create(File(temporary.root, "other.db"), "CREATE TABLE a (b)")
        assertEquals("The file contains no notifications. Choose the notification2.db of a PS5.", errorOf { ConsoleDatabase.read(other) { NotificationDatabase.list(it) } })
    }

    @Test
    fun `has all links of the desktop program`() {
        assertEquals(99, NotificationDatabase.actions.size)
        assertEquals(NotificationDatabase.actions.toSet().size, NotificationDatabase.actions.size)
        assertTrue(NotificationDatabase.readyLinks.isNotEmpty() && NotificationDatabase.readyLinks.all { ':' in it.url && ' ' !in it.url && it.name.isNotBlank() })
    }

    @Test
    fun `adds and removes notifications on a console`() {
        putSample()
        editor.load(server.address, operation)
        val state = editor.state.value
        assertEquals(listOf("All users", "User 10000000 (268435456)", "User 10000001 (268435457)"), state.users.map { it.label })
        assertEquals("3 notifications", state.countText)
        assertEquals(listOf(10L, 9L, 7L), state.entries.map { it.id })
        assertEquals(listOf("(no text)", "(unknown format)", "Astro: ready Now"), state.entries.map { it.text })
        assertEquals("Nothing was changed.", errorOf { editor.save(server.address, operation) })

        assertNull(editor.addLink(" Settings ", " pssettings:play "))
        editor.choose(state.users[2])
        editor.add(NotificationBookmark("Second", "pshomeui:main"))
        editor.removePage(editor.state.value.pages[1])
        assertNull(editor.addPage("Page", "https://page.example/"))
        editor.addBrowser()
        editor.remove(state.entries[1])
        editor.remove(state.entries[1])
        editor.remove(state.entries[2])
        editor.takeBack(editor.state.value.changes.last())
        val changes = editor.state.value.changes
        assertEquals(listOf("Settings", "Second", "Web browser", "(unknown format)"), changes.map { it.text })
        assertEquals("pssettings:play. All users", changes[0].detail.replace("All users.", "All users"))
        assertEquals("4 changes will be written to the PS5 at console. Notifications that arrive at that moment can be lost.", editor.saveQuestion("console"))
        log.clear()
        val done = editor.save(server.address, operation)
        assertEquals("The notifications were written. Open the notifications on the PS5. If they have not changed, restart the console.", done.message)
        assertEquals(listOf("Added: Settings", "Added: Second", "Added: Web browser", "Removed: (unknown format)"), log.filter { it.startsWith("Added") || it.startsWith("Removed") })
        assertEquals(emptyList<PendingChange>(), editor.state.value.changes)
        assertEquals(listOf("Web browser", "Second", "Settings", "Settings", "(no text)", "Astro: ready Now"), editor.state.value.entries.map { it.text })
        assertEquals(listOf("http://192.168.1.2/", "pshomeui:main", "pssettings:play", "pssettings:play", "", "psgm:play"), editor.state.value.entries.map { it.address })

        assertTrue(editor.restoreQuestion(done.backup, "console").contains(done.backup.title))
        assertEquals("The old notifications are back. Open the notifications on the PS5. If they have not changed, restart the console.", editor.restore(done.backup, server.address, operation))
        editor.load(server.address, operation)
        assertEquals(listOf(10L, 9L, 7L), editor.state.value.entries.map { it.id })
    }

    @Test
    fun `leaves out a notification that is gone already`() {
        putSample()
        editor.load(server.address, operation)
        editor.remove(editor.state.value.entries[0])
        editor.remove(editor.state.value.entries[1])
        val file = File(temporary.root, "changed.db").also { it.writeBytes(server.data(NotificationDatabase.REMOTE_PATH)!!) }
        ConsoleDatabase.change(file) { NotificationDatabase.remove(it, 10) }
        server.put(NotificationDatabase.REMOTE_PATH, file.readBytes())
        editor.save(server.address, operation)
        assertTrue("(no text): the notification is already gone." in log)
        assertEquals(listOf(7L), editor.state.value.entries.map { it.id })
    }

    @Test
    fun `finds the users in the older file`() {
        assertEquals("The console has no ${NotificationDatabase.REMOTE_PATH}.", errorOf { editor.load(server.folder("/system_data").address, operation) })
        val file = File(temporary.root, "empty.db")
        server.put(NotificationDatabase.REMOTE_PATH, TestDatabase.create(file, values.lines("db.notification.new.sql")[0]).readBytes())
        assertEquals("No user has notifications yet. Take a screenshot on the console, which creates one, and load again.", errorOf { editor.load(server.address, operation) })
        putSample("notification.old", NotificationDatabase.OLD_REMOTE_PATH)
        editor.load(server.address, operation)
        assertEquals(listOf(null, 268435456L, 268435457L), editor.state.value.users.map { it.id })
        assertEquals("0 notifications", editor.state.value.countText)
    }

    @Test
    fun `checks own links`() {
        assertEquals("Enter a name and an address.", editor.addLink("", "a:b"))
        assertEquals("The address needs a scheme such as pssettings: or https:, and no spaces.", editor.addLink("a", "b"))
        assertEquals("The address needs a scheme such as pssettings: or https:, and no spaces.", editor.addLink("a", "b: c"))
        assertEquals("This address needs a value at its end, for example a title ID.", editor.addLink("a", "psgm:play?id="))
        assertEquals("Enter a name and an address that starts with http:// or https://.", editor.addPage("a", "ftp://x"))
        assertTrue(editor.addresses("PSSETTINGS").isNotEmpty() && editor.addresses("PSSETTINGS").all { it.startsWith("pssettings") })
        assertEquals(99, editor.addresses().size)
    }
}
