using System.Globalization;
using PSMultiTools.Core.Consoles;

namespace PSMultiTools.Core.Formats;

/// <summary>How a value is shown and edited.</summary>
public enum SfoDisplay
{
    Text,
    LongText,
    Number,

    /// <summary>A version stored as digits of a hexadecimal number: 0x05050000 is 5.05.</summary>
    Version,

    /// <summary>One of several known values.</summary>
    Choice,

    /// <summary>A number whose bits are switches.</summary>
    Flags,

    /// <summary>Bytes that are no text.</summary>
    Data,
}

/// <summary>A known value of a parameter.</summary>
public sealed record SfoChoice(string Value, string Label)
{
    public string Label { get => T(field); init; } = Label;
}

/// <summary>One switch inside of a number.</summary>
/// <param name="IsHelper">Belongs to other switches and is not worth a mention in a description.</param>
public sealed record SfoFlag(uint Mask, string Label, bool IsHelper = false)
{
    public string Label { get => T(field); init; } = Label;

    /// <summary>Switches that have to be on together with this one.</summary>
    public uint Needs { get; init; }
}

/// <summary>What is known about one parameter.</summary>
public sealed record SfoKeyInfo(string Key, string Label, SfoType Type, int MaxLength, SfoDisplay Display)
{
    public string Label { get => T(field); init; } = Label;

    /// <summary>Known values of a <see cref="SfoDisplay.Choice"/>.</summary>
    public IReadOnlyList<SfoChoice> Choices { get; init; } = [];

    /// <summary>Example of the expected form, for example "01.00".</summary>
    public string Example { get; init; } = "";

    public string? Help { get; init; }

    /// <summary>Only some files have it, so forms show it when the file contains it.</summary>
    public bool IsRare { get; init; }
}

/// <summary>The known parameters of PARAM.SFO with names, sizes and the meaning of their values.</summary>
public static class SfoKeys
{
    private static readonly SfoChoice[] Levels = [new("0", Mark("0 (not set)")), .. Enumerable.Range(1, 11).Select(i => new SfoChoice(i.ToString(CultureInfo.InvariantCulture), i.ToString(CultureInfo.InvariantCulture)))];
    private static readonly string[] ButtonPatterns = [Mark("Pattern 1"), Mark("Pattern 2"), Mark("Pattern 3"), Mark("Pattern 4"), Mark("Pattern 5"), Mark("Pattern 6"), Mark("Pattern 7"), Mark("Pattern 8")];
    private static readonly SfoChoice[] NoYes = [new("0", Mark("No")), new("1", Mark("Yes"))];
    private static readonly SfoChoice[] Bootable = [new("0", Mark("No")), new("1", Mark("Yes (mode 1)")), new("2", Mark("Yes (mode 2)"))];

    private static readonly SfoChoice[] Ps3Categories =
    [
        new("HG", Mark("HDD game")), new("DG", Mark("Disc game")), new("GD", Mark("Game data")), new("SD", Mark("Save data")), new("1P", Mark("PS1 classic")), new("2P", Mark("PS2 classic")), new("2G", Mark("PS2 game, installed")), new("2D", Mark("PS2 data")),
        new("MN", Mark("PSP mini")), new("PE", Mark("PSP remaster")), new("PP", Mark("PSP game")), new("MS", Mark("PSP save data")), new("AP", Mark("Photo app")), new("AM", Mark("Music app")), new("AV", Mark("Video app")), new("AT", Mark("TV app")), new("AS", Mark("App streaming")),
        new("BV", Mark("Broadcast video")), new("WT", Mark("Web TV")), new("HM", Mark("PlayStation Home")), new("CB", Mark("Network")), new("SF", Mark("Storefront")), new("AR", Mark("Autoinstall folder")), new("DP", Mark("Disc packages")), new("IP", Mark("Installation package")),
        new("TR", Mark("Theme folder")), new("VR", Mark("Video folder")), new("VI", Mark("Video")), new("XR", Mark("Extra folder")), new("DM", Mark("Disc movie")),
    ];

    private static readonly SfoChoice[] PspCategories =
    [
        new("UG", Mark("UMD game")), new("MG", Mark("Memory Stick game")), new("EG", Mark("PSP game for the internal storage")), new("ME", Mark("PS1 classic")), new("PG", Mark("Game update")), new("MA", Mark("App")), new("MS", Mark("Save data")), new("WG", Mark("WLAN game")),
    ];

