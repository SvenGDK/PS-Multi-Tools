// The part that reads UCP archives is ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.packages

import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.JsonText
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.i64be
import com.psmultitools.core.io.list
import com.psmultitools.core.io.obj
import com.psmultitools.core.io.u32be
import com.psmultitools.core.io.zeroTerminated
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

enum class TrophyGrade(private val text: String) {
    Unknown(""),
    Platinum(mark("trophy", "Platinum")),
    Gold(mark("trophy", "Gold")),
    Silver(mark("trophy", "Silver")),
    Bronze(mark("trophy", "Bronze"));

    /** The name for the user, "" for [Unknown]. */
    val label: String get() = if (text.isEmpty()) "" else t(text)
}

/** @property picture The picture as PNG, null when it is missing. */
class Trophy internal constructor(val id: Int, val name: String, val detail: String, val grade: TrophyGrade, val isHidden: Boolean, val picture: ByteArray?)

/**
 * The trophies of a game: TROPHY.TRP of PS3, PS4 and PS Vita or trophy00.ucp of the PS5.
 * PS4 files hold the names encrypted, so only the pictures are listed.
 * @property id NP communication ID such as NPWR00001_00, "" when unknown.
 * @property icon The icon as PNG, null when it is missing.
 * @property problem Says why the names are missing, or null.
 */
