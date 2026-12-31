import Foundation

/// The keys of param.json. Names, forms and typical values were checked against the files of real applications.
enum JsonParamKeys {
    /// applicationCategoryType with the names the program uses.
    static let categories: [JsonChoice] = [
        JsonChoice(json: "0", name: mark("Game")), JsonChoice(json: "65536", name: mark("Media app")), JsonChoice(json: "65792", name: mark("RNPS media app")),
        JsonChoice(json: "131328", name: mark("System built-in app")), JsonChoice(json: "131584", name: mark("Big daemon")),
        JsonChoice(json: "16777216", name: "ShellUI"), JsonChoice(json: "33554432", name: mark("Daemon")), JsonChoice(json: "67108864", name: "ShellApp"),
    ]

    private static let licenses: [JsonChoice] = [
        JsonChoice(json: "\"standard\"", name: mark("license", "Standard")), JsonChoice(json: "\"free\"", name: mark("license", "Free")),
        JsonChoice(json: "\"upgradable\"", name: mark("Upgradable")), JsonChoice(json: "\"demo\"", name: mark("Demo")),
        JsonChoice(json: "\"freemium\"", name: mark("Freemium")),
    ]

    private static let intents: [JsonChoice] = [
        JsonChoice(json: "\"launchActivity\"", name: mark("Start an activity")), JsonChoice(json: "\"joinSession\"", name: mark("Join a session")),
        JsonChoice(json: "\"launchMultiplayerActivity\"", name: mark("Multiplayer match")),
        JsonChoice(json: "\"launchTournamentMatch\"", name: mark("Tournament match")),
    ]

    private static let corners: [JsonChoice] = [
        JsonChoice(json: "\"upper_left\"", name: mark("Top left")), JsonChoice(json: "\"upper_right\"", name: mark("Top right")),
        JsonChoice(json: "\"lower_left\"", name: mark("Bottom left")), JsonChoice(json: "\"lower_right\"", name: mark("Bottom right")),
    ]

    /// The kind of license in param.json for the user.
    static func licenseName(_ value: String?) -> String {
        guard let value, !value.isEmpty else { return "" }
        return licenses.first { $0.text == value }?.label ?? value
    }

    static func create() -> JsonFileType {
        let groups: [JsonKeyGroup] = [
            JsonKeyGroup(mark("General"), general), JsonKeyGroup(mark("Versions"), versions),
            JsonKeyGroup(mark("Titles"), [JsonKey("localizedParameters", mark("Titles"), .languages)]),
            JsonKeyGroup(mark("Age limits"), [JsonKey("ageLevel", mark("Age limits"), .ages)]),
            JsonKeyGroup(mark("Attributes"), attributes), JsonKeyGroup(mark("Memory"), memory), JsonKeyGroup(mark("Sharing"), sharing),
            JsonKeyGroup(mark("Activities"), [JsonKey("gameIntent.permittedIntents", mark("Allowed activities"), .intents, choices: intents)]),
            JsonKeyGroup(mark("Creation"), creation),
        ]
        return JsonFileType("param.json", folder: "sce_sys/", groups: groups, templates: templates, checkTogether: checkTogether)
    }

    // Keys

    private static let general: [JsonKey] = [
        JsonKey("titleId", mark("Title ID"), .text, firstValue: { "\"PPSA99999\"" }, check: JsonRules.titleId),
        JsonKey("contentId", mark("Content ID"), .text, mark("Contains the title ID."),
                firstValue: { "\"IV9999-PPSA99999_00-XXXXXXXXXXXXXXXX\"" }, check: JsonRules.contentId),
        JsonKey("conceptId", mark("Concept ID"), .text, mark("Connects the versions of one game in the store."), firstValue: { "\"99999\"" }, check: JsonRules.digits),
        JsonKey("applicationCategoryType", mark("Type"), .choice, choices: categories, firstValue: { "0" }),
        JsonKey("applicationDrmType", mark("License"), .choice, choices: licenses, firstValue: { "\"standard\"" }),
        JsonKey("contentBadgeType", mark("Badge type"), .number, mark("Games use 1, media apps use 2."), firstValue: { "1" }),
        JsonKey("deeplinkUri", mark("Address to open"), .text,
                mark("Web page or system page that opens when the app starts, for example https://www.playstation.com or pssettings:play?mode=settings.")),
        JsonKey("hubAppUri", mark("Hub address"), .text),
        JsonKey("versionFileUri", mark("Update address"), .text, mark("The file with the newest version on Sony's servers.")),
        JsonKey("backgroundBasematType", mark("Background type"), .text),
    ]

