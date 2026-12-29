package com.psmultitools.core.json

import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import java.time.LocalDateTime
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.time.format.DateTimeParseException
import java.time.format.ResolverStyle
import java.util.Locale

/** The keys of param.json. Names, forms and typical values were checked against the files of real applications. */
object JsonParamKeys {
    private val dateForm = DateTimeFormatter.ofPattern("uuuu-MM-dd HH:mm:ss", Locale.ROOT).withResolverStyle(ResolverStyle.STRICT)

    /** applicationCategoryType with the names the program uses. */
    val categories: List<JsonChoice> = listOf(
        JsonChoice("0", mark("Game")), JsonChoice("65536", mark("Media app")), JsonChoice("65792", mark("RNPS media app")), JsonChoice("131328", mark("System built-in app")),
        JsonChoice("131584", mark("Big daemon")), JsonChoice("16777216", "ShellUI"), JsonChoice("33554432", mark("Daemon")), JsonChoice("67108864", "ShellApp"),
    )

    private val licenses = listOf(
        JsonChoice("\"standard\"", mark("license", "Standard")), JsonChoice("\"free\"", mark("license", "Free")), JsonChoice("\"upgradable\"", mark("Upgradable")),
        JsonChoice("\"demo\"", mark("Demo")), JsonChoice("\"freemium\"", mark("Freemium")),
    )

    /** The kind of license in param.json for the user. */
    fun licenseName(value: String?): String = if (value.isNullOrEmpty()) "" else licenses.firstOrNull { it.json == "\"$value\"" }?.label ?: value

    internal fun create() = JsonFileType("param.json", "sce_sys/", groups(), templates(), ::checkTogether)

