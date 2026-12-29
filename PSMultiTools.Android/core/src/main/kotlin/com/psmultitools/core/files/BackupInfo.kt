package com.psmultitools.core.files

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.formats.SfoFile
import com.psmultitools.core.io.FormatException
import com.psmultitools.core.json.JsonFile
import com.psmultitools.core.json.JsonGroup
import com.psmultitools.core.json.JsonRegions
import com.psmultitools.core.json.JsonRules
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t

/**
 * What a backup or package tells about itself. Unknown values are "".
 * Region, type and group are English, because they become a part of file names. Show them with t(info.region).
 */
data class BackupInfo(
    val console: ConsoleId,
    val title: String = "",
    /** Title ID as the console writes it, for example BLES01234, SLUS-20002 or CUSA00900. */
    val id: String = "",
    val contentId: String = "",
    /** "Europe", "USA", "Japan", "Asia", "Korea", "China" or "International". */
    val region: String = "",
    /** Version of the game, for example 01.05. */
    val version: String = "",
    /** "Game", "Update", "Add-on", ... */
    val type: String = "",
    /** Lowest firmware, for example 4.75. */
    val firmware: String = "",
    /** Why the title is missing, or null. */
    val titleProblem: String? = null,
    /** The value CATEGORY of its PARAM.SFO. */
    val category: String = "",
    /** Where a library shows it: "Games", "Updates", "Add-ons", "Homebrew", ... */
    val group: String = BackupGroups.GAMES,
    /** How many bytes are missing at the end of a package or of a PS3 disc, for example after an interrupted download. */
    val missingBytes: Long = 0,
) {
    companion object {
        /** Largest PARAM.SFO on a disc that is read. */
        private const val MAX_PARAMETERS = 1 shl 20
        private const val PACKAGE_DISC = "Install Disc"

        internal val marks = Regex("[™®©\\u2120\\uE000-\\uF8FF\\u200B-\\u200F\\u2060\\uFEFF]")
        private val discNumber = Regex("[$BLANKS]*[\\[(]Disc[$BLANKS]?([0-9]+)([$BLANKS]?of[$BLANKS]?[0-9]+)?[\\])]", RegexOption.IGNORE_CASE)
        private val blanks = Regex("[$BLANKS\\p{Cc}]+")
        private val longVersion = Regex("^0?([0-9]+)\\.([0-9]{2})")

        /**
         * A game folder or a disc of the PS3.
         * @param packages The parameters in the folder PKGDIR. Discs that only install packages are called "Install Disc" and name the game there.
         */
        fun ofPs3(sfo: SfoFile, packages: SfoFile? = null): BackupInfo {
            val id = sfo.text("TITLE_ID")
            val category = sfo.text("CATEGORY")
            val own = cleanTitle(sfo.text("TITLE"))
            val title = if (own.equals(PACKAGE_DISC, ignoreCase = true)) cleanTitle(packages?.text("TITLE").orEmpty()).ifEmpty { own } else own
            return BackupInfo(
                ConsoleId.PS3, title, id, "", regionOf(id), sfo.text("APP_VER").ifEmpty { sfo.text("VERSION") }, mark("Game"), shortVersion(sfo.text("PS3_SYSTEM_VER")),
                category = category, group = BackupGroups.ofPs3(category),
            )
        }

        /** A game folder or a disc of the PSP. */
        fun ofPsp(sfo: SfoFile): BackupInfo {
            val id = sfo.text("DISC_ID")
            val category = sfo.text("CATEGORY")
            return BackupInfo(
                ConsoleId.PSP, cleanTitle(sfo.text("TITLE")), id, "", regionOf(id), sfo.text("DISC_VERSION"), mark("Game"), sfo.text("PSP_SYSTEM_VER"),
                category = category, group = BackupGroups.ofPsp(category),
            )
        }

        /**
         * A PBP file: a PSP game from the store, a PS1 classic or homebrew.
         * @param discId Title ID of the disc inside.
         * @param isPs1 True when the file contains PS1 discs.
         */
        fun ofPbp(sfo: SfoFile?, discId: String, isPs1: Boolean): BackupInfo {
            val info = if (sfo == null) BackupInfo(ConsoleId.PSP, type = mark("Game"), titleProblem = t("The package has no PARAM.SFO.")) else ofPsp(sfo)
            val id = info.id.ifEmpty { discId }
            val group = BackupGroups.ofPsp(info.category, isPs1)
            // Homebrew often uses the ID of the examples in the development kit, which says nothing about the region.
            return info.copy(id = id, region = if (group == BackupGroups.HOMEBREW) "" else regionOf(id), group = group)
        }

        /** An extracted application of the PS Vita, or a package with its own values. */
        fun ofVita(sfo: SfoFile, contentId: String = "", firmware: String = "", contentType: Long = 0): BackupInfo {
            val id = sfo.text("TITLE_ID")
            val content = contentId.ifEmpty { sfo.text("CONTENT_ID") }
            val category = sfo.text("CATEGORY")
            return BackupInfo(
                ConsoleId.Vita, cleanTitle(sfo.text("TITLE")), id, content, regionOf(id, content), sfo.text("APP_VER"), typeOf(category), shortVersion(firmware.ifEmpty { sfo.text("PSP2_DISP_VER") }),
                category = category, group = BackupGroups.ofVita(category, contentType),
            )
        }

        /** A VPK file with homebrew for the PS Vita. */
        fun ofVpk(sfo: SfoFile?): BackupInfo = ofVita(sfo ?: throw FormatException(t("This VPK file has no sce_sys/param.sfo."))).copy(group = BackupGroups.HOMEBREW)

        /**
         * An extracted application of the PS4, or a package. A package gives its own IDs and the English name of its type.
         * @param sfo Null when the package has none, which is an error.
         */
        fun ofPs4(sfo: SfoFile?, contentId: String? = null, titleId: String = "", type: String? = null, missingBytes: Long = 0): BackupInfo {
            if (sfo == null) throw FormatException(t("The package has no PARAM.SFO."))
            val content = contentId ?: sfo.text("CONTENT_ID")
            val system = sfo.number("SYSTEM_VER") ?: 0
            val category = sfo.text("CATEGORY")
            return BackupInfo(
                ConsoleId.PS4, cleanTitle(sfo.text("TITLE")), sfo.text("TITLE_ID").ifEmpty { titleId }, content, regionOf("", content), sfo.text("APP_VER").ifEmpty { sfo.text("VERSION") },
                type ?: typeOf(category), if (system > 0) hex(system shr 24) + "." + hex(system shr 16 and 0xFF).padStart(2, '0') else "",
                category = category, group = BackupGroups.ofPs4(category), missingBytes = maxOf(0, missingBytes),
            )
        }

        /** A package of the PS5 with the values that its reader found. */
        fun ofPs5(title: String, id: String, contentId: String, version: String, type: String, firmware: String): BackupInfo =
            BackupInfo(ConsoleId.PS5, cleanTitle(title), id, contentId, regionOf(id, contentId), version, type, firmware, group = BackupGroups.ofPs5(type, contentId))

        /** The error for a package of the PS5 without readable details. [problem] says more about it. */
        fun unreadablePs5(problem: String?): FormatException = FormatException(problem ?: t("The details of the package cannot be read."))

        /** An extracted application of the PS5, by its param.json. */
        fun ofPs5(param: ByteArray): BackupInfo {
            val root = JsonFile.read(param, "param.json").root
            val contentId = root.text("contentId")
            val id = root.text("titleId").ifEmpty { if (contentId.length >= 16 && contentId[6] == '-') contentId.substring(7, 16) else "" }
            return ofPs5(titleOf(root), id, contentId, root.text("contentVersion").ifEmpty { root.text("masterVersion") }, categoryOf(root), JsonRules.firmwareText(root.text("requiredSystemSoftwareVersion")))
                .copy(group = BackupGroups.ofPs5(root, contentId, id))
        }

        /**
         * A package of PS3, PSP or PS Vita.
         * @param sfo Null when the package has none that can be read. The IDs of its header are known then.
         * @param filesProblem Why the files of the package cannot be read, or null.
         * @param contentType The type in the header, for themes of the PS Vita.
         * @param isPs1 True for a PSP package with a PS1 classic.
         */
        fun ofNpPackage(
            console: ConsoleId, titleId: String, contentId: String, isUpdate: Boolean, firmware: String, sfo: SfoFile?, filesProblem: String? = null, missingBytes: Long = 0,
            contentType: Long = 0, isPs1: Boolean = false,
        ): BackupInfo {
            val missing = maxOf(0, missingBytes)
            if (sfo != null && console == ConsoleId.Vita) return ofVita(sfo, contentId, firmware, contentType).copy(missingBytes = missing)
            val type = if (isUpdate) mark("Update") else mark("Game")
            val region = regionOf(titleId, contentId)
            val category = sfo?.text("CATEGORY").orEmpty()
            val group = when (console) {
                ConsoleId.PSP -> BackupGroups.ofPsp(category, isPs1, isPackage = true)
                ConsoleId.Vita -> BackupGroups.ofVita(category, contentType)
                else -> BackupGroups.ofPs3(category, isUpdate)
            }
            if (sfo == null) return BackupInfo(console, "", titleId, contentId, region, "", type, firmware, filesProblem ?: t("The package has no PARAM.SFO."), category, group, missing)
            return BackupInfo(
                console, cleanTitle(sfo.text("TITLE")), sfo.text("TITLE_ID").ifEmpty { titleId }, contentId, region, sfo.text("APP_VER").ifEmpty { sfo.text("VERSION") }, type,
                firmware.ifEmpty { shortVersion(sfo.text("PS3_SYSTEM_VER")) }, null, category, group, missing,
            )
        }

        /**
         * A disc of PS3, PSP, PS2 or PS1.
         * @param titleOf Looks for the title of a PS1 or PS2 disc, because it is not on the disc.
         */
        fun ofDisc(disc: DiscReader, titleOf: (ConsoleId, String) -> String?): BackupInfo {
            disc.readFile("PS3_GAME/PARAM.SFO", MAX_PARAMETERS)?.let { parameters ->
                val packages = disc.readFile("PS3_GAME/PKGDIR/PARAM.SFO", MAX_PARAMETERS)?.let(SfoFile::tryParse)
                return ofPs3(SfoFile.parse(parameters), packages).copy(missingBytes = disc.missingBytes)
            }
            disc.readFile("PSP_GAME/PARAM.SFO", MAX_PARAMETERS)?.let { return ofPsp(SfoFile.parse(it)) }
            val id = disc.titleId ?: throw FormatException(t("The disc has no title ID that the program knows."))
            return ofClassic(if (disc.isPs2) ConsoleId.PS2 else ConsoleId.PS1, id, titleOf)
        }

        /** A film or an album on UMD, null for all other discs. They have the files of a game in another folder. */
        internal fun ofUmd(disc: DiscReader): BackupInfo? = umdFolders.firstNotNullOfOrNull { disc.readFile("$it/PARAM.SFO", MAX_PARAMETERS) }?.let { ofPsp(SfoFile.parse(it)) }

        /** Folders of discs with the parameters and pictures of films and music. */
        internal val umdFolders = listOf("UMD_VIDEO", "UMD_AUDIO")

        /** A PS1 or PS2 game of which only the ID is known. */
        internal fun ofClassic(console: ConsoleId, id: String, titleOf: (ConsoleId, String) -> String?): BackupInfo {
            val title = titleOf(console, id)
            return BackupInfo(console, cleanTitle(title.orEmpty()), id, "", regionOf(id), "", mark("Game"), "", if (title == null) t("The lists of titles do not contain {0}.", id) else null)
        }

        /** Region of a title ID. PS4 and PS5 IDs do not tell it, there the content ID counts. */
        fun regionOf(id: String, contentId: String = ""): String {
            val letters = id.uppercase()
            TitleIds.regionOf(letters).let { if (it.isNotEmpty()) return if (it == "US") "USA" else it }
            if (letters.length > 3 && letters.startsWith("PCS")) {
                return when (letters[3]) {
                    'A', 'E' -> "USA"
                    'B', 'F' -> mark("Europe")
                    'C', 'G' -> mark("Japan")
                    'D', 'H' -> mark("Asia")
                    'I' -> mark("International")
                    else -> ""
                }
            }
            // Discs and downloads of PS3 and PSP: the third letter is the region.
            if (letters.length > 3 && letters.take(2) in setOf("BL", "BC", "NP", "UL", "UC")) {
                return when (letters[2]) {
                    'E' -> mark("Europe")
                    'U' -> "USA"
                    'J' -> mark("Japan")
                    'A', 'H' -> mark("Asia")
                    'K' -> mark("Korea")
                    'I' -> mark("International")
                    else -> ""
                }
            }
            return when (contentId.firstOrNull()?.uppercaseChar()) {
                'E' -> mark("Europe")
                'U' -> "USA"
                'J' -> mark("Japan")
                'H' -> mark("Asia")
                'K' -> mark("Korea")
                'C' -> mark("China")
                'I' -> mark("International")
                else -> ""
            }
        }

        /** One line without trademark signs and console symbols. "Game [Disc1of2]" becomes "Game (Disc 1)" as in the Redump database. */
        internal fun cleanTitle(title: String): String = blanks.replace(discNumber.replace(marks.replace(title, ""), " (Disc $1)"), " ").trim()

        /** The title in the default language, else in English, else in any language. */
        internal fun titleOf(param: JsonGroup): String {
            val languages = param["localizedParameters"] as? JsonGroup ?: return ""
            val order = listOf(languages.text(JsonRegions.DEFAULT_LANGUAGE), "en-US", "en-GB", "ja-JP", "ko-KR", "zh-Hant", "zh-Hans", "ar-AE") + languages.names
            return order.firstNotNullOfOrNull { language -> (languages[language] as? JsonGroup)?.text(JsonRegions.TITLE_NAME)?.trim()?.ifEmpty { null } }.orEmpty()
        }

        /** The kind of an application of the PS5, "" when it does not tell one. */
        private fun categoryOf(param: JsonGroup): String = when (val category = param.number("applicationCategoryType")) {
            null -> ""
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

        private fun typeOf(category: String): String = when (category) {
            "gp" -> mark("Update")
            "ac" -> mark("Add-on")
            else -> mark("Game")
        }

        /** "03.4100" becomes "3.41". */
        private fun shortVersion(text: String): String = longVersion.find(text)?.destructured?.let { (major, minor) -> "$major.$minor" }.orEmpty()

        private fun hex(number: Long): String = number.toString(16).uppercase()
    }
}