    /// <summary>PS4 and PS Vita share these codes.</summary>
    private static readonly SfoChoice[] AppCategories =
    [
        new("gd", Mark("Game or app")), new("gp", Mark("Update")), new("ac", Mark("Add-on")), new("sd", Mark("Save data")), new("bd", Mark("Blu-ray disc")), new("gc", Mark("Game content")), new("gda", Mark("System app")), new("gdb", Mark("System app (gdb)")), new("gdc", Mark("Large app")),
        new("gdd", Mark("Background app")), new("gde", Mark("Mini app or video service")), new("gdk", Mark("Video service, web app")), new("gdl", Mark("PS Cloud beta app")), new("gdO", Mark("PS2 classic")), new("gpc", Mark("Update of a large app")), new("gpd", Mark("Update of a background app")),
        new("gpe", Mark("Update of a mini app")), new("gpk", Mark("Update of a web app")), new("gpl", Mark("Update of a PS Cloud beta app")), new("la", Mark("LiveArea")), new("wda", Mark("System app (wda)")),
    ];

    private static readonly string[] Languages =
    [
        Mark("Japanese"), Mark("English (US)"), Mark("French"), Mark("Spanish"), Mark("German"), Mark("Italian"), Mark("Dutch"), Mark("Portuguese"), Mark("Russian"), Mark("Korean"), Mark("Chinese (traditional)"), Mark("Chinese (simplified)"), Mark("Finnish"), Mark("Swedish"), Mark("Danish"), Mark("Norwegian"), Mark("Polish"),
        Mark("Portuguese (Brazil)"), Mark("English (UK)"), Mark("Turkish"), Mark("Spanish (Latin America)"), Mark("Arabic"), Mark("French (Canada)"), Mark("Czech"), Mark("Hungarian"), Mark("Greek"), Mark("Romanian"), Mark("Thai"), Mark("Vietnamese"), Mark("Indonesian"), Mark("Ukrainian"),
    ];

    private static readonly SfoFlag[] Resolutions = [new(8, "1080p"), new(4, "720p"), new(32, "576p (16:9)"), new(2, "576p"), new(16, "480p (16:9)"), new(1, "480p")];

    private static readonly SfoFlag[] SoundFormats = [new(0x10, "LPCM 7.1"), new(0x4, "LPCM 5.1"), new(0x1, "LPCM 2.0"), new(0x200, "DTS") { Needs = 0x2 }, new(0x100, Mark("Dolby Digital")) { Needs = 0x2 }, new(0x2, Mark("Needed for Dolby Digital and DTS"), IsHelper: true)];

    private static readonly SfoFlag[] DeniedRegions =
    [
        new(0x1, Mark("Japan")), new(0x2, Mark("USA and Canada")), new(0x4, Mark("Europe, Middle East and Africa")), new(0x8, Mark("Korea")), new(0x10, Mark("United Kingdom and Ireland")), new(0x20, Mark("Mexico, Central and South America")),
        new(0x40, Mark("Australia and New Zealand")), new(0x80, Mark("Singapore and Malaysia")), new(0x100, Mark("Taiwan")), new(0x200, Mark("Russia, Ukraine, India and Central Asia")), new(0x400, Mark("China")), new(0x800, Mark("Hong Kong")),
    ];

    private static readonly SfoFlag[] Ps3Attributes =
    [
        new(0x1, Mark("Remote Play on the PSP")), new(0x4, Mark("Remote Play on the PSP, version 2 (with version 1)")) { Needs = 0x1 }, new(0x80, Mark("Remote Play on the PS Vita")), new(0x2, Mark("Can be copied to the PSP")),
        new(0x8, Mark("XMB is always on in the game")), new(0x10, Mark("XMB is off in the game")), new(0x20, Mark("Your own background music in the game")), new(0x40, Mark("System voice chat")),
        new(0x800000, Mark("Supports the Move controller")), new(0x100, Mark("Warning: Move controller")), new(0x200, Mark("Warning: navigation controller (with Move)")) { Needs = 0x100 }, new(0x400, Mark("Warning: PlayStation Eye (with Move)")) { Needs = 0x100 },
        new(0x800, Mark("Notice: Move calibration")), new(0x1000, Mark("Warning: stereoscopic 3D")), new(0x2000, Mark("Notice: PlayStation Now beta")),
        new(0x10000, Mark("Disc installs data")), new(0x20000, Mark("Disc has packages (PS3_EXTRA)")), new(0x80000, Mark("Game can be bought")), new(0x100000, Mark("License rule")), new(0x400000, Mark("No license logo")),
        new(0x200000, Mark("PC Engine emulator")), new(0x4000000, Mark("NEOGEO emulator (with PC Engine)")) { Needs = 0x200000 },
    ];