    private static let versions: [JsonKey] = [
        JsonKey("contentVersion", mark("Content version"), .text, firstValue: { "\"01.000.000\"" }, check: JsonRules.version),
        JsonKey("masterVersion", mark("Master version"), .text, firstValue: { "\"01.00\"" }, check: JsonRules.masterVersion),
        JsonKey("originContentVersion", mark("Origin version"), .text, firstValue: { "\"01.000.000\"" }, check: JsonRules.version),
        JsonKey("targetContentVersion", mark("Target version"), .text, mark("The version an update builds on, usually the one before."),
                firstValue: { "\"01.000.000\"" }, check: JsonRules.version),
        JsonKey("requiredSystemSoftwareVersion", mark("Required firmware"), .firmware, check: JsonRules.firmware),
        JsonKey("sdkVersion", mark("SDK version"), .firmware, check: JsonRules.firmware),
    ]

    private static let attributes: [JsonKey] = [
        JsonKey("attribute", mark("Attribute 1"), .number, mark("A number whose bits turn functions on. Put 0x in front to use hexadecimal digits."), check: flags),
        JsonKey("attribute2", mark("Attribute 2"), .number, check: flags),
        JsonKey("attribute3", mark("Attribute 3"), .number, check: flags),
        JsonKey("downloadDataSize", mark("Download data size"), .number, mark("Games use 0, 256, 1024 or 8192."), check: notNegative),
        JsonKey("displayLocation", mark("Display location"), .number),
        JsonKey("massSize", mark("Mass size"), .number),
        JsonKey("serviceLaunchButtonKeyCode", mark("Service button code"), .number),
        JsonKey("userDefinedParam1", mark("Custom value 1"), .number),
        JsonKey("userDefinedParam2", mark("Custom value 2"), .number),
        JsonKey("userDefinedParam3", mark("Custom value 3"), .number),
        JsonKey("userDefinedParam4", mark("Custom value 4"), .number),
    ]

    private static let memory: [JsonKey] = [
        JsonKey("kernel.flexibleMemorySize", mark("Flexible memory"), .number, mark("In bytes."), check: notNegative),
        JsonKey("kernel.cpuPageTableSize", mark("CPU page table"), .number, mark("In bytes."), check: notNegative),
        JsonKey("kernel.gpuPageTableSize", mark("GPU page table"), .number, mark("In bytes."), check: notNegative),
        JsonKey("amm.pagetableMemorySizeInMib", mark("AMM page table"), .number, mark("In MiB."), check: notNegative),
        JsonKey("amm.vaRangeInGib", mark("AMM address range"), .number, mark("In GiB."), check: notNegative),
        JsonKey("amm.multimapVaRangeInGib", mark("AMM multimap range"), .number, mark("In GiB."), check: notNegative),
    ]

    private static let sharing: [JsonKey] = [
        JsonKey("savedata.titleIdForTransferringPs4", mark("Import from PS4"), .list, mark("Title IDs of PS4 games whose save data the game can import."),
                check: JsonRules.titleId),
        JsonKey("savedata.titleIdForTransferring", mark("Import from PS5"), .list, mark("Title IDs of PS5 games whose save data the game can import."),
                check: JsonRules.titleId),
        JsonKey("savedata.titleIdForSharing", mark("Share save data with"), .text, firstValue: { "\"PPSA99999\"" }, check: JsonRules.titleId),
        JsonKey("addcont.serviceIdForSharing", mark("Share add-ons with"), .list,
                mark("Content IDs without the last part, for example UP9000-PPSA12345_00. Files of games have seven places. Unused ones are blank."),
                firstValue: { "[" + [String](repeating: "\"" + String(repeating: " ", count: 19) + "\"", count: 7).joined(separator: ",") + "]" },
                check: JsonRules.serviceId, entryLength: 19),
    ]

