package com.psmultitools.core.ps5

import com.psmultitools.core.DetailRow
import com.psmultitools.core.Details
import com.psmultitools.core.io.JsonText
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.asText
import com.psmultitools.core.net.ConsoleFtp
import com.psmultitools.core.packages.Ps5ParamInfo
import com.psmultitools.core.text.t
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject

/** Data of the disc in the drive of a PS5. */
data class DiscInfo(
    val masterDataId: String, val role: String, val number: String, val total: String, val masterVersion: String, val pubToolsVersion: String, val requiredSoftware: String,
) {
    /** The values for the page, without empty ones. */
    fun toRows(): List<DetailRow> = Details().run {
        add(t("Master data ID"), masterDataId)
        add(t("Role"), role)
        add(t("Disc"), if (total.isNotEmpty()) t("{0} of {1}", number, total) else number)
        add(t("Master version"), masterVersion)
        add(t("Publishing tools"), versionText(pubToolsVersion))
        add(t("Required system software"), versionText(requiredSoftware))
        rows
    }

    companion object {
        /** Where the console shows the game disc. */
        const val REMOTE_PATH = "/mnt/disc/bd/param.json"
        private const val BRACE = '{'.code.toByte()

        /** So many bytes are read in search of the object. In a damaged file every brace could start a new search up to the end of the file. */
        private const val MAX_WORK = 256 shl 20
        private val hexNumber = Regex("0x[0-9a-f]+", RegexOption.IGNORE_CASE)

        /** Reads the file from the console. Fails when no PS5 disc is inserted. */
        fun read(ftp: ConsoleFtp, operation: Operation): DiscInfo =
            parse(ftp.read(REMOTE_PATH, operation, 4 shl 20) ?: throw UserException(t("There is no PS5 game disc in the drive, or the console has not read it yet.")))

        /** The file starts with binary data. The JSON object begins at the first brace that can be read. */
        fun parse(data: ByteArray): DiscInfo {
            val text = String(data, Charsets.ISO_8859_1)
            var start = text.indexOf('{')
            var work = 0
            while (start >= 0 && work < MAX_WORK) {
                val end = endOfObject(data, start)
                if (end != null) objectOf(data, start, end)?.let { read(it) }?.let { return it }
                work += (end ?: data.size) - start
                start = text.indexOf('{', start + 1)
            }
            // Older dumps of the file have lost the opening brace, only its members are left.
            val member = text.indexOf("\"disc\"")
            if (member > 0) {
                val members = byteArrayOf(BRACE) + data.copyOfRange(member, data.size)
                endOfObject(members, 0)?.let { objectOf(members, 0, it) }?.let { read(it) }?.let { return it }
            }
            throw UserException(t("The disc has no readable disc information."))
        }

        private fun objectOf(data: ByteArray, start: Int, end: Int): JsonObject? = try {
            JsonText.parse(String(data, start, end - start, Charsets.UTF_8)) as? JsonObject
        } catch (_: SerializationException) {
            null
        }

        /** The end of the object that starts at this place. What follows behind it does not matter. */
        private fun endOfObject(data: ByteArray, start: Int): Int? {
            var depth = 0
            var isText = false
            var i = start
            while (i < data.size) {
                when (data[i].toInt().toChar()) {
                    '"' -> isText = !isText
                    '\\' -> if (isText) i++
                    '{' -> if (!isText) depth++
                    '}' -> if (!isText && --depth == 0) return i + 1
                }
                i++
            }
            return null
        }

        private fun read(root: JsonObject): DiscInfo? {
            val disc = (root["disc"] as? JsonArray)?.firstOrNull() ?: return null
            return DiscInfo(
                text(disc, "masterDataId"), text(disc, "role"), text(root, "discNumber"), text(root, "discTotal"),
                text(root, "masterVersion"), text(root, "pubtoolsVersion"), text(root, "requiredSystemSoftwareVersion"),
            )
        }

        private fun text(element: JsonElement, name: String): String = (element as? JsonObject)?.get(name).asText()?.takeIf { it != "true" && it != "false" }.orEmpty()

        /** "08.00 (0x0800000000000000)". Values with another format stay as they are. */
        internal fun versionText(value: String): String {
            val version = if (hexNumber.matches(value)) Ps5ParamInfo.firmwareText(value) else ""
            return if (version.isEmpty()) value else "$version ($value)"
        }
    }
}