    /// <summary>An update carries over these groups of values into the installed game.</summary>
    private static readonly SfoFlag[] Ps3UpdateAttributes =
    [
        new(0x40000, Mark("Replaces resolutions, sound formats and Remote Play")), new(0x100000, Mark("Replaces the XMB settings")), new(0x200000, Mark("Replaces the Move warnings")), new(0x400000, Mark("Replaces the 3D warning")), new(0x800000, Mark("Replaces the Move support")),
    ];

    private static readonly SfoFlag[] Ps4Attributes =
    [
        new(0x1, Mark("Supports logout of the first user")), new(0x2, Mark("Cross is the enter button in system dialogs")), new(0x20, Mark("The system chooses the enter button in dialogs")), new(0x4, Mark("PS Move warning in the options menu")),
        new(0x8, Mark("Supports stereoscopic 3D")), new(0x10, Mark("Is suspended by the PS button")), new(0x100, Mark("Is suspended by the PS button in special resolutions")), new(0x40, Mark("Changes the Share menu")), new(0x80, Mark("Automatic scaling")),
        new(0x200, Mark("HDCP is on")), new(0x400, Mark("HDCP is off (apps that are not games)")), new(0x10000000, Mark("Is not suspended when HDCP is lowered")), new(0x40000000, Mark("Expects HDCP 2.2 at startup")),
        new(0x4000, Mark("Supports PlayStation VR")), new(0x4000000, Mark("Needs PlayStation VR")), new(0x1000000, Mark("Supports large VR apps")), new(0x800000, Mark("Supports PS4 Pro (NEO mode)")), new(0x20000000, Mark("Supports HDR")),
        new(0x8000, Mark("CPU mode with 6 cores")), new(0x10000, Mark("CPU mode with 7 cores")), new(0x800, Mark("No limit for USB folders")), new(0x1000, Mark("Checks the sign-up")), new(0x2000, Mark("Update over 25 GB")), new(0x40000, Mark("Uses extra USB sound")),
        new(0x80000, Mark("Save data over 1 GB")), new(0x100000, Mark("Uses the HEVC decoder")), new(0x200000, Mark("Limits background downloads")), new(0x400000, Mark("Better NP signaling messages")), new(0x2000000, Mark("Text to speech")),
        new(0x8000000, Mark("Shrinks the download data")), new(0x80000000, Mark("Checks the license on the disc")),
    ];

    private static readonly SfoFlag[] Ps4Attributes2 =
    [
        new(0x1, Mark("Initial data for the disc")), new(0x2, Mark("Supports video recording")), new(0x4, Mark("Supports content search")), new(0x8, Mark("Compatible content format")), new(0x10, Mark("PS VR: eye distance is off")), new(0x20, Mark("PS VR: eye distance can change")),
        new(0x40, Mark("Can resize the download data")), new(0x2000, Mark("Can resize the download data 1")), new(0x400, Mark("Download data version 2")), new(0x80, Mark("No system speech in the bitstream")), new(0x100, Mark("Separate broadcast mode")),
        new(0x200, Mark("No dummy load for PS Move tracking")), new(0x800, Mark("One-on-one matches with an old SDK")), new(0x1000, Mark("Team tournaments with an old SDK")), new(0x40000, Mark("Free-for-all tournaments")), new(0x4000, Mark("256 MB of additional flexible memory")),
        new(0x8000, Mark("2 MB pages (1)")), new(0x10000, Mark("2 MB pages (2)")), new(0x20000, Mark("Save data backup uses the disk budget of the app")), new(0x400000, Mark("Faster save data")), new(0x100000, Mark("Uses the scheduler of SDK 6.50")), new(0x200000, Mark("Uses the library HubAppUtil")),
    ];