    private fun groups() = listOf(
        JsonKeyGroup(mark("General"), listOf(
            JsonKey("titleId", mark("Title ID"), JsonKeyType.Text, firstValue = { "\"PPSA99999\"" }, check = JsonRules::titleId),
            JsonKey("contentId", mark("Content ID"), JsonKeyType.Text, mark("Contains the title ID."), firstValue = { "\"IV9999-PPSA99999_00-XXXXXXXXXXXXXXXX\"" }, check = JsonRules::contentId),
            JsonKey("conceptId", mark("Concept ID"), JsonKeyType.Text, mark("Connects the versions of one game in the store."), firstValue = { "\"99999\"" }, check = JsonRules::digits),
            JsonKey("applicationCategoryType", mark("Type"), JsonKeyType.Choice, choices = categories, firstValue = { "0" }),
            JsonKey("applicationDrmType", mark("License"), JsonKeyType.Choice, choices = licenses, firstValue = { "\"standard\"" }),
            JsonKey("contentBadgeType", mark("Badge type"), JsonKeyType.Number, mark("Games use 1, media apps use 2."), firstValue = { "1" }),
            JsonKey("deeplinkUri", mark("Address to open"), JsonKeyType.Text,
                mark("Web page or system page that opens when the app starts, for example https://www.playstation.com or pssettings:play?mode=settings.")),
            JsonKey("hubAppUri", mark("Hub address"), JsonKeyType.Text),
            JsonKey("versionFileUri", mark("Update address"), JsonKeyType.Text, mark("The file with the newest version on Sony's servers.")),
            JsonKey("backgroundBasematType", mark("Background type"), JsonKeyType.Text),
        )),
        JsonKeyGroup(mark("Versions"), listOf(
            JsonKey("contentVersion", mark("Content version"), JsonKeyType.Text, firstValue = { "\"01.000.000\"" }, check = JsonRules::version),
            JsonKey("masterVersion", mark("Master version"), JsonKeyType.Text, firstValue = { "\"01.00\"" }, check = JsonRules::masterVersion),
            JsonKey("originContentVersion", mark("Origin version"), JsonKeyType.Text, firstValue = { "\"01.000.000\"" }, check = JsonRules::version),
            JsonKey("targetContentVersion", mark("Target version"), JsonKeyType.Text, mark("The version an update builds on, usually the one before."),
                firstValue = { "\"01.000.000\"" }, check = JsonRules::version),
            JsonKey("requiredSystemSoftwareVersion", mark("Required firmware"), JsonKeyType.Firmware, check = JsonRules::firmware),
            JsonKey("sdkVersion", mark("SDK version"), JsonKeyType.Firmware, check = JsonRules::firmware),
        )),
        JsonKeyGroup(mark("Titles"), listOf(JsonKey("localizedParameters", mark("Titles"), JsonKeyType.Languages))),
        JsonKeyGroup(mark("Age limits"), listOf(JsonKey("ageLevel", mark("Age limits"), JsonKeyType.Ages))),
        JsonKeyGroup(mark("Attributes"), listOf(
            JsonKey("attribute", mark("Attribute 1"), JsonKeyType.Number, mark("A number whose bits turn functions on. Put 0x in front to use hexadecimal digits."), check = ::flags),
            JsonKey("attribute2", mark("Attribute 2"), JsonKeyType.Number, check = ::flags),
            JsonKey("attribute3", mark("Attribute 3"), JsonKeyType.Number, check = ::flags),
            JsonKey("downloadDataSize", mark("Download data size"), JsonKeyType.Number, mark("Games use 0, 256, 1024 or 8192."), check = ::notNegative),
            JsonKey("displayLocation", mark("Display location"), JsonKeyType.Number),
            JsonKey("massSize", mark("Mass size"), JsonKeyType.Number),
            JsonKey("serviceLaunchButtonKeyCode", mark("Service button code"), JsonKeyType.Number),
            JsonKey("userDefinedParam1", mark("Custom value 1"), JsonKeyType.Number),
            JsonKey("userDefinedParam2", mark("Custom value 2"), JsonKeyType.Number),
            JsonKey("userDefinedParam3", mark("Custom value 3"), JsonKeyType.Number),
            JsonKey("userDefinedParam4", mark("Custom value 4"), JsonKeyType.Number),
        )),
        JsonKeyGroup(mark("Memory"), listOf(
            JsonKey("kernel.flexibleMemorySize", mark("Flexible memory"), JsonKeyType.Number, mark("In bytes."), check = ::notNegative),
            JsonKey("kernel.cpuPageTableSize", mark("CPU page table"), JsonKeyType.Number, mark("In bytes."), check = ::notNegative),
            JsonKey("kernel.gpuPageTableSize", mark("GPU page table"), JsonKeyType.Number, mark("In bytes."), check = ::notNegative),
            JsonKey("amm.pagetableMemorySizeInMib", mark("AMM page table"), JsonKeyType.Number, mark("In MiB."), check = ::notNegative),
            JsonKey("amm.vaRangeInGib", mark("AMM address range"), JsonKeyType.Number, mark("In GiB."), check = ::notNegative),
            JsonKey("amm.multimapVaRangeInGib", mark("AMM multimap range"), JsonKeyType.Number, mark("In GiB."), check = ::notNegative),
        )),
        JsonKeyGroup(mark("Sharing"), listOf(
            JsonKey("savedata.titleIdForTransferringPs4", mark("Import from PS4"), JsonKeyType.List, mark("Title IDs of PS4 games whose save data the game can import."), check = JsonRules::titleId),
            JsonKey("savedata.titleIdForTransferring", mark("Import from PS5"), JsonKeyType.List, mark("Title IDs of PS5 games whose save data the game can import."), check = JsonRules::titleId),
            JsonKey("savedata.titleIdForSharing", mark("Share save data with"), JsonKeyType.Text, firstValue = { "\"PPSA99999\"" }, check = JsonRules::titleId),
            JsonKey("addcont.serviceIdForSharing", mark("Share add-ons with"), JsonKeyType.List,
                mark("Content IDs without the last part, for example UP9000-PPSA12345_00. Files of games have seven places. Unused ones are blank."),
                firstValue = { List(7) { "\"${" ".repeat(19)}\"" }.joinToString(",", "[", "]") }, check = JsonRules::serviceId, entryLength = 19),
        )),
        JsonKeyGroup(mark("Activities"), listOf(
            JsonKey("gameIntent.permittedIntents", mark("Allowed activities"), JsonKeyType.Intents, choices = listOf(
                JsonChoice("\"launchActivity\"", mark("Start an activity")), JsonChoice("\"joinSession\"", mark("Join a session")),
                JsonChoice("\"launchMultiplayerActivity\"", mark("Multiplayer match")), JsonChoice("\"launchTournamentMatch\"", mark("Tournament match")),
            )),
        )),
        JsonKeyGroup(mark("Creation"), listOf(
            JsonKey("pubtools.creationDate", mark("Created"), JsonKeyType.Text, firstValue = { "\"${dateForm.format(LocalDateTime.now(ZoneOffset.UTC))}\"" }, check = ::date),
            JsonKey("pubtools.toolVersion", mark("Tool version"), JsonKeyType.Text, firstValue = { "\"1.00\"" }),
            JsonKey("pubtools.submission", mark("Made for the store"), JsonKeyType.Switch),
            JsonKey("pubtools.loudnessSnd0", mark("Loudness of the music"), JsonKeyType.Text, mark("For snd0.at9, for example -24.00."), firstValue = { "\"-24.00\"" }),
            JsonKey("psml.mfsrVersion", mark("MFSR version"), JsonKeyType.Text, firstValue = { "\"09.00\"" }),
            JsonKey("systemService.noticeScreenVersion", mark("Notice screen version"), JsonKeyType.Number, firstValue = { "1" }),
            JsonKey("share.overlay_position", mark("Position of the share overlay"), JsonKeyType.Choice, choices = listOf(
                JsonChoice("\"upper_left\"", mark("Top left")), JsonChoice("\"upper_right\"", mark("Top right")), JsonChoice("\"lower_left\"", mark("Bottom left")),
                JsonChoice("\"lower_right\"", mark("Bottom right")),
            ), firstValue = { "\"lower_right\"" }),
            JsonKey("asa.code.asa01", mark("ASA code 01"), JsonKeyType.Text),
            JsonKey("asa.code.asa09", mark("ASA code 09"), JsonKeyType.Text),
            JsonKey("asa.code.asa10", mark("ASA code 10"), JsonKeyType.Text),
            JsonKey("asa.sign", mark("ASA signature"), JsonKeyType.List),
        )),
    )

