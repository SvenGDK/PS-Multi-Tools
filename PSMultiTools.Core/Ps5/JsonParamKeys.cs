using System.Globalization;
using System.Text.Json.Nodes;

namespace PSMultiTools.Core.Ps5;

/// <summary>The keys of param.json. Names, forms and typical values were checked against the files of real applications.</summary>
internal static class JsonParamKeys
{
    /// <summary>applicationCategoryType with the names the program uses.</summary>
    public static IReadOnlyList<JsonChoice> Categories { get; } =
    [
        new("0", Mark("Game")), new("65536", Mark("Media app")), new("65792", Mark("RNPS media app")), new("131328", Mark("System built-in app")),
        new("131584", Mark("Big daemon")), new("16777216", "ShellUI"), new("33554432", Mark("Daemon")), new("67108864", "ShellApp"),
    ];

    private static readonly JsonChoice[] Licenses =
        [new("\"standard\"", Mark("Standard", "license")), new("\"free\"", Mark("Free", "license")), new("\"upgradable\"", Mark("Upgradable")), new("\"demo\"", Mark("Demo")), new("\"freemium\"", Mark("Freemium"))];

    /// <summary>The kind of license in param.json for the user.</summary>
    public static string LicenseName(string? value) => value is not { Length: > 0 } ? "" : Array.Find(Licenses, l => l.Json == $"\"{value}\"")?.Label ?? value;