    private static let creation: [JsonKey] = [
        JsonKey("pubtools.creationDate", mark("Created"), .text, firstValue: { "\"" + now(TimeZone(secondsFromGMT: 0)!) + "\"" }, check: date),
        JsonKey("pubtools.toolVersion", mark("Tool version"), .text, firstValue: { "\"1.00\"" }),
        JsonKey("pubtools.submission", mark("Made for the store"), .switch),
        JsonKey("pubtools.loudnessSnd0", mark("Loudness of the music"), .text, mark("For snd0.at9, for example -24.00."), firstValue: { "\"-24.00\"" }),
        JsonKey("psml.mfsrVersion", mark("MFSR version"), .text, firstValue: { "\"09.00\"" }),
        JsonKey("systemService.noticeScreenVersion", mark("Notice screen version"), .number, firstValue: { "1" }),
        JsonKey("share.overlay_position", mark("Position of the share overlay"), .choice, choices: corners, firstValue: { "\"lower_right\"" }),
        JsonKey("asa.code.asa01", mark("ASA code 01"), .text),
        JsonKey("asa.code.asa09", mark("ASA code 09"), .text),
        JsonKey("asa.code.asa10", mark("ASA code 10"), .text),
        JsonKey("asa.sign", mark("ASA signature"), .list),
    ]

    // New files

    private static let templates: [JsonTemplate] = [
        JsonTemplate(mark("Homebrew"), mark("Typical values for homebrew: free license, any firmware."), homebrew),
        JsonTemplate(mark("App"), mark("Default values with one language.")) { application(english, []) },
        JsonTemplate(mark("App in all languages"), mark("Default values with 30 languages and an age limit for every country.")) {
            application(JsonRegions.languages, JsonRegions.countries)
        },
        JsonTemplate(mark("Shortcut"), mark("Opens a web page or a system page."), shortcut),
        JsonTemplate(mark("Media app"), mark("Default values for a media app.")) { application(english, [], category: 65536, badge: 2) },
    ]

    private static let english: [JsonRegion] = [JsonRegions.language("en-US")]

    private static func application(_ languages: [JsonRegion], _ countries: [JsonRegion], category: Int = 0, badge: Int = 1) -> String {
        let ages = countries.map { "    \"\($0.code)\": 0,\n" }.joined()
        // Sorted like the files of the PS5: "defaultLanguage" stands between "de-DE" and "el-GR".
        var titles = languages.map { (code: $0.code, text: "    \"\($0.code)\": {\n      \"titleName\": \"Title name\"\n    }") }
        titles.append((JsonRegions.defaultLanguage, "    \"defaultLanguage\": \"en-US\""))
        return toFile("""
            {
              "ageLevel": {
            \(ages)    "default": 0
              },
              "applicationCategoryType": \(category),
              "applicationDrmType": "standard",
              "attribute": 0,
              "attribute2": 0,
              "attribute3": 0,
              "conceptId": "99999",
              "contentBadgeType": \(badge),
              "contentId": "IV9999-PPSA99999_00-XXXXXXXXXXXXXXXX",
              "contentVersion": "01.000.000",
              "downloadDataSize": 0,
              "localizedParameters": {
            \(titles.sortedBy(\.code).map(\.text).joined(separator: ",\n"))
              },
              "masterVersion": "01.00",
              "titleId": "PPSA99999"
            }

            """)
    }

    private static func homebrew() -> String {
        toFile("""
            {
              "ageLevel": {
                "default": 0
              },
              "applicationCategoryType": 0,
              "applicationDrmType": "free",
              "attribute": 0,
              "attribute2": 0,
              "attribute3": 0,
              "conceptId": "99999",
              "contentBadgeType": 1,
              "contentId": "UP9000-PPSA99999_00-HOMEBREW00000000",
              "contentVersion": "01.000.000",
              "downloadDataSize": 256,
              "gameIntent": {
                "permittedIntents": [
                  {
                    "intentType": "launchActivity"
                  }
                ]
              },
              "localizedParameters": {
                "defaultLanguage": "en-US",
                "en-US": {
                  "titleName": "Homebrew"
                }
              },
              "masterVersion": "01.00",
              "pubtools": {
                "creationDate": "\(now(.current))",
                "loudnessSnd0": "-24.00",
                "toolVersion": "2.00"
              },
              "requiredSystemSoftwareVersion": "0x0000000000000000",
              "sdkVersion": "0x0000000000000000",
              "titleId": "PPSA99999",
              "versionFileUri": ""
            }

            """)
    }