class TrophySet private constructor(
    val id: String,
    val title: String,
    val version: String,
    val icon: ByteArray?,
    val trophies: List<Trophy>,
    val problem: String? = null,
) {
    fun count(grade: TrophyGrade): Int = trophies.count { it.grade == grade }

    /** The place of a file in an archive. The data is only copied when it is needed. */
    private class Part(val offset: Int, val size: Int)

    /** The files of an archive by their names in upper case, because the case differs between the consoles. */
    private class Archive(private val data: ByteArray) {
        val files = LinkedHashMap<String, Part>()

        fun read(name: String): ByteArray? = files[name.uppercase()]?.let { data.copyOfRange(it.offset, it.offset + it.size) }

        fun text(name: String): String? = files[name.uppercase()]?.let { String(data, it.offset, it.size, Charsets.UTF_8).trim('\uFEFF', '\u0000') }
    }

    companion object {
        private const val TRP = 0xDCA24D00L
        private const val UCP = 0xB228C60AL
        private const val UCP_HEADER = 0x60
        private const val ROW = 0x40
        private const val NAME = 0x20
        private val textElements = setOf("npcommid", "title-name", "trophyset-version", "name", "detail")

        /** Reads a trophy file. Null when the data is something else, for example an encrypted file. */
        fun tryRead(data: ByteArray): TrophySet? = try {
            when {
                data.size > ROW && data.u32be(0) == TRP -> fromTrp(readTrp(data))
                data.size >= UCP_HEADER && data.u32be(0) == UCP -> fromUcp(readUcp(data))
                else -> null
            }
        } catch (_: UserException) {
            null
        } catch (_: SerializationException) {
            null
        }

        private fun readTrp(data: ByteArray): Archive {
            val archive = Archive(data)
            var row = if (data.u32be(4) >= 3) 0x60 else 0x40
            var left = data.u32be(0x10)
            while (left-- > 0 && row + ROW <= data.size) {
                // When a name exists twice, the later file counts.
                archive.files[data.zeroTerminated(row, NAME, Charsets.US_ASCII).uppercase()] = partAt(data, row) ?: throw FormatException(t("The trophy file is damaged."))
                row += ROW
            }
            return archive
        }

        /** The header has the version 1, the size of the file (8 bytes), the number of files and the size of a row. A row for each file follows. */
        private fun readUcp(data: ByteArray): Archive {
            val archive = Archive(data)
            val count = data.u32be(0x10)
            val tableEnd = UCP_HEADER + count * ROW
            if (data.u32be(4) != 1L || data.i64be(8) != data.size.toLong() || data.u32be(0x14) != ROW.toLong() || tableEnd > data.size) throw FormatException(t("The trophy file is damaged."))
            for (i in 0 until count.toInt()) {
                val row = UCP_HEADER + i * ROW
                val part = partAt(data, row)
                if (part == null || part.offset < tableEnd) throw FormatException(t("The trophy file is damaged."))
                val name = data.zeroTerminated(row, NAME, Charsets.ISO_8859_1).uppercase()
                if (name !in archive.files) archive.files[name] = part
            }
            return archive
        }

        /** Place and size behind the name in a row. Null when they are not inside of the file. */
        private fun partAt(data: ByteArray, row: Int): Part? {
            val offset = data.i64be(row + NAME)
            val size = data.i64be(row + NAME + 8)
            return if (offset in 0..data.size && size in 0..data.size - offset) Part(offset.toInt(), size.toInt()) else null
        }

        private fun fromTrp(archive: Archive): TrophySet {
            val icon = archive.read("ICON0.PNG")
            // TROP.SFM holds the names in the default language, TROPCONF.SFM only grades.
            val text = archive.text("TROP.SFM") ?: archive.text("TROPCONF.SFM")
            if (text == null) {
                val pictures = archive.files.keys.filter { it.length >= 8 && it.startsWith("TROP") && it.endsWith(".PNG") }.sorted()
                val trophies = pictures.map { Trophy(idOf(it.substring(4, it.length - 4)), "", "", TrophyGrade.Unknown, false, archive.read(it)) }
                return TrophySet("", "", "", icon, trophies, t("The names and grades are encrypted."))
            }

            val values = HashMap<String, String>()
            val trophies = mutableListOf<Trophy>()
            val inTrophy = HashMap<String, String>()
            XmlText.read(
                text, { t("The trophy file is damaged.") },
                start = { element ->
                    if (element.name == "trophy") inTrophy.clear()
                    element.keepsText = element.name in textElements
                },
                end = { element ->
                    if (element.isAt(element.name) && element.name !in values) values[element.name] = element.text.toString()
                    if (element.parent?.name == "trophy" && element.name !in inTrophy) inTrophy[element.name] = element.text.toString().trim()
                    if (element.name == "trophy") {
                        val id = element.attribute("id")
                        trophies += Trophy(
                            idOf(id), inTrophy["name"].orEmpty(), inTrophy["detail"].orEmpty(), gradeOf(element.attribute("ttype")),
                            element.attribute("hidden") == "yes", archive.read("TROP$id.PNG"),
                        )
                    }
                },
            )
            return TrophySet(values["npcommid"].orEmpty(), values["title-name"].orEmpty(), values["trophyset-version"].orEmpty(), icon, trophies)
        }

        private fun fromUcp(archive: Archive): TrophySet? {
            val root = JsonText.parse(archive.text("tropconf.json") ?: return null) as? JsonObject ?: return null
            val language = root.string("defaultLanguage")
            val texts = archive.text("tropmeta_$language.json") ?: archive.text("tropmeta_en-US.json")
                ?: archive.files.keys.firstOrNull { it.startsWith("TROPMETA_") }?.let { archive.text(it) } ?: "{}"
            val metadata = (JsonText.parse(texts) as? JsonObject)?.obj("metadata")
            val names = metadata?.list("trophyMetadata").orEmpty().filterIsInstance<JsonObject>().associateBy { it.string("id") }
            val trophies = root.list("trophies").filterIsInstance<JsonObject>().map { item ->
                val id = item.string("id")
                Trophy(
                    idOf(id), names[id]?.string("name").orEmpty().trim(), names[id]?.string("detail").orEmpty().trim(), gradeOf(item.string("grade")),
                    (item["hidden"] as? JsonPrimitive)?.let { !it.isString && it.content == "true" } == true, archive.read("trop$id.png"),
                )
            }
            val icon = archive.read("icon0_$language.png") ?: archive.read("icon0.png")
            return TrophySet(root.string("trophyNpCommId"), metadata?.obj("titleMetadata")?.string("name").orEmpty(), root.string("trophySetVersion"), icon, trophies)
        }

        private fun JsonObject.string(key: String): String = (this[key] as? JsonPrimitive)?.takeIf { it.isString }?.content.orEmpty()

        private fun idOf(text: String): Int = if (text.all { it in '0'..'9' }) text.toIntOrNull() ?: 0 else 0

        private fun gradeOf(letter: String): TrophyGrade = when (letter.uppercase()) {
            "P" -> TrophyGrade.Platinum
            "G" -> TrophyGrade.Gold
            "S" -> TrophyGrade.Silver
            "B" -> TrophyGrade.Bronze
            else -> TrophyGrade.Unknown
        }
    }
}
