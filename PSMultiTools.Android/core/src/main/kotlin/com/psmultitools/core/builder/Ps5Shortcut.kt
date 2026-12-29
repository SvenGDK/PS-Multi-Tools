package com.psmultitools.core.builder

import com.psmultitools.core.imaging.Pictures
import com.psmultitools.core.io.ExactJson
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.readAll
import com.psmultitools.core.packages.Ps5ParamInfo
import com.psmultitools.core.sound.SoundInfo
import com.psmultitools.core.text.t
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonObjectBuilder
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonObject
import java.net.URLEncoder
import kotlin.random.Random

/** Turns any picture that the device can read into a PNG file with an exact size. It fills the size and cuts off what stands out. */
fun interface PictureConverter {
    fun toPng(picture: ByteArray, width: Int, height: Int): ByteArray
}

/** An app for the home screen of the PS5 without a program of its own: it opens a web page, a page of the system or a homebrew app. */
class Ps5Shortcut {
    /** Name on the home screen, for all languages. */
    var title = t("No title")

    /** Address that the console opens, for example "https://example.org" or "pssettings:play?function=debug_settings". */
    var link = ""

    /** Shows the app below Media instead of Games. */
    var isMedia = false

    var contentId = DEFAULT_CONTENT_ID

    /** Nine characters of the content ID. */
    val titleId: String get() = Ps5ParamInfo.titleIdOf(contentId)

    /** Version as "01.000.000". */
    var version = "01.000.000"

    /** Lowest firmware as 16 digits after "0x", see [parseFirmware]. Only zeros mean any firmware. */
    var requiredFirmware = ANY_FIRMWARE

    /** The console keeps the data of the web page. */
    var usesHttpCache = false

    /** More power for the web page. */
    var isTwinTurbo = false

    /** Picture for the icon in any format, null for none. */
    var icon: ByteArray? = null

    /** Picture for the background in any format, null for none. */
    var background: ByteArray? = null

    /** AT9 file that plays on the home screen, null for none. */
    var music: StorageFile? = null

    /** Builds the package as [name] in [folder]. */
    fun build(folder: StorageFolder, name: String, converter: PictureConverter, operation: Operation): Ps5BuildResult =
        build(folder, name, Ps5PackageOptions(), converter, operation, PackageRsa::encrypt)

    internal fun build(
        folder: StorageFolder, name: String, options: Ps5PackageOptions, converter: PictureConverter, operation: Operation, encrypt: Encrypt,
    ): Ps5BuildResult = Ps5PackageBuilder.build(Ps5AppFiles(createFiles(converter, operation)), folder, name, options, operation, encrypt)

    /** The content of the package. */
    internal fun createFiles(converter: PictureConverter, operation: Operation): SourceTree {
        operation.begin(t("Reading the files"))
        if (title.isBlank()) throw UserException(t("Enter a title."))
        (checkLink(link) ?: checkContentId(contentId) ?: checkVersion(version))?.let { throw UserException(it) }
        val files = ArrayList<SourceFile>()
        files += SourceFile("manifest.json", ExactJson.write(createManifest(), "  ").toByteArray())
        icon?.let { files += SourceFile("sce_sys/icon0.png", convert(it, ICON_SIZE, ICON_SIZE, isExact = true, converter)) }
        operation.throwIfCancelled()
        files += SourceFile("sce_sys/param.json", ExactJson.write(createParam(), "  ").toByteArray())
        background?.let { files += SourceFile("sce_sys/pic0.png", convert(it, BACKGROUND_WIDTH, BACKGROUND_HEIGHT, isExact = false, converter)) }
        operation.throwIfCancelled()
        music?.let { files += SourceFile("sce_sys/snd0.at9", readMusic(it)) }
        return SourceTree(listOf(SourceTree.SYSTEM_FOLDER), files)
    }

    private fun createParam(): JsonObject = buildJsonObject {
        putJsonObject("ageLevel") { for (country in COUNTRIES.split(' ')) put(country, 0) }
        put("applicationCategoryType", if (isMedia) MEDIA_CATEGORY else 0)
        put("applicationDrmType", "free")
        for (key in listOf("attribute", "attribute2", "attribute3")) put(key, 0)
        put("conceptId", "99999")
        put("contentBadgeType", 0)
        put("contentId", contentId)
        put("contentVersion", version)
        put("downloadDataSize", 0)
        put("deeplinkUri", link)
        putJsonObject("localizedParameters") { for (language in LANGUAGES.split(' ')) putLanguage(language) }
        val (first, second) = partsOf(version)
        put("masterVersion", "${twoDigits(first)}.${twoDigits(second % 100)}")
        put("requiredSystemSoftwareVersion", requiredFirmware)
        put("titleId", titleId)
    }

    private fun JsonObjectBuilder.putLanguage(language: String) {
        if (language == "defaultLanguage") put(language, "en-US") else putJsonObject(language) { put("titleName", title) }
    }

    private fun createManifest(): JsonObject = buildJsonObject {
        val plain = partsOf(version).joinToString(".")
        putJsonObject("applicationData") { put("branchType", "release") }
        put("applicationName", title)
        put("applicationVersion", "$plain+000")
        put("bootAnimation", "default")
        put("commitHash", "")
        put("enableHttpCache", usesHttpCache)
        put("repositoryUrl", "")
        put("reactNativePlaystationVersion", "$plain-000.0")
        put("titleId", titleId)
        put("twinTurbo", isTwinTurbo)
    }

