using PSMultiTools.Core.Consoles;

namespace PSMultiTools.Core.Formats;

/// <summary>A new PARAM.SFO with typical values.</summary>
public sealed record SfoPreset(string Name, ConsoleId Console, Func<SfoFile> Create)
{
    public string Name { get => T(field); init; } = Name;
}

/// <summary>Starting points for new files.</summary>
public static class SfoPresets
{
    private static string NewTitle => T("New title");

    public static IReadOnlyList<SfoPreset> All { get; } =
    [
        new(Mark("PS4 game or app"), ConsoleId.PS4, () => Ps4App("gd")),
        new(Mark("PS4 update"), ConsoleId.PS4, () => Ps4App("gp")),
        new(Mark("PS4 add-on"), ConsoleId.PS4, Ps4AddOn),
        new(Mark("PS3 HDD game"), ConsoleId.PS3, () => Ps3Game("HG")),
        new(Mark("PS3 disc game"), ConsoleId.PS3, () => Ps3Game("DG")),
        new(Mark("PS3 game data"), ConsoleId.PS3, Ps3Data),
        new(Mark("PSP homebrew"), ConsoleId.PSP, () => PspGame("MG", "UCJS10041")),
        new(Mark("PSP UMD game"), ConsoleId.PSP, PspDisc),
        new(Mark("PS Vita app"), ConsoleId.Vita, VitaApp),
    ];

    private static SfoFile Ps4App(string category)
    {
        var sfo = Ps4Base(category);
        sfo.Set("APP_TYPE", category == "gd" ? 1 : 0);
        sfo.Set("APP_VER", category == "gd" ? "01.00" : "01.01");
        sfo.Set("ATTRIBUTE", 0);
        sfo.Set("DOWNLOAD_DATA_SIZE", 0);
        sfo.Set("PARENTAL_LEVEL", 1);
        sfo.Set("REMOTE_PLAY_KEY_ASSIGN", 1);
        for (int i = 1; i <= 7; i++) sfo.Set($"SERVICE_ID_ADDCONT_ADD_{i}", "", 20);
        sfo.Set("SYSTEM_VER", 0);
        return sfo;
    }

    private static SfoFile Ps4AddOn()
    {
        var sfo = Ps4Base("ac");
        sfo.Set("ATTRIBUTE", 0);
        return sfo;
    }

    private static SfoFile Ps4Base(string category)
    {
        var sfo = new SfoFile();
        sfo.Set("CATEGORY", category);
        sfo.Set("CONTENT_ID", "EP0000-CUSA00000_00-0000000000000000");
        sfo.Set("FORMAT", "obs");
        sfo.Set("TITLE", NewTitle);
        sfo.Set("TITLE_ID", "CUSA00000", 12);
        sfo.Set("VERSION", "01.00");
        return sfo;
    }

    private static SfoFile Ps3Game(string category)
    {
        var sfo = Ps3Base(category);
        sfo.Set("APP_VER", "01.00");
        sfo.Set("ATTRIBUTE", 0);
        sfo.Set("BOOTABLE", 1);
        sfo.Set("PS3_SYSTEM_VER", "01.8000");
        sfo.Set("RESOLUTION", 0x3F);
        sfo.Set("SOUND_FORMAT", 0x117);
        return sfo;
    }

    private static SfoFile Ps3Data() => Ps3Base("GD");

    private static SfoFile Ps3Base(string category)
    {
        var sfo = new SfoFile();
        sfo.Set("CATEGORY", category);
        sfo.Set("PARENTAL_LEVEL", 0);
        sfo.Set("TITLE", NewTitle);
        sfo.Set("TITLE_ID", category == "DG" ? "BLES00000" : "NPEB00000");
        sfo.Set("VERSION", "01.00");
        return sfo;
    }

    private static SfoFile PspGame(string category, string id)
    {
        var sfo = new SfoFile();
        sfo.Set("BOOTABLE", 1);
        sfo.Set("CATEGORY", category);
        sfo.Set("DISC_ID", id);
        sfo.Set("DISC_VERSION", "1.00");
        sfo.Set("PARENTAL_LEVEL", 1);
        sfo.Set("PSP_SYSTEM_VER", "1.00");
        sfo.Set("REGION", 0x8000);
        sfo.Set("TITLE", NewTitle);
        return sfo;
    }

    private static SfoFile PspDisc()
    {
        var sfo = PspGame("UG", "ULES00000");
        sfo.Set("DISC_NUMBER", 1);
        sfo.Set("DISC_TOTAL", 1);
        return sfo;
    }

    /// <summary>The values that vita-mksfoex of the VitaSDK writes.</summary>
    private static SfoFile VitaApp()
    {
        var sfo = new SfoFile();
        sfo.Set("APP_VER", "01.00");
        sfo.Set("ATTRIBUTE", 0x8000);
        sfo.Set("ATTRIBUTE2", 0xC);
        sfo.Set("ATTRIBUTE_MINOR", 0x10);
        sfo.Set("CATEGORY", "gd");
        sfo.Set("CONTENT_ID", "", 48);
        sfo.Set("GC_RO_SIZE", 0);
        sfo.Set("GC_RW_SIZE", 0);
        sfo.Set("PARENTAL_LEVEL", 0);
        sfo.Set("PSP2_DISP_VER", "00.000");
        sfo.Set("PSP2_SYSTEM_VER", 0);
        sfo.Set("REGION_DENY", 0);
        sfo.Set("SAVEDATA_MAX_SIZE", 0x100000);
        sfo.Set("STITLE", NewTitle);
        sfo.Set("TITLE", NewTitle);
        sfo.Set("TITLE_ID", "ABCD00000", 12);
        sfo.Set("VERSION", "01.00");
        return sfo;
    }
}
