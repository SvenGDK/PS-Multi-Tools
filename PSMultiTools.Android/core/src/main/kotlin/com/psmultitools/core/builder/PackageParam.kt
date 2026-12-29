// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.builder

import com.psmultitools.core.io.FormatException
import com.psmultitools.core.json.JsonException
import com.psmultitools.core.json.JsonReader
import com.psmultitools.core.json.JsonToken
import com.psmultitools.core.json.JsonTolerance
import com.psmultitools.core.json.JsonValue
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t

/**
 * The values of param.json that other parts of a package repeat.
 * @property data param.json as it is stored in the package.
 */
internal class PackageParam private constructor(val data: ByteArray, root: Map<String, Any?>) {
    /** Empty when param.json has none. */
    val contentId = textOf(root, "contentId") ?: ""
    val contentVersion = textOf(root, "contentVersion") ?: "01.000.000"
    val masterVersion = textOf(root, "masterVersion") ?: "01.00"
    val requiredSystemVersion = textOf(root, SYSTEM_KEY) ?: "0x0000000000000000"
    val drmType = textOf(root, DRM_KEY) ?: FREE

    /** Empty when param.json has none. */
    val sdkVersion = textOf(root, SDK_KEY) ?: ""

    /** True when the application only opens an address and needs no program for it. */
    val hasLink = !textOf(root, "deeplinkUri").isNullOrEmpty()

    /** The title in the default language, or the first one that is there. */
    val titleName = titleOf(root)

    /** The content version with two digits for the first part and three for each of the others: "01.002.003" is 0x01002003. */
    val packedContentVersion = packVersion(contentVersion)

    /** False for a free application. All others need a license. */
    val needsLicense get() = drmType != FREE

    /** The version of the SDK as a number, or 0. */
    val sdkVersionNumber: Long
        get() {
            if (!sdkVersion.startsWith("0x", ignoreCase = true)) return 0
            val digits = sdkVersion.substring(2)
            return if (digits.all(::isHexDigit)) digits.toULongOrNull(16)?.toLong() ?: 0 else 0
        }

    /** The minimum system version the way the description of a package shows it: "0x0451000000000000" is "04.510.000.00000000". */
    val displaySystemVersion: String
        get() {
            var digits = requiredSystemVersion.trim()
            if (digits.startsWith("0x", ignoreCase = true)) digits = digits.substring(2)
            digits = digits.padStart(16, '0')
            if (digits.length != 16 || !digits.all(::isHexDigit)) return "00.000.000.00000000"
            return "${digits.substring(0, 2)}.${digits.substring(2, 5)}.${digits.substring(5, 8)}.${digits.substring(8)}"
        }

    companion object {
        /** The value for a version that is zero or missing: 2.00. The console refuses packages without these versions. */
        private const val LOWEST_VERSION = "0x0200000000000000"

        // Values of applicationDrmType: an application without a license, and the full version of a game.
        private const val FREE = "free"
        private const val STANDARD = "standard"

        private const val DRM_KEY = "applicationDrmType"
        private const val SDK_KEY = "sdkVersion"
        private const val SYSTEM_KEY = "requiredSystemSoftwareVersion"

        /**
         * Reads param.json and prepares it for a fake-signed package. Versions that are missing are added, and versions that are zero are raised.
         * @param hasProgram True for an application with a program. It always has a license for the full version, so its applicationDrmType becomes
         *   "standard". With "upgradable" kstuff would start the trial. Demos stay demos.
         */
        fun read(file: ByteArray, isApplication: Boolean, hasProgram: Boolean): PackageParam {
            var text = String(file, Charsets.UTF_8)
            if (isApplication && hasProgram) {
                text = Regex("(\"$DRM_KEY\"\\s*:\\s*\")(?!demo\")[^\"]*\"").replace(text) { "${it.groupValues[1]}$STANDARD\"" }
            }
            val needed = ArrayList<Pair<String, String>>()
            needed += SYSTEM_KEY to LOWEST_VERSION
            if (isApplication) needed += SDK_KEY to LOWEST_VERSION
            if (isApplication && hasProgram) needed += DRM_KEY to STANDARD
            val root = parse(text)
            for ((key, value) in needed) {
                if (key !in root) text = text.replaceFirst("{", "{\"$key\": \"$value\",")
            }
            for (key in listOf(SDK_KEY, SYSTEM_KEY)) {
                text = Regex("(\"$key\"\\s*:\\s*\")0x0+\"").replace(text) { "${it.groupValues[1]}$LOWEST_VERSION\"" }
            }
            return PackageParam(text.toByteArray(Charsets.UTF_8), parse(text))
        }

        /** Reads the text, which has to be valid JSON. */
        private fun parse(text: String): Map<String, Any?> {
            val reader = JsonReader(text.removePrefix("\uFEFF"), JsonTolerance.None)
            val root = try {
                reader.next()
                readValue(reader).also { reader.next() }
            } catch (error: JsonException) {
                throw FormatException(t(mark("LibProsperoPkg", "sce_sys/param.json cannot be read. {0}"), error.problem), error)
            }
            @Suppress("UNCHECKED_CAST")
            return (root as? Map<String, Any?>)?.takeIf { it.isNotEmpty() } ?: throw FormatException(t(mark("LibProsperoPkg", "sce_sys/param.json has no values.")))
        }

        /** A map for a group, a text for a text, and null for all other values. */
        private fun readValue(reader: JsonReader): Any? = when (reader.token) {
            JsonToken.GroupStart -> {
                val values = LinkedHashMap<String, Any?>()
                while (reader.next() && reader.token != JsonToken.GroupEnd) {
                    val name = reader.name()
                    reader.next()
                    // Nobody knows which one of two values with the same name counts for the console.
                    if (name in values) throw FormatException(t("param.json is damaged."))
                    values[name] = readValue(reader)
                }
                values
            }
            JsonToken.ListStart -> {
                while (reader.next() && reader.token != JsonToken.ListEnd) readValue(reader)
                null
            }
            JsonToken.Text -> JsonValue.decode(reader.raw(), 1, reader.raw().length - 1)
            else -> null
        }

        private fun textOf(group: Map<*, *>, name: String) = group[name] as? String

        private fun titleOf(root: Map<String, Any?>): String {
            val languages = root["localizedParameters"] as? Map<*, *> ?: return ""
            val preferred = languages[textOf(languages, "defaultLanguage") ?: "en-US"]
            return (listOf(preferred) + languages.values).firstNotNullOfOrNull { language -> (language as? Map<*, *>)?.let { textOf(it, "titleName") }?.ifEmpty { null } } ?: ""
        }

        private fun packVersion(version: String): Int {
            val parts = version.split('.')
            var packed = 0
            for (i in 0 until 3) {
                val digits = if (i == 0) 2 else 3
                val part = parts.getOrElse(i) { "" }.trim()
                val isValid = part.isNotEmpty() && part.length <= digits && part.all { it in '0'..'9' }
                packed = (packed shl digits * 4) or if (isValid) part.toInt(16) else 0
            }
            return packed
        }

        private fun isHexDigit(c: Char) = c in '0'..'9' || c in 'a'..'f' || c in 'A'..'F'
    }
}