    public static JsonFileType Create() => new("param.json",
    [
        new(Mark("General"),
        [
            new("titleId", Mark("Title ID"), JsonKeyType.Text) { Check = JsonRules.TitleId, Start = "\"PPSA99999\"" },
            new("contentId", Mark("Content ID"), JsonKeyType.Text) { Check = JsonRules.ContentId, Start = "\"IV9999-PPSA99999_00-XXXXXXXXXXXXXXXX\"", Help = Mark("Contains the title ID.") },
            new("conceptId", Mark("Concept ID"), JsonKeyType.Text) { Check = JsonRules.Digits, Start = "\"99999\"", Help = Mark("Connects the versions of one game in the store.") },
            new("applicationCategoryType", Mark("Type"), JsonKeyType.Choice) { Choices = Categories, Start = "0" },
            new("applicationDrmType", Mark("License"), JsonKeyType.Choice) { Choices = Licenses, Start = "\"standard\"" },
            new("contentBadgeType", Mark("Badge type"), JsonKeyType.Number) { Start = "1", Help = Mark("Games use 1, media apps use 2.") },
            new("deeplinkUri", Mark("Address to open"), JsonKeyType.Text)
                { Help = Mark("Web page or system page that opens when the app starts, for example https://www.playstation.com or pssettings:play?mode=settings.") },
            new("hubAppUri", Mark("Hub address"), JsonKeyType.Text),
            new("versionFileUri", Mark("Update address"), JsonKeyType.Text) { Help = Mark("The file with the newest version on Sony's servers.") },
            new("backgroundBasematType", Mark("Background type"), JsonKeyType.Text),
        ]),
        new(Mark("Versions"),
        [
            new("contentVersion", Mark("Content version"), JsonKeyType.Text) { Check = JsonRules.Version, Start = "\"01.000.000\"" },
            new("masterVersion", Mark("Master version"), JsonKeyType.Text) { Check = JsonRules.MasterVersion, Start = "\"01.00\"" },
            new("originContentVersion", Mark("Origin version"), JsonKeyType.Text) { Check = JsonRules.Version, Start = "\"01.000.000\"" },
            new("targetContentVersion", Mark("Target version"), JsonKeyType.Text) { Check = JsonRules.Version, Start = "\"01.000.000\"", Help = Mark("The version an update builds on, usually the one before.") },
            new("requiredSystemSoftwareVersion", Mark("Required firmware"), JsonKeyType.Firmware) { Check = JsonRules.Firmware },
            new("sdkVersion", Mark("SDK version"), JsonKeyType.Firmware) { Check = JsonRules.Firmware },
        ]),
        new(Mark("Titles"), [new("localizedParameters", Mark("Titles"), JsonKeyType.Languages)]),
        new(Mark("Age limits"), [new("ageLevel", Mark("Age limits"), JsonKeyType.Ages)]),
        new(Mark("Attributes"),
        [
            new("attribute", Mark("Attribute 1"), JsonKeyType.Number) { Check = Flags, Help = Mark("A number whose bits turn functions on. Put 0x in front to use hexadecimal digits.") },
            new("attribute2", Mark("Attribute 2"), JsonKeyType.Number) { Check = Flags },
            new("attribute3", Mark("Attribute 3"), JsonKeyType.Number) { Check = Flags },
            new("downloadDataSize", Mark("Download data size"), JsonKeyType.Number) { Check = NotNegative, Help = Mark("Games use 0, 256, 1024 or 8192.") },
            new("displayLocation", Mark("Display location"), JsonKeyType.Number),
            new("massSize", Mark("Mass size"), JsonKeyType.Number),
            new("serviceLaunchButtonKeyCode", Mark("Service button code"), JsonKeyType.Number),
            new("userDefinedParam1", Mark("Custom value 1"), JsonKeyType.Number),
            new("userDefinedParam2", Mark("Custom value 2"), JsonKeyType.Number),
            new("userDefinedParam3", Mark("Custom value 3"), JsonKeyType.Number),
            new("userDefinedParam4", Mark("Custom value 4"), JsonKeyType.Number),
        ]),
        new(Mark("Memory"),
        [
            new("kernel.flexibleMemorySize", Mark("Flexible memory"), JsonKeyType.Number) { Check = NotNegative, Help = Mark("In bytes.") },
            new("kernel.cpuPageTableSize", Mark("CPU page table"), JsonKeyType.Number) { Check = NotNegative, Help = Mark("In bytes.") },
            new("kernel.gpuPageTableSize", Mark("GPU page table"), JsonKeyType.Number) { Check = NotNegative, Help = Mark("In bytes.") },
            new("amm.pagetableMemorySizeInMib", Mark("AMM page table"), JsonKeyType.Number) { Check = NotNegative, Help = Mark("In MiB.") },
            new("amm.vaRangeInGib", Mark("AMM address range"), JsonKeyType.Number) { Check = NotNegative, Help = Mark("In GiB.") },
            new("amm.multimapVaRangeInGib", Mark("AMM multimap range"), JsonKeyType.Number) { Check = NotNegative, Help = Mark("In GiB.") },
        ]),
        new(Mark("Sharing"),
        [
            new("savedata.titleIdForTransferringPs4", Mark("Import from PS4"), JsonKeyType.List) { Check = JsonRules.TitleId, Help = Mark("Title IDs of PS4 games whose save data the game can import.") },
            new("savedata.titleIdForTransferring", Mark("Import from PS5"), JsonKeyType.List) { Check = JsonRules.TitleId, Help = Mark("Title IDs of PS5 games whose save data the game can import.") },
            new("savedata.titleIdForSharing", Mark("Share save data with"), JsonKeyType.Text) { Check = JsonRules.TitleId, Start = "\"PPSA99999\"" },
            new("addcont.serviceIdForSharing", Mark("Share add-ons with"), JsonKeyType.List)
            {
                Check = JsonRules.ServiceId, EntryLength = 19, Help = Mark("Content IDs without the last part, for example UP9000-PPSA12345_00. Files of games have seven places. Unused ones are blank."),
                Start = $"[{string.Join(',', Enumerable.Repeat($"\"{new string(' ', 19)}\"", 7))}]",
            },
        ]),
        new(Mark("Activities"),
        [
            new("gameIntent.permittedIntents", Mark("Allowed activities"), JsonKeyType.Intents)
            {
                Choices =
                [
                    new("\"launchActivity\"", Mark("Start an activity")), new("\"joinSession\"", Mark("Join a session")),
                    new("\"launchMultiplayerActivity\"", Mark("Multiplayer match")), new("\"launchTournamentMatch\"", Mark("Tournament match")),
                ],
            },
        ]),
        new(Mark("Creation"),
        [
            new("pubtools.creationDate", Mark("Created"), JsonKeyType.Text) { Check = Date, Start = $"\"{DateTime.UtcNow.ToString("yyyy-MM-dd HH:mm:ss", CultureInfo.InvariantCulture)}\"" },
            new("pubtools.toolVersion", Mark("Tool version"), JsonKeyType.Text) { Start = "\"1.00\"" },
            new("pubtools.submission", Mark("Made for the store"), JsonKeyType.Switch),
            new("pubtools.loudnessSnd0", Mark("Loudness of the music"), JsonKeyType.Text) { Start = "\"-24.00\"", Help = Mark("For snd0.at9, for example -24.00.") },
            new("psml.mfsrVersion", Mark("MFSR version"), JsonKeyType.Text) { Start = "\"09.00\"" },
            new("systemService.noticeScreenVersion", Mark("Notice screen version"), JsonKeyType.Number) { Start = "1" },
            new("share.overlay_position", Mark("Position of the share overlay"), JsonKeyType.Choice)
            {
                Choices = [new("\"upper_left\"", Mark("Top left")), new("\"upper_right\"", Mark("Top right")), new("\"lower_left\"", Mark("Bottom left")), new("\"lower_right\"", Mark("Bottom right"))],
                Start = "\"lower_right\"",
            },
            new("asa.code.asa01", Mark("ASA code 01"), JsonKeyType.Text),
            new("asa.code.asa09", Mark("ASA code 09"), JsonKeyType.Text),
            new("asa.code.asa10", Mark("ASA code 10"), JsonKeyType.Text),
            new("asa.sign", Mark("ASA signature"), JsonKeyType.List),
        ]),
    ],
    [
        new(Mark("Homebrew"), Mark("Typical values for homebrew: free license, any firmware."), Homebrew),
        new(Mark("App"), Mark("Default values with one language."), () => Application([JsonRegions.Languages.First(l => l.Code == "en-US")], [])),
        new(Mark("App in all languages"), Mark("Default values with 30 languages and an age limit for every country."), () => Application(JsonRegions.Languages, JsonRegions.Countries)),
        new(Mark("Shortcut"), Mark("Opens a web page or a system page."), Shortcut),
        new(Mark("Media app"), Mark("Default values for a media app."), () => Application([JsonRegions.Languages.First(l => l.Code == "en-US")], [])
            .Replace("\"applicationCategoryType\": 0", "\"applicationCategoryType\": 65536", StringComparison.Ordinal)
            .Replace("\"contentBadgeType\": 1", "\"contentBadgeType\": 2", StringComparison.Ordinal)),
    ], CheckTogether);

    private static string Application(IReadOnlyList<JsonRegion> languages, IReadOnlyList<JsonRegion> countries) => $$"""
        {
          "ageLevel": {
        {{string.Concat(countries.Select(c => $"    \"{c.Code}\": 0,\n"))}}    "default": 0
          },
          "applicationCategoryType": 0,
          "applicationDrmType": "standard",
          "attribute": 0,
          "attribute2": 0,
          "attribute3": 0,
          "conceptId": "99999",
          "contentBadgeType": 1,
          "contentId": "IV9999-PPSA99999_00-XXXXXXXXXXXXXXXX",
          "contentVersion": "01.000.000",
          "downloadDataSize": 0,
          "localizedParameters": {
        {{string.Join(",\n", Titles(languages))}}
          },
          "masterVersion": "01.00",
          "titleId": "PPSA99999"
        }

        """.Replace("\r\n", "\n", StringComparison.Ordinal).Replace("\n", "\r\n", StringComparison.Ordinal);

    /// <summary>Sorted like the files of the PS5: "defaultLanguage" stands between "de-DE" and "el-GR".</summary>
    private static IEnumerable<string> Titles(IReadOnlyList<JsonRegion> languages) => languages
        .Select(l => (Key: l.Code, Text: $"    \"{l.Code}\": {{\n      \"titleName\": \"Title name\"\n    }}"))
        .Append((Key: JsonRegions.DefaultLanguage, Text: "    \"defaultLanguage\": \"en-US\""))
        .OrderBy(e => e.Key, StringComparer.Ordinal).Select(e => e.Text);

    private static string Homebrew() => $$"""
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
            "creationDate": "{{DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss", CultureInfo.InvariantCulture)}}",
            "loudnessSnd0": "-24.00",
            "toolVersion": "2.00"
          },
          "requiredSystemSoftwareVersion": "0x0000000000000000",
          "sdkVersion": "0x0000000000000000",
          "titleId": "PPSA99999",
          "versionFileUri": ""
        }

        """.Replace("\r\n", "\n", StringComparison.Ordinal).Replace("\n", "\r\n", StringComparison.Ordinal);

    private static string Shortcut() => """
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

        """.Replace("\r\n", "\n", StringComparison.Ordinal).Replace("\n", "\r\n", StringComparison.Ordinal);

    private static string? Flags(string text) => JsonRules.TryParseNumber(text, out long number) && number is >= 0 and <= uint.MaxValue ? null : T("Use a number from 0 to 4294967295.");

    private static string? NotNegative(string text) => JsonRules.TryParseNumber(text, out long number) && number >= 0 ? null : T("Use 0 or a larger number.");

    private static string? Date(string text)
        => text.Length == 0 || DateTime.TryParseExact(text, "yyyy-MM-dd HH:mm:ss", CultureInfo.InvariantCulture, DateTimeStyles.None, out _) ? null : T("Use the format 2026-01-31 12:00:00.");

    /// <summary>Rules between several values.</summary>
    private static IEnumerable<JsonIssue> CheckTogether(JsonObject root)
    {
        string title = root.Text("titleId").Trim(), content = root.Text("contentId").Trim();
        if (title.Length == 0) yield return new JsonIssue("titleId", T("Title ID: The value is missing."));
        // Homebrew works without a content ID, so only a wrong one is reported.
        if (content.Length > 0 && title.Length > 0 && JsonRules.ContentId(content) is null && content.Substring(7, 9) != title)
            yield return new JsonIssue("contentId", T($"Content ID: It contains {content.Substring(7, 9)}, but the title ID is {title}."));

        if (root.Find("localizedParameters") is not JsonObject titles) { yield return new JsonIssue("localizedParameters", T("Titles: No title is set.")); yield break; }
        string language = titles.Text(JsonRegions.DefaultLanguage);
        if (language.Length == 0) yield return new JsonIssue("localizedParameters", T("Titles: The default language is missing."));
        else if (titles.Text(language, JsonRegions.TitleName).Trim().Length == 0)
            yield return new JsonIssue("localizedParameters", T($"Titles: The default language {JsonRegions.LanguageName(language)} has no title."));
    }
}
