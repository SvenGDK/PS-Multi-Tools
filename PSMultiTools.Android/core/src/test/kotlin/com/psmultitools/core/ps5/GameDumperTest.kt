package com.psmultitools.core.ps5

import com.psmultitools.core.Outcome
import com.psmultitools.core.OutcomeState
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.net.TestFtpServer
import com.psmultitools.core.net.TestTcpServer
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.util.concurrent.CancellationException

class GameDumperTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val server = TestFtpServer()
    private val log = ArrayList<String>()
    private val operation = Operation { log += it }
    private val output get() = DiskFolder(File(temporary.root, "output"))

    @After
    fun close() = server.close()

    private fun errorOf(block: () -> Unit): String = assertThrows(UserException::class.java) { block() }.message.orEmpty()

    private fun files(folder: File) = folder.walk().filter { it.isFile }.map { it.relativeTo(folder).path.replace('\\', '/') }.sorted().toList()

    private fun Outcome.folder() = File(files.single().location)

    private fun putGame() {
        val game = "${GameDumper.MOUNT_FOLDER}/PPSA01325-app0"
        server.put("$game/eboot.bin", "program").put("$game/sce_sys/param.json", "{}").put("$game/sce_sys/trophy2/trophy00.ucp", "of the game").put("$game/data/a.bin", ByteArray(100_000)).folder("$game/empty")
            .folder("${GameDumper.MOUNT_FOLDER}/PPSA01325-patch0").put("${GameDumper.MOUNT_FOLDER}/file-app0", "x")
            .put("/system_data/priv/appmeta/PPSA01325/trophy2/npbind.dat", "\u0001NPWR12345_00\u0000NPWR12345_00 NPWR99999_01").put("/system_data/priv/appmeta/PPSA01325/nptitle.dat", "title")
            .put("/user/appmeta/PPSA01325/icon0.png", "icon").put("/user/trophy2/nobackup/conf/NPWR12345_00/TROPHY.UCP", "trophies").put("/user/np_uds/nobackup/conf/NPWR12345_00/uds.ucp", "uds")
    }

    @Test
    fun `finds trophy IDs like the desktop program`() {
        val values = Ps5Samples.values
        assertEquals(values["trophies.out"], GameDumper.findTrophyIds(values["trophies.in"].toByteArray(Charsets.ISO_8859_1)).joinToString("|"))
        assertEquals(emptyList<String>(), GameDumper.findTrophyIds(null))
    }

    @Test
    fun `copies the running game and its metadata`() {
        putGame()
        val job = DumpJob(DumpSource.GameAndMetadata, server.address, output = output)
        assertNull(job.question())
        val outcome = job.run(operation)
        assertEquals(OutcomeState.Good, outcome.state)
        val folder = outcome.folder()
        assertEquals("PPSA01325-app0", folder.name)
        assertEquals("Dumps", folder.parentFile!!.name)
        val expected = listOf(
            "data/a.bin", "eboot.bin", "sce_sys/icon0.png", "sce_sys/nptitle.dat", "sce_sys/param.json", "sce_sys/trophy2/TROPHY.UCP", "sce_sys/trophy2/npbind.dat", "sce_sys/trophy2/trophy00.ucp", "sce_sys/uds/uds00.ucp",
        )
        assertEquals(expected, files(folder))
        // The file of the game itself stays.
        assertEquals("of the game", File(folder, "sce_sys/trophy2/trophy00.ucp").readText())
        assertTrue("Running game: PPSA01325-app0" in log && "Trophy ID: NPWR12345_00" in log)

        // Another dump gets its own folder, a continued one the same.
        val second = DumpJob(DumpSource.Game, server.address, output = output).run(operation)
        assertEquals("PPSA01325-app0 (2)", second.folder().name)
        assertEquals(4, files(second.folder()).size)
        log.clear()
        server.commands.clear()
        val third = DumpJob(DumpSource.Game, server.address, output = output, skipsComplete = true).run(operation)
        assertEquals(folder, third.folder())
        assertTrue(server.commands.none { it.startsWith("RETR") })
    }

    @Test
    fun `copies only the metadata`() {
        putGame()
        val target = temporary.newFolder("target")
        val outcome = DumpJob(DumpSource.Metadata, server.address, target = DiskFolder(target), output = output).run(operation)
        assertEquals(target, outcome.folder())
        assertEquals("trophies", File(target, "sce_sys/trophy2/trophy00.ucp").readText())
        assertEquals("uds", File(target, "sce_sys/uds/uds00.ucp").readText())
        val question = DumpJob(DumpSource.Metadata, server.address, target = DiskFolder(target), output = output).question()
        assertEquals("${DiskFolder(target).location} already contains files. Files with the same name are replaced.", question)
        assertNull(DumpJob(DumpSource.Game, server.address, target = DiskFolder(target), output = output, skipsComplete = true).question())
        assertNull(DumpJob(DumpSource.Game, server.address, target = DiskFolder(temporary.newFolder("empty")), output = output).question())
        server.folder("${GameDumper.MOUNT_FOLDER}/PPSA00000-app0")
        assertEquals("The console has no metadata for PPSA00000.", errorOf { DumpJob(DumpSource.Metadata, server.address, output = output).run(operation).message.let {} })
        assertTrue(log.any { it.startsWith("Also mounted: PPSA01325-app0. To dump one of them, enter /mnt/sandbox/pfsmnt/PPSA01325-app0") })
    }

    @Test
    fun `reports files that could not be copied`() {
        putGame()
        server.refused += "${GameDumper.MOUNT_FOLDER}/PPSA01325-app0/eboot.bin"
        val outcome = DumpJob(DumpSource.Game, server.address, output = output).run(operation)
        assertEquals(OutcomeState.Warning, outcome.state)
        assertEquals(3, files(outcome.folder()).size)
        assertTrue(outcome.message, outcome.message.contains("eboot.bin") || log.any { "eboot.bin" in it })
    }

    @Test
    fun `copies discs and folders`() {
        assertEquals("There is no disc in the drive of the PS5.", errorOf { DumpJob(DumpSource.Disc, server.folder(GameDumper.DISC_FOLDER).address, output = output).run(operation).message.let {} })
        assertEquals("No running game was found. Start the game on the PS5 and leave it open.", errorOf { DumpJob(DumpSource.Game, server.folder(GameDumper.MOUNT_FOLDER).address, output = output).run(operation).message.let {} })
        server.put("/mnt/disc/bd/param.json", "x").put("/data/folder/a/b.txt", "b").folder("/data/nothing")
        assertEquals(listOf("bd/param.json"), files(DumpJob(DumpSource.Disc, server.address, output = output).run(operation).folder()))
        val outcome = DumpJob(DumpSource.Folder, server.address, " /data/folder/ ", output = output).run(operation)
        assertEquals("folder", outcome.folder().name)
        assertEquals(listOf("a/b.txt"), files(outcome.folder()))
        assertEquals("The folder /data/nothing is empty.", errorOf { DumpJob(DumpSource.Folder, server.address, "/data/nothing", output = output).run(operation).message.let {} })
        assertEquals("PS5", DumpJob(DumpSource.Folder, server.address, "/", output = output).run(operation).folder().name)
        for (source in DumpSource.entries) assertTrue(source.label.isNotEmpty() && source.help.isNotEmpty())
    }

    private fun receive(port: Int) = DumpJob(DumpSource.Programs, server.address, output = output, programPort = port).run(operation)

    @Test
    fun `receives the archive of a payload`() {
        val archive = ByteArray(700_000) { (it % 251).toByte() } + ByteArray(1024)
        val folder = File(temporary.root, "output/Dumps/Programs")
        TestTcpServer { it.getOutputStream().write(archive) }.use { payload ->
            val outcome = receive(payload.port)
            assertEquals("self-dump.tar was saved (${ByteSize.format(archive.size.toLong())}).", outcome.message)
            assertArrayEquals(archive, File(folder, "self-dump.tar").readBytes())
        }
        // A broken connection keeps the complete archive of the earlier dump.
        TestTcpServer { socket ->
            socket.getOutputStream().write(archive, 0, 5000)
            socket.getOutputStream().flush()
            Thread.sleep(300)
            socket.setSoLinger(true, 0)
        }.use { payload ->
            val outcome = DumpJob(DumpSource.Programs, server.address, target = DiskFolder(folder), output = output, programPort = payload.port).run(operation)
            assertEquals(OutcomeState.Warning, outcome.state)
            assertEquals("The connection was lost before the archive was complete. The received part was saved as self-dump (incomplete).tar (4.88 KB).", outcome.message)
            assertEquals(setOf("self-dump.tar", "self-dump (incomplete).tar"), folder.list()!!.toSet())
            assertEquals(archive.size.toLong(), File(folder, "self-dump.tar").length())
        }
        // The console often resets the connection at the end. The two empty blocks tell that nothing is missing.
        TestTcpServer { socket ->
            socket.getOutputStream().write(archive, archive.size - 3000, 3000)
            socket.getOutputStream().flush()
            Thread.sleep(300)
            socket.setSoLinger(true, 0)
        }.use { payload ->
            assertEquals(OutcomeState.Good, DumpJob(DumpSource.Programs, server.address, target = DiskFolder(folder), output = output, programPort = payload.port).run(operation).state)
            assertEquals(3000L, File(folder, "self-dump.tar").length())
        }
        TestTcpServer { }.use { payload -> assertEquals("The payload on the PS5 ended the connection without data. Start it again.", errorOf { receive(payload.port).message.let {} }) }
        assertEquals("No connection to 127.0.0.1:1. Send a SELF dumper payload to the PS5 first.", errorOf { receive(1).message.let {} })
    }

    @Test
    fun `leaves nothing behind after a cancel`() {
        val folder = temporary.newFolder("target")
        TestTcpServer { socket ->
            socket.getOutputStream().write(ByteArray(1000))
            socket.getInputStream().read()
        }.use { payload ->
            val job = Operation()
            val worker = Thread { Thread.sleep(400).also { job.cancel() } }.apply { start() }
            assertThrows(CancellationException::class.java) { GameDumper.receivePrograms("127.0.0.1", DiskFolder(folder), job, payload.port) }
            worker.join()
            assertEquals(emptyList<String>(), folder.list()!!.toList())
        }
    }
}
