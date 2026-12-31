package com.psmultitools.app

import android.Manifest
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Environment
import android.provider.DocumentsContract
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.psmultitools.app.storage.Documents
import com.psmultitools.core.io.FolderWriter
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.readAll
import com.psmultitools.core.io.walk
import com.psmultitools.core.io.write
import com.psmultitools.core.text.Language
import com.psmultitools.core.text.Texts
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assume.assumeTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

/** Folders that the user has chosen with the system picker. The test gets the access from the system and works in an own folder below Download. */
@RunWith(AndroidJUnit4::class)
class DocumentStorageTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private lateinit var folder: StorageFolder

    /** The messages are English, whatever language the device has. */
    @Before
    fun useEnglish() = Texts.use(Language.English, emptyMap())

    @Before
    fun open() {
        instrumentation.uiAutomation.adoptShellPermissionIdentity(Manifest.permission.MANAGE_DOCUMENTS)
        // The emulator gives this access to tests. On other devices only the user can choose a folder.
        assumeTrue(instrumentation.targetContext.checkSelfPermission(Manifest.permission.MANAGE_DOCUMENTS) == PackageManager.PERMISSION_GRANTED)
        val download = Documents.folder(instrumentation.targetContext, DocumentsContract.buildTreeDocumentUri(Documents.SYSTEM, "primary:Download"))
        folder = download.folder("PS Multi Tools storage test")
    }

    @After
    fun close() {
        if (::folder.isInitialized) folder.delete()
        instrumentation.uiAutomation.dropShellPermissionIdentity()
    }

    private fun write(name: String, text: String): StorageFile = folder.write(name, text.toByteArray())

    private fun read(name: String): String = (folder.find(name) as StorageFile).open().use { it.readAll() }.decodeToString()

    private fun names(): Set<String> = folder.list().mapTo(HashSet()) { it.name }

    @Test
    fun filesAreWrittenReadAndReplaced() {
        assertEquals(5L, write("Größe 日本.txt", "first").size)
        write("Größe 日本.txt", "second one")
        assertEquals("second one", read("Größe 日本.txt"))
        (folder.find("Größe 日本.txt") as StorageFile).replace("x".toByteArray())
        assertEquals("x", read("Größe 日本.txt"))
        (folder.find("Größe 日本.txt") as StorageFile).edit().use { it.write(1, "yz".toByteArray()) }
        assertEquals("xyz", read("Größe 日本.txt"))
        assertEquals(setOf("Größe 日本.txt"), names())
    }

    @Test
    fun anUnfinishedFileLeavesNothing() {
        write("a.bin", "old")
        folder.create("a.bin").use { it.target.write(0, ByteArray(100)) }
        folder.create("b.bin").use { it.target.write(0, ByteArray(100)) }
        assertEquals(setOf("a.bin"), names())
        assertEquals("old", read("a.bin"))
    }

    @Test
    fun aNewNameKeepsTheContent() {
        val renamed = write("Game.iso", "content").rename("Other game (USA).iso") as StorageFile
        assertEquals("Other game (USA).iso", renamed.name)
        assertEquals("content", renamed.open().use { it.readAll() }.decodeToString())
        assertEquals(setOf("Other game (USA).iso"), names())
        assertNull(folder.find("Game.iso"))
    }

    @Test
    fun aNameThatExistsIsRefused() {
        val first = write("first.iso", "1")
        write("Second.iso", "2")
        for (name in listOf("Second.iso", "second.ISO")) assertEquals("$name already exists.", assertThrows(UserException::class.java) { first.rename(name) }.message)
        assertEquals(setOf("first.iso", "Second.iso"), names())
        assertEquals("1", read("first.iso"))
        assertEquals("2", read("Second.iso"))
    }

    @Test
    fun aNameCanChangeOnlyItsCase() {
        val file = write("game.iso", "content").rename("Game.ISO") as StorageFile
        assertEquals(setOf("Game.ISO"), names())
        assertEquals("content", file.open().use { it.readAll() }.decodeToString())
        val inner = folder.folder("games")
        inner.write("a.txt", "a".toByteArray())
        val renamed = inner.rename("GAMES") as StorageFolder
        assertEquals(setOf("Game.ISO", "GAMES"), names())
        assertEquals(listOf("a.txt"), renamed.list().map { it.name })
        renamed.write("b.txt", "b".toByteArray())
        assertEquals(2, renamed.list().size)
    }

    @Test
    fun anotherAppCannotNameAPrivateFile() {
        val context = instrumentation.targetContext
        val own = File(context.filesDir, "private.txt")
        own.writeText("private")
        try {
            for (path in listOf(own.path, "/data/data/${context.packageName}/files/private.txt", "/storage/../${own.path}")) {
                assertThrows(path, UserException::class.java) { Documents.received(context, Uri.fromFile(File(path))) }
            }
        } finally {
            own.delete()
        }
        val shared = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS), "game.pkg")
        for (path in listOf(shared.path, "/sdcard/Download/game.pkg")) assertEquals("game.pkg", Documents.received(context, Uri.fromFile(File(path))).name)
    }

    @Test
    fun theMessageNamesAMissingFile() {
        val file = write("gone.txt", "1")
        folder.find("gone.txt")!!.delete()
        for (use in listOf({ file.open().close() }, { file.edit().close() }, { file.replace(byteArrayOf(2)) })) {
            assertEquals("gone.txt does not exist anymore.", assertThrows(UserException::class.java) { use() }.message)
        }
        assertEquals(emptySet<String>(), names())
    }

    @Test
    fun entriesAreFoundInUpperAndLowerCase() {
        FolderWriter(folder).run {
            write("sce_sys/param.sfo", byteArrayOf(1))
            write("sce_sys/trophy/trophy00.trp", byteArrayOf(2, 3))
        }
        assertEquals("sce_sys", folder.find("SCE_SYS")?.name?.lowercase())
        assertEquals(2, (folder.find("SCE_SYS") as StorageFolder).list().size)
        assertNull(folder.find("missing"))
        assertEquals(listOf("sce_sys", "sce_sys/param.sfo", "sce_sys/trophy", "sce_sys/trophy/trophy00.trp"), folder.walk().map { it.first }.toList())
        assertArrayEquals(byteArrayOf(2, 3), (folder.walk().last().second as StorageFile).open().use { it.readAll() })
        folder.find("sce_sys")!!.delete()
        assertEquals(emptySet<String>(), names())
    }
}
