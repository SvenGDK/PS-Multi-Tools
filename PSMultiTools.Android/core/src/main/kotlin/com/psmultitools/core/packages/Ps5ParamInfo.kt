package com.psmultitools.core.packages

import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.JsonText
import com.psmultitools.core.io.text
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** The values of a PS5 param.json that are shown to the user. [root] has everything, also unknown keys. */
class Ps5ParamInfo private constructor(val root: JsonObject) {
    val contentId: String get() = root.text("contentId")
    val titleId: String get() = root.text("titleId").ifEmpty { titleIdOf(contentId) }
    val conceptId: String get() = root.text("conceptId")
    val contentVersion: String get() = root.text("contentVersion")
    val masterVersion: String get() = root.text("masterVersion")
    val sdkVersion: String get() = root.text("sdkVersion")
    val requiredSystemVersion: String get() = root.text("requiredSystemSoftwareVersion")
    val drmType: String get() = root.text("applicationDrmType")
    val deeplinkUri: String get() = root.text("deeplinkUri")

    /** applicationCategoryType, null when missing. */
    val category: Long? get() = (root["applicationCategoryType"] as? JsonPrimitive)?.takeIf { !it.isString }?.content?.toLongOrNull()

    /** "Game", "Media app", ... or "" when there is no category. English and good for t(variable). */
    val categoryText: String get() = category?.let { describeCategory(it) }.orEmpty()

    /** Required firmware as "09.00", "" when any version is fine. */
    val requiredFirmware: String get() = firmwareText(requiredSystemVersion)

    /** The title in the default language, else in English, else in any language. */
    val title: String
        get() {
            val languages = root["localizedParameters"] as? JsonObject ?: return ""
            val order = sequenceOf(languages.text("defaultLanguage"), "en-US", "en-GB", "ja-JP", "ko-KR", "zh-Hant", "zh-Hans", "ar-AE") + languages.keys
            return order.mapNotNull { (languages[it] as? JsonObject)?.text("titleName")?.trim() }.firstOrNull { it.isNotEmpty() }.orEmpty()
        }

    /** The complete param.json with all unknown keys, in the form the publishing tools write it. */
    fun toJson(): String = readable.encodeToString(JsonElement.serializer(), root)

    companion object {
        @OptIn(ExperimentalSerializationApi::class)
        private val readable = Json {
            prettyPrint = true
            prettyPrintIndent = "  "
        }

        private val offsetInMessage = Regex("""at offset (\d+)""")

        /** Reads the text of a param.json. Fails with a clear message when it is no JSON object. */
        fun parse(json: String): Ps5ParamInfo {
            val text = json.trim('\uFEFF', '\u0000', ' ', '\r', '\n', '\t')
            try {
                return Ps5ParamInfo(JsonText.parse(text) as? JsonObject ?: throw FormatException(t("param.json has no content.")))
            } catch (error: SerializationException) {
                val offset = offsetInMessage.find(error.message.orEmpty())?.groupValues?.get(1)?.toIntOrNull()
                val place = if (offset == null || offset > text.length) null else t("Check line {0}.", text.substring(0, offset).count { it == '\n' } + 1)
                throw FormatException(Texts.sentences(t("param.json is damaged."), place), error)
            }
        }

        /** "0x0451000000000000" becomes "04.51", "0x0200000900000000" becomes "02.00.00.09". Zero and unreadable values become "". */
        fun firmwareText(version: String): String {
            val digits = if (version.startsWith("0x", ignoreCase = true)) version.substring(2) else version
            if (digits.length !in 1..16 || !digits.all { it in '0'..'9' || it in 'a'..'f' || it in 'A'..'F' } || digits.all { it == '0' }) return ""
            // Short values such as 0x09000000 hold the same digits without the second half.
            val full = if (digits.length <= 8) digits.padStart(8, '0') else digits.padStart(16, '0').take(8)
            val parts = if (full.endsWith("0000")) 2 else if (full.endsWith("00")) 3 else 4
            return full.chunked(2).take(parts).joinToString(".")
        }

        /** English and good for t(variable). */
        fun describeCategory(category: Long): String = when (category) {
            0L -> mark("Game")
            65536L -> mark("Media app")
            65792L -> mark("RNPS media app")
            131328L -> mark("System built-in app")
            131584L -> mark("Big daemon")
            16777216L -> "ShellUI"
            33554432L -> mark("Daemon")
            67108864L -> "ShellApp"
            else -> t("Unknown ({0})", category)
        }

        /** "UP9000-PPSA01234_00-SAMPLEPACKAGE001" becomes "PPSA01234". */
        fun titleIdOf(contentId: String): String = if (contentId.length >= 16 && contentId[6] == '-') contentId.substring(7, 16) else ""

        /** Region of the store a content ID belongs to, "" when unknown. English and good for t(variable). */
        fun regionOf(contentId: String): String = when (contentId.firstOrNull()) {
            'U' -> mark("America")
            'E' -> mark("Europe")
            'J' -> mark("Japan")
            'H' -> mark("Asia")
            'K' -> mark("Korea")
            'C' -> mark("China")
            'I' -> mark("International")
            else -> ""
        }
    }
}