    private static readonly SfoFlag[] VitaAttributes =
    [
        new(0x2, Mark("Uses the location")), new(0x80, Mark("Shows the information bar at startup")), new(0x100, Mark("White information bar")), new(0x200, Mark("Transparent information bar")), new(0x400, Mark("Trial that can be upgraded")),
        new(0x200000, Mark("Health warning in the manual")), new(0x2000000, Mark("Uses the Twitter dialog")), new(0x8000, Mark("No communication zone")), new(0x10000, Mark("No LiveArea screenshot")), new(0x4000000, Mark("Runs in the background")),
        new(0x8000000, Mark("Teleport")), new(0x10000000, Mark("No touch emulation")),
    ];

    private static readonly Dictionary<ConsoleId, SfoKeyInfo[]> Known = new()
    {
        [ConsoleId.PS3] =
        [
            Text("TITLE", Mark("Title"), 128), Text("TITLE_ID", Mark("Title ID"), 16, "NPEB00001"), Text("CONTENT_ID", Mark("Content ID"), 48, "EP0001-NPEB00001_00-0000000000000000"), Choice("CATEGORY", Mark("Category"), Ps3Categories, SfoType.Text, 4),
            Text("VERSION", Mark("Version"), 8, "01.00"), Text("APP_VER", Mark("App version"), 8, "01.00"), Text("PS3_SYSTEM_VER", Mark("Required firmware"), 8, "04.8000"), Choice("PARENTAL_LEVEL", Mark("Parental level"), Levels), Choice("BOOTABLE", Mark("Can be started"), Bootable),
            Text("NP_COMMUNICATION_ID", Mark("NP communication ID"), 16, "NPWR00001_00"), Flags("RESOLUTION", Mark("Resolutions")), Flags("SOUND_FORMAT", Mark("Sound formats")), Flags("ATTRIBUTE", Mark("Attributes")),
            Text("TARGET_APP_VER", Mark("App version to update"), 8, "01.00", rare: true), Flags("REGION_DENY", Mark("Blocked regions"), rare: true), Text("SUB_TITLE", Mark("Subtitle"), 128, rare: true), Long("DETAIL", Mark("Details"), 1024), Long("LICENSE", Mark("License text"), 512),
            Text("GAMEDATA_ID", Mark("Game data ID"), 32, rare: true), Text("PATCH_FILE", Mark("Patch file"), 32, rare: true), Number("ITEM_PRIORITY", Mark("Priority in the list")), Number("LANG", Mark("Language number")), Number("XMB_APPS", Mark("XMB apps")),
            Text("SAVEDATA_DIRECTORY", Mark("Save data folder"), 64, rare: true), Text("SAVEDATA_LIST_PARAM", Mark("Save data list value"), 8, rare: true), new("ACCOUNT_ID", Mark("Account ID"), SfoType.TextUnterminated, 16, SfoDisplay.Text) { IsRare = true },
            Data("PARAMS", Mark("Save data settings"), 1024), Data("PARAMS2", Mark("Save data settings 2"), 12), Text("NPCOMMID", Mark("NP communication ID"), 16, rare: true), Data("PADDING", Mark("Filler"), 8), Number("SOURCE", Mark("Source")),
            Choice("PARENTAL_LEVEL_A", Mark("Parental level (America)"), Levels, rare: true), Choice("PARENTAL_LEVEL_C", Mark("Parental level (China)"), Levels, rare: true),
            Choice("PARENTAL_LEVEL_E", Mark("Parental level (Europe)"), Levels, rare: true), Choice("PARENTAL_LEVEL_H", Mark("Parental level (Hong Kong)"), Levels, rare: true),
            Choice("PARENTAL_LEVEL_J", Mark("Parental level (Japan)"), Levels, rare: true), Choice("PARENTAL_LEVEL_K", Mark("Parental level (Korea)"), Levels, rare: true),
        ],
        [ConsoleId.PS4] =
        [
            Text("TITLE", Mark("Title"), 128), Text("TITLE_ID", Mark("Title ID"), 12, "CUSA00001"), Text("CONTENT_ID", Mark("Content ID"), 48, "EP0001-CUSA00001_00-0000000000000000"), Choice("CATEGORY", Mark("Category"), AppCategories, SfoType.Text, 4),
            Text("VERSION", Mark("Version"), 8, "01.00"), Text("APP_VER", Mark("App version"), 8, "01.00"), Version("SYSTEM_VER", Mark("Required firmware"), "05050000"), Choice("PARENTAL_LEVEL", Mark("Parental level"), Levels),
            Choice("APP_TYPE", Mark("App type"), [new("0", Mark("Not set")), new("1", Mark("Paid app")), new("2", Mark("App that can be upgraded")), new("3", Mark("Demo")), new("4", Mark("Freemium app"))]),
            Choice("DOWNLOAD_DATA_SIZE", Mark("Download data size"), [new("0", Mark("None")), new("64", Mark("64 MB (SDK 4 and older)")), new("128", Mark("128 MB (SDK 4 and older)")), new("256", Mark("256 MB")), new("512", Mark("512 MB")), new("1024", Mark("1 GB"))]),
            Text("PUBTOOLINFO", Mark("Tool information"), 512, "c_date=20200101"), Version("PUBTOOLVER", Mark("Tool version"), "03870000"), Flags("ATTRIBUTE", Mark("Attributes")), Flags("ATTRIBUTE2", Mark("Attributes 2")),
            Version("PUBTOOLMINVER", Mark("Lowest tool version"), "02990000", rare: true), Text("FORMAT", Mark("Format"), 4, "obs", rare: true), Number("DOWNLOAD_DATA_SIZE_1", Mark("Download data size 1 (MB)")),
            Choice("REMOTE_PLAY_KEY_ASSIGN", Mark("Remote Play buttons"), [new("0", Mark("Not set")), .. ButtonPatterns.Select((name, i) => new SfoChoice((i + 1).ToString(CultureInfo.InvariantCulture), name))], rare: true),
            Choice("IRO_TAG", Mark("Theme type"), [new("0", Mark("None")), new("1", Mark("SHAREfactory theme")), new("2", Mark("System theme"))], rare: true), Text("INSTALL_DIR_SAVEDATA", Mark("Shares the save data of"), 12, "CUSA00001", rare: true),
            .. new[] { Mark("Uses the add-ons of (1)"), Mark("Uses the add-ons of (2)"), Mark("Uses the add-ons of (3)"), Mark("Uses the add-ons of (4)"), Mark("Uses the add-ons of (5)"), Mark("Uses the add-ons of (6)"), Mark("Uses the add-ons of (7)") }
                .Select((label, i) => Text($"SERVICE_ID_ADDCONT_ADD_{i + 1}", label, 20, "EP0001-CUSA00001_00", rare: true)),
            .. new[] { Mark("Custom value 1"), Mark("Custom value 2"), Mark("Custom value 3"), Mark("Custom value 4") }.Select((label, i) => Number($"USER_DEFINED_PARAM_{i + 1}", label)),
            Number("DEV_FLAG", Mark("Development switch")), Number("PT_PARAM", Mark("PT value")), Number("SELF_2MIB_PAGE_AMOUNT", Mark("Memory in 2 MB pages")), Text("TARGET_APP_VER", Mark("App version to update"), 8, "01.00", rare: true),
            Text("MAINTITLE", Mark("Save data title"), 128, rare: true), Text("SUBTITLE", Mark("Subtitle"), 128, rare: true), Long("DETAIL", Mark("Details"), 1024), Text("SAVEDATA_DIRECTORY", Mark("Save data folder"), 32, rare: true), Number("SAVEDATA_LIST_PARAM", Mark("Save data list value")),
            Data("SAVEDATA_BLOCKS", Mark("Save data blocks"), 8), Data("ACCOUNT_ID", Mark("Account ID"), 8), Data("PARAMS", Mark("Save data settings"), 1024),
        ],
        [ConsoleId.PSP] =
        [
            Text("TITLE", Mark("Title"), 128), Text("DISC_ID", Mark("Disc ID"), 16, "ULES00001"), Choice("CATEGORY", Mark("Category"), PspCategories, SfoType.Text, 4), Text("DISC_VERSION", Mark("Version"), 8, "1.00"),
            Text("PSP_SYSTEM_VER", Mark("Required firmware"), 8, "6.60"), Choice("PARENTAL_LEVEL", Mark("Parental level"), Levels), Choice("BOOTABLE", Mark("Can be started"), Bootable), Number("DISC_NUMBER", Mark("Disc number"), rare: false), Number("DISC_TOTAL", Mark("Number of discs"), rare: false),
            Choice("REGION", Mark("Region"), [new("32768", Mark("All regions"))]), Choice("MEMSIZE", Mark("More memory (PSP-2000 and later)"), NoYes), Choice("USE_USB", Mark("Uses USB accessories"), NoYes), Text("APP_VER", Mark("App version"), 8, "01.00", rare: true),
            Number("ATTRIBUTE", Mark("Attributes")), Number("HRKGMP_VER", Mark("Library version (HRKGMP)")), Text("TARGET_APP_VER", Mark("App version to update"), 8, "01.00", rare: true), Text("GAMEDATA_ID", Mark("Game data ID"), 32, rare: true), Text("PBOOT_TITLE", Mark("Title of the update"), 128, rare: true),
            Text("UPDATER_VER", Mark("Firmware of the updater"), 8, "6.60", rare: true), Text("DRIVER_PATH", Mark("Driver path"), 64, rare: true), Text("SAVEDATA_TITLE", Mark("Save data title"), 128, rare: true), Long("SAVEDATA_DETAIL", Mark("Save data details"), 1024),
            Text("SAVEDATA_DIRECTORY", Mark("Save data folder"), 64, rare: true), Data("SAVEDATA_FILE_LIST", Mark("Save data files"), 3168), Data("SAVEDATA_PARAMS", Mark("Save data settings"), 128),
        ],
        [ConsoleId.Vita] =
        [
            Text("TITLE", Mark("Title"), 128), Text("STITLE", Mark("Short title"), 52), Text("TITLE_ID", Mark("Title ID"), 12, "PCSB00001"), Text("CONTENT_ID", Mark("Content ID"), 48, "EP0001-PCSB00001_00-0000000000000000"), Choice("CATEGORY", Mark("Category"), AppCategories, SfoType.Text, 4),
            Text("VERSION", Mark("Version"), 8, "01.00"), Text("APP_VER", Mark("App version"), 8, "01.00"), Text("PSP2_DISP_VER", Mark("Displayed firmware"), 8, "03.600"), Version("PSP2_SYSTEM_VER", Mark("Required firmware"), "03600000"), Choice("PARENTAL_LEVEL", Mark("Parental level"), Levels),
            Number("SAVEDATA_MAX_SIZE", Mark("Maximum save data size (KB)"), rare: false), Text("INSTALL_DIR_ADDCONT", Mark("Shares the add-ons of"), 12, "PCSB00001"), Text("INSTALL_DIR_SAVEDATA", Mark("Shares the save data of"), 12, "PCSB00001"),
            Text("NP_COMMUNICATION_ID", Mark("NP communication ID"), 16, "NPWR00001_00"), Text("PUBTOOLINFO", Mark("Tool information"), 512, "c_date=20140101"), Flags("ATTRIBUTE", Mark("Attributes")),
            Choice("ATTRIBUTE2", Mark("Memory"), [new("0", Mark("Standard", "amount of memory")), new("4", Mark("29 MB more")), new("8", Mark("77 MB more")), new("12", Mark("109 MB more"))]), Number("ATTRIBUTE_MINOR", Mark("More attributes")), Flags("REGION_DENY", Mark("Blocked regions"), rare: true),
            Number("GC_RO_SIZE", Mark("Game card: size of the read-only part")), Number("GC_RW_SIZE", Mark("Game card: size of the writable part")), Text("PARENT_DIRECTORY", Mark("Folder"), 64, rare: true), Text("SUB_TITLE", Mark("Subtitle"), 128, rare: true), Long("DETAIL", Mark("Details"), 1024),
            Data("ACCOUNT_ID", Mark("Account ID"), 8), Data("PARAMS", Mark("Save data settings"), 1024),
        ],
    };

