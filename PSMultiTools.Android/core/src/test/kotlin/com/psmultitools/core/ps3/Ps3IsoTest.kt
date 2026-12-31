package com.psmultitools.core.ps3

import com.psmultitools.core.discs.Neighbours
import com.psmultitools.core.discs.Samples
import com.psmultitools.core.discs.Samples.attempt
import com.psmultitools.core.discs.Samples.with
import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageEntry
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** Creates, reads and changes images of PS3 games and compares them with the results of the desktop program. */
class Ps3IsoTest {
    @get:Rule
    val temporary = TemporaryFolder()

    private val expected = Samples.expected("ps3.txt")
    private val folder get() = DiskFolder(temporary.root)

    @Test
    fun `creates, reads and extracts images like the desktop program`() {
        for (name in listOf("game", "packages", "many")) {
            val game = Ps3Samples.writeGame(name, temporary.newFolder(name))
            val (operation, log) = Samples.logged()
            val image = Ps3IsoBuilder.create(game, folder, "$name.iso", true, operation).single() as DiskFile
            assertEquals(name, expected["$name.log"], short(name, log))
            assertEquals(name, expected["$name.iso"], Ps3Samples.masked(image.file.readBytes()))
            assertEquals(name, expected["$name.game"], summary(game))
            assertEquals(name, expected["$name.image"], summary(image))

            log.clear()
            val target = temporary.newFolder("$name files")
            Ps3Iso.open(image).use { iso ->
                assertEquals(name, expected["$name.entries"], Samples.sha1(iso.allEntries().joinToString("\n") { "${it.path}|${name(it.isFolder)}|${it.size}|${it.firstSector}" }.toByteArray()))
                val count = Ps3IsoTools.extract(iso, DiskFolder(target), true, operation)
                assertEquals(name, expected["$name.files"], "$count" + (if (name == "many") " " else "\n") + short(name, listing(target)))
            }
            assertEquals(name, expected["$name.files.log"], short(name, log))
        }
    }

    @Test
    fun `changes the firmware like the desktop program`() {
        val original = createGame()
        for ((key, value) in expected) {
            val parts = key.split(' ')
            when (parts[0]) {
                "patch" -> assertEquals(key, value, patch(original, parts[1]))
                "patchbad" -> {
                    val image = original.copyOf()
                    for (change in parts[2].split(',')) change.split(':').let { image[it[0].toInt()] = it[1].toInt().toByte() }
                    assertEquals(key, value, patch(image, "4.21"))
                }
            }
        }
    }

    @Test
    fun `changes the firmware in a split image`() {
        val size = expected.keys.single { it.startsWith("patchparts ") }.substringAfter(' ')
        val whole = DiskFile(temporary.root.with("whole.iso", createGame()))
        val target = DiskFolder(temporary.newFolder("parts"))
        val parts = SplitFiles.splitIso(whole, target, Operation(), size.toLong()).map { it as DiskFile }
        Ps3Iso.open(parts[0], Neighbours(target), writable = true).use { Ps3IsoTools.patch(it, "4.21", Operation()) }
        val result = parts.joinToString("\n") { "${it.name} ${it.size}" } + "\n" + Ps3Samples.masked(parts.map { it.file.readBytes() }.reduce { a, b -> a + b })
        assertEquals(expected["patchparts $size"], result)
    }

    @Test
    fun `splits and joins images like the desktop program`() {
        val iso = DiskFile(temporary.root.with("Game.ISO", Samples.noise(40, 10_000)))
        for (size in listOf(2048, 3000, 5000, 9999, 10_000, 20_000)) {
            val target = temporary.newFolder("parts$size")
            // A part of an earlier image with the same name must not stay.
            for (old in listOf(1, 2, 3, 4, 5, 6, 8)) target.with("Game.ISO.$old", byteArrayOf(1, 2, 3))
            val result = attempt { Samples.describe(SplitFiles.splitIso(iso, DiskFolder(target), Operation(), size.toLong())) }
            assertEquals(expected["split $size"], result + "\n" + target.list()!!.sorted().joinToString(" "))
            for (start in listOf("Game.ISO.0", "Game.ISO.1")) {
                if (!File(target, start).exists()) continue
                val near = Neighbours(DiskFolder(target))
                assertEquals(expected["join $size $start"], attempt { Samples.describe(listOf(SplitFiles.join(DiskFile(File(target, start)), near, DiskFolder(target), "joined.iso", Operation()))) })
            }
        }
        assertEquals("! Game.ISO has no second part. All parts have to be in the same folder.", attempt { SplitFiles.join(iso, Neighbours(folder), folder, "joined.iso", Operation()).name })
    }

    /** An image without a part of a file would only fail in the game, so it is not created at all. A console that reads the folder over the network does not get it, either. */
    @Test
    fun `names the missing parts of a file`() {
        val first = "! The first part of extra.dat.66601 is missing. All parts have to be in the same folder."
        val cases = mapOf(
            listOf("66601") to first, listOf("66601", "66602") to first,
            listOf("66600", "66602") to "! Part extra.dat.66601 is missing.", listOf("66600", "66601", "66699") to "! Part extra.dat.66602 is missing.",
        )
        for ((numbers, message) in cases) {
            val root = temporary.newFolder()
            val game = Ps3Samples.writeGame("game", root)
            fun put(place: String) = numbers.forEach { root.with("$place/extra.dat.$it", byteArrayOf(1, 2, 3)) }
            fun create(name: String) = attempt { Ps3IsoBuilder.create(game, folder, name, false, Operation()).single().name }
            fun share() = attempt { FolderDisc.create(listOf(game), "Game", isGame = true).use { "shared" } }
            // The files of the update are left out anyway, and "file.iso.1" is a normal file in a game.
            put("PS3_UPDATE")
            root.with("PS3_GAME/USRDIR/video.iso.1", byteArrayOf(1))
            assertEquals(listOf("good.iso", "shared"), listOf(create("good.iso"), share()))
            put("PS3_GAME/USRDIR")
            assertEquals(listOf(message, message), listOf(create("bad.iso"), share()))
            assertEquals(null, folder.find("bad.iso"))
        }
    }