    private fun templates(): List<JsonTemplate> {
        val english = listOf(JsonRegions.language("en-US"))
        return listOf(
            JsonTemplate(mark("Homebrew"), mark("Typical values for homebrew: free license, any firmware."), ::homebrew),
            JsonTemplate(mark("App"), mark("Default values with one language.")) { application(english, emptyList()) },
            JsonTemplate(mark("App in all languages"), mark("Default values with 30 languages and an age limit for every country.")) { application(JsonRegions.languages, JsonRegions.countries) },
            JsonTemplate(mark("Shortcut"), mark("Opens a web page or a system page."), ::shortcut),
            JsonTemplate(mark("Media app"), mark("Default values for a media app.")) { application(english, emptyList(), category = 65536, badge = 2) },
        )
    }

    private fun application(languages: List<JsonRegion>, countries: List<JsonRegion>, category: Int = 0, badge: Int = 1): String {
        val ages = countries.joinToString("") { "    \"${it.code}\": 0,\n" }
        // Sorted like the files of the PS5: "defaultLanguage" stands between "de-DE" and "el-GR".
        val titles = (languages.map { it.code to "    \"${it.code}\": {\n      \"titleName\": \"Title name\"\n    }" } + (JsonRegions.DEFAULT_LANGUAGE to "    \"defaultLanguage\": \"en-US\""))
            .sortedBy { it.first }.joinToString(",\n") { it.second }
        return """
            |{
            |  "ageLevel": {
            |$ages    "default": 0
            |  },
            |  "applicationCategoryType": $category,
            |  "applicationDrmType": "standard",
            |  "attribute": 0,
            |  "attribute2": 0,
            |  "attribute3": 0,
            |  "conceptId": "99999",
            |  "contentBadgeType": $badge,
            |  "contentId": "IV9999-PPSA99999_00-XXXXXXXXXXXXXXXX",
            |  "contentVersion": "01.000.000",
            |  "downloadDataSize": 0,
            |  "localizedParameters": {
            |$titles
            |  },
            |  "masterVersion": "01.00",
            |  "titleId": "PPSA99999"
            |}
            |
        """.toFile()
    }