    /// <summary>The consoles that use PARAM.SFO.</summary>
    public static IReadOnlyList<ConsoleId> Consoles { get; } = [ConsoleId.PS3, ConsoleId.PS4, ConsoleId.PSP, ConsoleId.Vita];

    /// <summary>The known parameters of a console in the order of a form.</summary>
    public static IReadOnlyList<SfoKeyInfo> For(ConsoleId console) => Known.TryGetValue(console, out var keys) ? keys : [];

    /// <summary>The console the parameters belong to, or null when nothing tells it.</summary>
    public static ConsoleId? ConsoleOf(SfoFile sfo)
    {
        if (sfo.Find("PS3_SYSTEM_VER") is not null) return ConsoleId.PS3;
        if (sfo.Find("PSP2_SYSTEM_VER") is not null || sfo.Find("PSP2_DISP_VER") is not null) return ConsoleId.Vita;
        if (sfo.Find("PSP_SYSTEM_VER") is not null || sfo.Find("DISC_ID") is not null) return ConsoleId.PSP;
        // Add-ons and themes of the PS4 have no SYSTEM_VER.
        if (sfo.Find("SYSTEM_VER") is not null || sfo.Text("FORMAT") == "obs") return ConsoleId.PS4;

        string id = sfo.Text("TITLE_ID"), category = sfo.Text("CATEGORY");
        if (id.StartsWith("CUSA", StringComparison.Ordinal)) return ConsoleId.PS4;
        if (id.StartsWith("PCS", StringComparison.Ordinal)) return ConsoleId.Vita;
        if (category != "MS" && Array.Exists(Ps3Categories, c => c.Value == category)) return ConsoleId.PS3;
        return Array.Exists(PspCategories, c => c.Value == category) ? ConsoleId.PSP : null;
    }

