package com.psmultitools.core.files

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.at
import com.psmultitools.core.int
import com.psmultitools.core.string
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import java.io.File
import java.util.Base64
import java.util.zip.GZIPInputStream
import java.util.zip.ZipInputStream

/** A text that is always there. */
internal fun JsonElement.value(name: String): String = at(name).string

/** Small backups of all consoles. The desktop program has made the expected values with the same files. */
internal object SampleTree {
    /** Extracts an archive of the test resources. */
    fun extract(archive: String, target: File) = ZipInputStream(javaClass.getResourceAsStream("/$archive")!!).use { zip ->
        generateSequence { zip.nextEntry }.forEach { entry ->
            val file = File(target, entry.name)
            if (entry.isDirectory) file.mkdirs() else {
                file.parentFile!!.mkdirs()
                file.outputStream().use { zip.copyTo(it) }
            }
        }
    }

    /** One of the small packages that the tests for packages use. */
    fun packageOf(name: String): ByteArray = GZIPInputStream(javaClass.getResourceAsStream("/packages/$name.pkg.gz")!!).use { it.readBytes() }

    fun infoOf(values: JsonElement): BackupInfo = BackupInfo(
        ConsoleId.valueOf(consoles[values.at("Console").int]), values.value("Title"), values.value("Id"), values.value("ContentId"), values.value("Region"), values.value("Version"), values.value("Type"),
        values.value("Firmware"), values.at("TitleProblem").takeIf { it !is JsonNull }?.string,
    )

    fun bytesOf(value: JsonElement): ByteArray? = if (value is JsonNull) null else Base64.getDecoder().decode(value.string)

    /** The order of the desktop program. */
    private val consoles = listOf("PS1", "PS2", "PSX", "PS3", "PS4", "PS5", "PSP", "Vita")
}