    @Test
    fun `names the missing parts of an image`() {
        val target = temporary.newFolder("gap")
        val parts = SplitFiles.splitIso(DiskFile(temporary.root.with("Game.iso", createGame())), DiskFolder(target), Operation(), 20L * 2048).map { (it as DiskFile).file }
        fun near() = Neighbours(DiskFolder(target))
        fun join(part: File) = attempt { SplitFiles.join(DiskFile(part), near(), folder, "joined.iso", Operation()).name }
        val second = parts[1].readBytes()
        parts[1].delete()
        for (part in listOf(parts[0], parts[2])) {
            assertEquals("! Part Game.iso.1 is missing.", join(part))
            Ps3Iso.open(DiskFile(part), near()).use { assertEquals(false, it.isComplete) }
        }
        assertEquals(null, folder.find("joined.iso"))
        // A part of an older image behind a gap does not make a complete image useless.
        parts[1].writeBytes(second)
        File(target, "Game.iso.99").writeText("old")
        Ps3Iso.open(DiskFile(parts[0]), near()).use { assertEquals(true, it.isComplete) }
    }

    @Test
    fun `knows the names of parts`() {
        val names = listOf(
            "a.iso", "a.iso.0", "a.ISO.1", "a.iso.12", "a.iso.123", "a.iso.", ".iso.0", "a.0", "b.66600", "b.66601", "b.666", "b.6660", "b.x.66699", "b.iso.66600", "b.666001", "a.iso.0.0",
            "66600", ".66600", "a.iso.00",
            "a.iso.01", "",
        )
        assertEquals(expected["parts"], names.joinToString("|") { "$it:${name(SplitFiles.isPart(it))},${name(SplitFiles.isLaterPart(it))},${SplitFiles.joinedName(it)}" })
    }

    @Test
    fun `suggests names for images`() {
        val titles = listOf("Test Game: The \"Best\" / Of <All>", "", "   ", "日本", "Ünïcodé ÄÖ", "a\\b|c*d?e", "A very long title with more than thirty two letters", "tab\tand  spaces ", "™ Trade")
        val ids = listOf("", "ABC", "BLES-01234", "BLES0")
        assertEquals(expected["isonames"], (titles.map { Ps3GameFolder.isoName(it, "BLES01234") } + ids.map { Ps3GameFolder.isoName("x", it) }).joinToString("|"))
    }

    @Test
    fun `tells when an image is incomplete`() {
        val original = createGame()
        for ((key, value) in expected.filterKeys { it.startsWith("cut ") }) {
            val file = DiskFile(temporary.root.with("damaged.iso", original.copyOf(key.substringAfter(' ').toInt())))
            val result = attempt {
                Ps3Iso.open(file).use { "${name(it.isPs3)} ${name(it.isComplete)} ${it.expectedSize} ${it.isEncrypted?.let(::name)} ${it.readTitle()} ${it.allEntries().size}" }
            }
            assertEquals(key, value, result)
        }
    }

    /** The image that the desktop program has changed for its results. Its random bytes are different. */
    private fun createGame(): ByteArray {
        val image = Ps3IsoBuilder.create(Ps3Samples.writeGame("game", temporary.newFolder()), folder, "original.iso", false, Operation()).single() as DiskFile
        return image.file.readBytes()
    }

    private fun patch(image: ByteArray, version: String): String {
        val file = DiskFile(temporary.root.with("patched.iso", image))
        val (operation, log) = Samples.logged()
        val result = attempt { Ps3Iso.open(file, writable = true).use { iso -> Ps3IsoTools.patch(iso, version, operation).let { "${name(it.parametersChanged)} ${it.programs.joinToString(",")}" } } }
        return result + "\n" + Ps3Samples.masked(file.file.readBytes()) + "\n" + log.joinToString("\n")
    }

    private fun summary(entry: StorageEntry): String = attempt {
        Ps3GameSummary.read(entry)?.let { game ->
            val cover = game.cover?.let { Samples.sha1(it).take(12) }
            "${game.title}|${game.titleId}|${game.firmware}|${game.size}|${game.isEncrypted?.let(::name)}|$cover|${game.description}|${Ps3GameFolder.isoName(game.title, game.titleId)}"
        }.toString()
    }

    private fun listing(root: File): List<String> = root.walkTopDown().filter { it != root }.map { it.relativeTo(root).invariantSeparatorsPath to it }.sortedBy { it.first }
        .map { (path, file) -> path + if (file.isFile) "|${file.length()}|${Samples.sha1(file.readBytes()).take(12)}" else "|folder" }.toList()

    /** Long lists are compared by their checksum. */
    private fun short(name: String, lines: List<String>): String = lines.joinToString("\n").let { if (name == "many") Samples.sha1(it.toByteArray()) else it }

    private fun name(value: Boolean) = if (value) "True" else "False"
}