    /// <summary>What is known about a key. Without a console the first one that knows the key counts.</summary>
    public static SfoKeyInfo? Find(string key, ConsoleId? console)
    {
        if (LanguageOf(key) is { } language) return key.StartsWith("STITLE", StringComparison.Ordinal) ? Text(key, T($"Short title, {language}"), 52, rare: true) : Text(key, T($"Title, {language}"), 128, rare: true);
        return console is { } known ? For(known).FirstOrDefault(k => k.Key == key) : Consoles.SelectMany(For).FirstOrDefault(k => k.Key == key);
    }

    /// <summary>Usual field size of a text in bytes, or null for unknown keys.</summary>
    public static int? UsualLength(string key, ConsoleId? console) => Find(key, console) is { Type: not SfoType.Number } info ? info.MaxLength : null;

    /// <summary>Language of a title such as TITLE_04, or null for other keys.</summary>
    public static string? LanguageOf(string key)
    {
        string number = key.StartsWith("STITLE_", StringComparison.Ordinal) ? key[7..] : key.StartsWith("TITLE_", StringComparison.Ordinal) ? key[6..] : "";
        return number.Length is 1 or 2 && int.TryParse(number, NumberStyles.None, CultureInfo.InvariantCulture, out int index) && index < Languages.Length ? T(Languages[index]) : null;
    }