    private fun homebrew(): String = """
        |{
        |  "ageLevel": {
        |    "default": 0
        |  },
        |  "applicationCategoryType": 0,
        |  "applicationDrmType": "free",
        |  "attribute": 0,
        |  "attribute2": 0,
        |  "attribute3": 0,
        |  "conceptId": "99999",
        |  "contentBadgeType": 1,
        |  "contentId": "UP9000-PPSA99999_00-HOMEBREW00000000",
        |  "contentVersion": "01.000.000",
        |  "downloadDataSize": 256,
        |  "gameIntent": {
        |    "permittedIntents": [
        |      {
        |        "intentType": "launchActivity"
        |      }
        |    ]
        |  },
        |  "localizedParameters": {
        |    "defaultLanguage": "en-US",
        |    "en-US": {
        |      "titleName": "Homebrew"
        |    }
        |  },
        |  "masterVersion": "01.00",
        |  "pubtools": {
        |    "creationDate": "${dateForm.format(LocalDateTime.now())}",
        |    "loudnessSnd0": "-24.00",
        |    "toolVersion": "2.00"
        |  },
        |  "requiredSystemSoftwareVersion": "0x0000000000000000",
        |  "sdkVersion": "0x0000000000000000",
        |  "titleId": "PPSA99999",
        |  "versionFileUri": ""
        |}
        |
    """.toFile()

    private fun shortcut(): String = """
        |{
        |  "ageLevel": {
        |    "default": 0
        |  },
        |  "applicationCategoryType": 0,
        |  "applicationDrmType": "free",
        |  "attribute": 0,
        |  "attribute2": 0,
        |  "attribute3": 0,
        |  "conceptId": "99999",
        |  "contentBadgeType": 2,
        |  "contentId": "IV9999-NPXS12345_00-XXXXXXXXXXXXXXXX",
        |  "contentVersion": "01.000.000",
        |  "deeplinkUri": "https://www.playstation.com",
        |  "localizedParameters": {
        |    "defaultLanguage": "en-US",
        |    "en-US": {
        |      "titleName": "Shortcut"
        |    }
        |  },
        |  "masterVersion": "01.00",
        |  "titleId": "NPXS12345"
        |}
        |
    """.toFile()

    /** The files of the PS5 have the line ends of Windows. */
    private fun String.toFile(): String = trimMargin().replace("\n", "\r\n")

    private fun flags(text: String): String? = if (JsonRules.parseNumber(text)?.let { it in 0..0xFFFFFFFFL } == true) null else t("Use a number from 0 to 4294967295.")

    private fun notNegative(text: String): String? = if (JsonRules.parseNumber(text)?.let { it >= 0 } == true) null else t("Use 0 or a larger number.")

    private fun date(text: String): String? = try {
        if (text.isNotEmpty()) dateForm.parse(text)
        null
    } catch (_: DateTimeParseException) {
        t("Use the format 2026-01-31 12:00:00.")
    }

    /** Rules between several values. */
    private fun checkTogether(root: JsonGroup): List<JsonIssue> {
        val issues = ArrayList<JsonIssue>()
        val title = root.text("titleId").trim()
        val content = root.text("contentId").trim()
        if (title.isEmpty()) issues += JsonIssue("titleId", t("Title ID: The value is missing."))
        // Homebrew works without a content ID, so only a wrong one is reported.
        if (content.isNotEmpty() && title.isNotEmpty() && JsonRules.contentId(content) == null && content.substring(7, 16) != title)
            issues += JsonIssue("contentId", t("Content ID: It contains {0}, but the title ID is {1}.", content.substring(7, 16), title))

        val titles = root.find("localizedParameters") as? JsonGroup ?: return issues + JsonIssue("localizedParameters", t("Titles: No title is set."))
        val language = titles.text(JsonRegions.DEFAULT_LANGUAGE)
        if (language.isEmpty()) issues += JsonIssue("localizedParameters", t("Titles: The default language is missing."))
        else if (titles.text(language, JsonRegions.TITLE_NAME).isBlank())
            issues += JsonIssue("localizedParameters", t("Titles: The default language {0} has no title.", JsonRegions.languageName(language)))
        return issues
    }
}