    private static func shortcut() -> String {
        toFile("""
            {
              "ageLevel": {
                "default": 0
              },
              "applicationCategoryType": 0,
              "applicationDrmType": "free",
              "attribute": 0,
              "attribute2": 0,
              "attribute3": 0,
              "conceptId": "99999",
              "contentBadgeType": 2,
              "contentId": "IV9999-NPXS12345_00-XXXXXXXXXXXXXXXX",
              "contentVersion": "01.000.000",
              "deeplinkUri": "https://www.playstation.com",
              "localizedParameters": {
                "defaultLanguage": "en-US",
                "en-US": {
                  "titleName": "Shortcut"
                }
              },
              "masterVersion": "01.00",
              "titleId": "NPXS12345"
            }

            """)
    }

    /// The files of the PS5 have the line ends of Windows.
    private static func toFile(_ text: String) -> String { text.replacingOccurrences(of: "\n", with: "\r\n") }

    // Checks

    private static func now(_ zone: TimeZone) -> String {
        let format = DateFormatter()
        format.calendar = Calendar(identifier: .gregorian)
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = zone
        format.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return format.string(from: Date())
    }

    private static func flags(_ text: String) -> String? {
        JsonRules.parseNumber(text).map((0...0xFFFF_FFFF).contains) == true ? nil : t("Use a number from 0 to 4294967295.")
    }

    private static func notNegative(_ text: String) -> String? { JsonRules.parseNumber(text).map { $0 >= 0 } == true ? nil : t("Use 0 or a larger number.") }

    private static let dateForm = Pattern("([0-9]{4})-([0-9]{2})-([0-9]{2}) ([0-9]{2}):([0-9]{2}):([0-9]{2})")

    private static func date(_ text: String) -> String? { text.isEmpty || isDate(text) ? nil : t("Use the format 2026-01-31 12:00:00.") }

    private static func isDate(_ text: String) -> Bool {
        guard let match = dateForm.matchEntire(text) else { return false }
        let parts = match.groups.dropFirst().compactMap { Int($0) }
        let (year, month, day) = (parts[0], parts[1], parts[2])
        guard year > 0, (1...12).contains(month), day > 0, parts[3] < 24, parts[4] < 60, parts[5] < 60 else { return false }
        let isLeapYear = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
        return day <= [31, isLeapYear ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][month - 1]
    }

    /// Rules between several values.
    private static func checkTogether(_ root: JsonGroup) -> [JsonIssue] {
        var issues: [JsonIssue] = []
        let title = root.text("titleId").trim()
        let content = root.text("contentId").trim()
        if title.isEmpty { issues.append(JsonIssue(path: "titleId", text: t("Title ID: The value is missing."))) }
        // Homebrew works without a content ID, so only a wrong one is reported.
        if !content.isEmpty && !title.isEmpty && JsonRules.contentId(content) == nil {
            let own = String(content.dropFirst(7).prefix(9))
            if own != title { issues.append(JsonIssue(path: "contentId", text: t("Content ID: It contains {0}, but the title ID is {1}.", own, title))) }
        }

        guard let titles = root.find("localizedParameters") as? JsonGroup else {
            return issues + [JsonIssue(path: "localizedParameters", text: t("Titles: No title is set."))]
        }
        let language = titles.text(JsonRegions.defaultLanguage)
        if language.isEmpty {
            issues.append(JsonIssue(path: "localizedParameters", text: t("Titles: The default language is missing.")))
        } else if titles.text(language, JsonRegions.titleName).isBlank {
            issues.append(JsonIssue(path: "localizedParameters", text: t("Titles: The default language {0} has no title.", JsonRegions.languageName(language))))
        }
        return issues
    }
}