    /// <summary>Key and name of every language. The PSP writes the numbers without a leading zero.</summary>
    public static IEnumerable<SfoChoice> TitleLanguages(ConsoleId console, string prefix = "TITLE")
        => Languages.Take(console == ConsoleId.PSP ? 12 : Languages.Length).Select((name, i) => new SfoChoice(prefix + "_" + i.ToString(console == ConsoleId.PSP ? "0" : "00", CultureInfo.InvariantCulture), name));

    /// <summary>The switches of a number. On the PS3 their meaning depends on the category.</summary>
    public static IReadOnlyList<SfoFlag> FlagsOf(string key, ConsoleId? console, string category) => (key, console) switch
    {
        ("RESOLUTION", _) => Resolutions,
        ("SOUND_FORMAT", _) => SoundFormats,
        ("REGION_DENY", _) => DeniedRegions,
        ("ATTRIBUTE", ConsoleId.PS3) => category switch
        {
            "SD" => [new(0x1, T("Cannot be copied"))],
            "TR" or "VR" or "DP" or "XR" or "AR" => [new(0x1, T("Folder is used"))],
            "GD" => Ps3UpdateAttributes,
            _ => Ps3Attributes,
        },
        ("ATTRIBUTE", ConsoleId.PS4) => Ps4Attributes,
        ("ATTRIBUTE2", ConsoleId.PS4) => Ps4Attributes2,
        ("ATTRIBUTE", ConsoleId.Vita) => VitaAttributes,
        _ => [],
    };

    /// <summary>The value in words: "Disc game", "720p, 1080p", "5.05". Numbers without known meaning are shown as they are.</summary>
    public static string Describe(SfoEntry entry, SfoFile sfo)
    {
        var console = sfo.Console;
        var info = Find(entry.Key, console);
        if (entry.IsNumber && info?.Display == SfoDisplay.Version) return VersionText((uint)entry.Number);
        if (info?.Display == SfoDisplay.Choice && info.Choices.FirstOrDefault(c => c.Value == entry.Text) is { } choice) return choice.Label;
        if (entry.IsNumber && FlagsOf(entry.Key, console, sfo.Text("CATEGORY")) is { Count: > 0 } flags) return DescribeFlags((uint)entry.Number, flags);
        if (entry.IsData) return T(entry.Length, $"{entry.Length} byte of data", $"{entry.Length} bytes of data");
        return entry.Text;
    }

