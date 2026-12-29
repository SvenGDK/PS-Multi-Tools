package com.psmultitools.core.media

import com.psmultitools.core.cards.CardEntry
import com.psmultitools.core.cards.ImageCard
import com.psmultitools.core.cards.NewCard
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.parseHex
import com.psmultitools.core.io.sha256
import com.psmultitools.core.io.toHex
import java.io.ByteArrayOutputStream
import java.time.LocalDateTime
import java.time.format.DateTimeFormatter

/** Repeats changes of memory cards that the desktop version made. Each line ends with the hash of the image after the change or with the error. */
internal class CardRuns {
    private val folder = MemoryFolder()
    private val changes = MemoryFolder("changes")
    private var case = ""
    private var name = ""
    private val file: MemoryFile get() = folder.file(name)
    private var time: LocalDateTime = START
    var steps = 0
        private set

    /** The steps with another result. */
    val differences = ArrayList<String>()

    fun run(lines: List<String>) {
        for (line in lines) {
            val parts = line.split('|').map { part -> ESCAPED.replace(part) { it.groupValues[1].toInt(16).toChar().toString() } }
            val expected = parts.last()
            val step = parts.dropLast(1)
            val result = result(step)
            steps++
            val isSame = when {
                // The desktop version ends here with an error that is none for the user. This one must have a text.
                expected.startsWith("?") -> result.startsWith("!") || step[0] == "list"
                else -> result == expected
            }
            if (!isSame) differences += "$case: $line\n    $result"
        }
        check(changes.entries.isEmpty()) { "Something is left: ${changes.entries.keys}" }
    }

    private fun card(): ImageCard = ImageCard.open(file, changes).also { card -> card.now = { time } }

    private fun result(step: List<String>): String {
        val before = folder.entries[name]?.let { (it as MemoryFile).data.clone() }
        return try {
            when (step[0]) {
                "case" -> "".also { case = step[1] }
                "create" -> create(step[1].toInt(), step[2] == "1", step[3])
                "add" -> change(step[4]) { card ->
                    // The paths can contain names that no file can have.
                    val (parent, name) = step[1].substringBeforeLast('/', "") to step[1].substringAfterLast('/')
                    card.add(listOf(MemoryFile(name, content(step[2].toInt(), step[3].toLong().toInt()))), parent, Operation())
                }
                "folder" -> change(step[2]) { it.createFolder(step[1], Operation()) }
                "delete" -> change(null) { it.delete(CardEntry(step[1], false, 0, null), Operation()) }
                "format" -> change(step[1]) { it.format(Operation()) }
                "read" -> MemoryFolder().let { target -> hash(card().extract(CardEntry(step[1], false, 0, null), target, "file", Operation()).bytes()) }
                "list" -> card().list(step[1]).joinToString(";") { "${it.path}:${it.size ?: "-"}:${it.modified?.format(TIME) ?: ""}" }
                "free" -> card().info().free.toString()
                "convert" -> {
                    val new = card().saveImage(folder, "converted." + if (step[1] == "1") "ps2" else "bin", Operation())
                    name = new.name
                    hash(file.data)
                }
                "patch", "damage" -> {
                    parseHex(step[2])!!.copyInto(file.data, step[1].toInt())
                    if (step[0] == "damage") ImageCard.open(file, changes)
                    ""
                }
                else -> error(step[0])
            }
        } catch (error: UserException) {
            // After an error the image has to be as before.
            if (before != null && step[0] !in setOf("patch", "damage")) {
                if (!file.data.contentEquals(before)) differences += "$case: $step changed the image"
            }
            "!" + error.message.orEmpty().replace(name, "card.tmp")
        }
    }

    private fun create(megabytes: Int, withEcc: Boolean, seconds: String): String {
        time = START.plusSeconds(seconds.toLong())
        val output = ByteArrayOutputStream()
        val card = NewCard(megabytes, withEcc, time)
        card.writeTo(output, Operation())
        check(output.size().toLong() == card.size)
        name = "card.ps2"
        folder.put(name, output.toByteArray())
        return hash(file.data)
    }

    private fun change(seconds: String?, action: (ImageCard) -> Unit): String {
        if (seconds != null) time = START.plusSeconds(seconds.toLong())
        action(card())
        return hash(file.data)
    }

    companion object {
        val START: LocalDateTime = LocalDateTime.of(2004, 2, 28, 22, 0, 0)
        private val TIME = DateTimeFormatter.ofPattern("yyyyMMddHHmmss")
        private val ESCAPED = Regex("""\\([0-9A-F]{4})""")

        fun hash(data: ByteArray): String = sha256(data).toHex(0, 8)

        /** The same content for the same start value in both programs. */
        fun content(size: Int, start: Int): ByteArray {
            var seed = start
            return ByteArray(size) {
                seed = seed * 1103515245 + 12345
                (seed ushr 16).toByte()
            }
        }

        /** Everything that is stored on a card as text. Errors belong to it, too. */
        fun state(data: ByteArray): String {
            val card = try {
                ImageCard.open(MemoryFile("card", data), MemoryFolder())
            } catch (error: UserException) {
                return error.message.orEmpty()
            }
            val text = StringBuilder(attempt { card.info().toString() })

            fun add(folder: String, depth: Int) {
                val entries = try {
                    card.list(folder)
                } catch (error: UserException) {
                    text.append(error.message)
                    return
                }
                for (entry in entries) {
                    if (text.length > 100_000) return
                    text.append('\n').append(entry)
                    if (entry.isFolder) {
                        if (depth < 5) add(entry.path, depth + 1)
                    } else if ((entry.size ?: 0) < 4_000_000) {
                        text.append(attempt { hash(card.extract(entry, MemoryFolder(), "file", Operation()).bytes()) })
                    }
                }
            }

            add("", 0)
            return text.toString()
        }

        private fun attempt(action: () -> String): String = try {
            action()
        } catch (error: UserException) {
            error.message.orEmpty()
        }
    }
}