    /** A picture as PNG. It only gets another size when the size has to be exact or when the shape is another one. */
    private fun convert(picture: ByteArray, width: Int, height: Int, isExact: Boolean, converter: PictureConverter): ByteArray {
        val size = Pictures.sizeOf(picture)
        val fits = if (isExact) size.width == width && size.height == height else size.width.toLong() * height == size.height.toLong() * width
        return when {
            !fits -> converter.toPng(picture, width, height)
            Pictures.isPng(picture) -> picture
            else -> converter.toPng(picture, size.width, size.height)
        }
    }

    private fun readMusic(file: StorageFile): ByteArray {
        if (!SoundInfo.read(file).isAtrac9) throw UserException(t("{0} is not an AT9 file. Convert it first.", file.name))
        return file.open().use { it.readAll(MOST_MUSIC) }
    }

    companion object {
        const val DEFAULT_CONTENT_ID = "IV9999-NPXS12345_00-XXXXXXXXXXXXXXXX"
        const val ICON_SIZE = 512
        const val BACKGROUND_WIDTH = 3840
        const val BACKGROUND_HEIGHT = 2160
        private const val ANY_FIRMWARE = "0x0000000000000000"
        private const val MEDIA_CATEGORY = 65536
        private const val MOST_MUSIC = 64 shl 20

        private const val COUNTRIES = "US AE AR AT AU BE BG BH BO BR CA CH CL CN CO CR CY CZ DE DK EC ES FI FR GB GR GT HK HN HR HU ID IE IL IN IS IT JP KR KW LB LU MT MX MY NI NL NO " +
            "NZ OM PA PE PL PT PY QA RO RU SA SE SG SI SK SV TH TR TW UA UY ZA default"
        private const val LANGUAGES = "ar-AE cs-CZ da-DK de-DE defaultLanguage el-GR en-GB en-US es-419 es-ES fi-FI fr-CA fr-FR hu-HU id-ID it-IT ja-JP ko-KR nl-NL no-NO pl-PL pt-BR " +
            "pt-PT ro-RO ru-RU sv-SE th-TH tr-TR vi-VN zh-Hans zh-Hant"

        private val contentIdPattern = Regex("[A-Z]{2}[0-9]{4}-[A-Z]{4}[0-9]{5}_[0-9]{2}-[A-Z0-9]{16}")
        private val versionPattern = Regex("[0-9]{2}\\.[0-9]{3}\\.[0-9]{3}")
        private val hexPattern = Regex("0x([0-9A-Fa-f]{1,16})")
        private val firmwarePattern = Regex("([0-9]{1,2})\\.([0-9]{2})")
        private val linkPattern = Regex("[A-Za-z][A-Za-z0-9+.-]*:\\S+")

        /** The reason why an app cannot have this content ID, null for a right one. */
        fun checkContentId(id: String): String? = if (contentIdPattern.matches(id)) null else t("Enter a content ID such as IV9999-NPXS12345_00-XXXXXXXXXXXXXXXX.")

        fun checkVersion(version: String): String? = if (versionPattern.matches(version)) null else t("Enter a version such as 01.000.000.")

        /** The reason why the console cannot open this link, null for a right one. */
        fun checkLink(link: String): String? = when {
            link.isEmpty() -> t("Enter the address that the app opens.")
            link.any { it.isWhitespace() } || !linkPattern.matches(link) ->
                t("Enter an address that starts with its scheme, for example https://example.org or pssettings:play?function=debug_settings.")
            else -> null
        }

        /**
         * A new content ID. Two apps with the same one cannot be on a console at the same time. The numbers from 10000 on are free: the PS4 uses the ones from 20000
         * on for its own apps, and the PS5 the ones from 40000 on.
         */
        fun newContentId(random: Random = Random.Default): String {
            val letters = ('A'..'Z') + ('0'..'9')
            return "IV9999-NPXS${random.nextInt(10_000, 20_000)}_00-${String(CharArray(16) { letters[random.nextInt(letters.size)] })}"
        }

        /**
         * Accepts "09.00", "9.00" and "0x0900000000000000".
         * @return The form for param.json, or null when the text is no firmware version.
         */
        fun parseFirmware(text: String): String? {
            val version = text.trim()
            if (version.isEmpty()) return ANY_FIRMWARE
            hexPattern.matchEntire(version)?.let { return "0x" + it.groupValues[1].padEnd(16, '0').uppercase() }
            val (major, minor) = firmwarePattern.matchEntire(version)?.destructured ?: return null
            return "0x${major.padStart(2, '0')}${minor}000000000000"
        }

        /**
         * Address that starts a program with the payload websrv on the console.
         * @param path Program on the console, for example "/data/homebrew/App/app.elf".
         */
        fun homebrewLink(path: String, arguments: String): String {
            val folder = path.substring(0, maxOf(1, path.lastIndexOf('/')))
            val values = (listOf(path) + arguments.split(' ').filter { it.isNotEmpty() }).joinToString("+") { encode(it) }
            return "http://127.0.0.1:8080/hbldr?pipe=0&daemon=1&path=${encode(path)}&args=$values&cwd=${encode(folder)}"
        }

        /** Letters, digits, -._~ and / stay. */
        private fun encode(text: String): String = URLEncoder.encode(text, "UTF-8").replace("+", "%20").replace("*", "%2A").replace("%7E", "~").replace("%2F", "/")

        private fun partsOf(version: String): List<Int> = version.split('.').map { it.toInt() }

        private fun twoDigits(number: Int) = number.toString().padStart(2, '0')
    }
}