    public static string DescribeFlags(uint value, IReadOnlyList<SfoFlag> flags)
    {
        if (value == 0) return T("None");
        uint rest = value;
        var names = new List<string>();
        foreach (var flag in flags)
        {
            if ((value & flag.Mask) == 0) continue;
            if (!flag.IsHelper) names.Add(flag.Label);
            rest &= ~flag.Mask;
        }
        if (rest != 0) names.Add($"0x{rest:X}");
        return ListOf(names);
    }

    /// <summary>Name of a category such as "gd" or "HG", or the code itself when it is unknown.</summary>
    public static string CategoryName(string category, ConsoleId? console)
    {
        if (category.Length == 0) return "";
        SfoChoice[] list = console == ConsoleId.PSP ? [.. PspCategories, .. Ps3Categories] : [.. Ps3Categories, .. PspCategories, .. AppCategories];
        return Array.Find(list, c => c.Value == category)?.Label ?? category;
    }

    /// <summary>Lowest firmware as "4.60", or "" when the file names none.</summary>
    public static string Firmware(SfoFile sfo)
    {
        if (sfo.Number("SYSTEM_VER") is { } ps4) return VersionText((uint)ps4);
        if (sfo.Number("PSP2_SYSTEM_VER") is { } vita and > 0) return VersionText((uint)vita);
        string text = new[] { "PS3_SYSTEM_VER", "PSP_SYSTEM_VER", "PSP2_DISP_VER" }.Select(sfo.Text).FirstOrDefault(t => t.Length > 0) ?? "";
        return decimal.TryParse(text, NumberStyles.AllowDecimalPoint, CultureInfo.InvariantCulture, out decimal version) && version > 0 ? version.ToString("0.00", CultureInfo.InvariantCulture) : "";
    }

    /// <summary>0x05050000 becomes "5.05", 0x09508000 becomes "9.50". 0 becomes "Any".</summary>
    public static string VersionText(uint value) => value == 0 ? T("Any") : $"{value >> 24:X}.{(value >> 16) & 0xFF:X2}";

    /// <summary>Reads "5.05", "05050000" or "0x05050000".</summary>
    public static bool TryParseVersion(string text, out uint value)
    {
        text = text.Trim();
        if (text.StartsWith("0x", StringComparison.OrdinalIgnoreCase)) text = text[2..];
        else if (text.Split('.') is [{ Length: 1 or 2 } major, { Length: 2 } minor]) text = major.PadLeft(2, '0') + minor + "0000";
        value = 0;
        return text.Length is > 0 and <= 8 && uint.TryParse(text, NumberStyles.AllowHexSpecifier, CultureInfo.InvariantCulture, out value);
    }

    private static SfoKeyInfo Text(string key, string label, int size, string example = "", bool rare = false) => new(key, label, SfoType.Text, size, SfoDisplay.Text) { Example = example, IsRare = rare };

    private static SfoKeyInfo Long(string key, string label, int size) => new(key, label, SfoType.Text, size, SfoDisplay.LongText) { IsRare = true };

    private static SfoKeyInfo Data(string key, string label, int size) => new(key, label, SfoType.TextUnterminated, size, SfoDisplay.Data) { IsRare = true };

    private static SfoKeyInfo Number(string key, string label, bool rare = true) => new(key, label, SfoType.Number, 4, SfoDisplay.Number) { IsRare = rare };

    private static SfoKeyInfo Version(string key, string label, string example, bool rare = false) => new(key, label, SfoType.Number, 4, SfoDisplay.Version) { Example = example, IsRare = rare };

    private static SfoKeyInfo Flags(string key, string label, bool rare = false) => new(key, label, SfoType.Number, 4, SfoDisplay.Flags) { IsRare = rare };

    private static SfoKeyInfo Choice(string key, string label, SfoChoice[] choices, SfoType type = SfoType.Number, int size = 4, bool rare = false) => new(key, label, type, size, SfoDisplay.Choice) { Choices = choices, IsRare = rare };
}
