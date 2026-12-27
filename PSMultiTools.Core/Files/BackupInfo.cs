using System.Text.RegularExpressions;
using PSMultiTools.Core.Classics;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Discs;
using PSMultiTools.Core.Formats;
using PSMultiTools.Core.Packages;

namespace PSMultiTools.Core.Files;

/// <summary>What a backup or package tells about itself. Unknown values are "".</summary>
public sealed partial record BackupInfo
{
    public required ConsoleId Console { get; init; }

    public string Title { get; init; } = "";

    /// <summary>Title ID as the console writes it, for example BLES01234, SLUS-20002 or CUSA00900.</summary>
    public string Id { get; init; } = "";

    public string ContentId { get; init; } = "";

    /// <summary>"Europe", "USA", "Japan", "Asia", "Korea", "China" or "International".</summary>
    public string Region { get; init; } = "";

    /// <summary>Version of the game, for example 01.05.</summary>
    public string Version { get; init; } = "";

    /// <summary>"Game", "Update", "Add-on", ...</summary>
    public string Type { get; init; } = "";

    /// <summary>Lowest firmware, for example 4.75.</summary>
    public string Firmware { get; init; } = "";

    /// <summary>Why the title is missing, or null.</summary>
    public string? TitleProblem { get; init; }

    /// <summary>Reads the details of a file or folder.</summary>
    /// <param name="path">File or folder.</param>
    /// <param name="kind">What <see cref="FileInspector"/> recognized.</param>
    public static BackupInfo Read(string path, FileKind kind)
    {
        switch (kind)
        {
            case FileKind.Ps3Folder: return FromPs3(SfoFile.Load(Path.Combine(path, "PS3_GAME", "PARAM.SFO")));
            case FileKind.PspFolder: return FromPsp(SfoFile.Load(Path.Combine(path, "PSP_GAME", "PARAM.SFO")));
            case FileKind.Ps4Folder: return FromPs4(SfoFile.Load(Path.Combine(path, "sce_sys", "param.sfo")), null);
            case FileKind.VitaFolder: return FromVita(SfoFile.Load(Path.Combine(path, "sce_sys", "param.sfo")), "", "");
            case FileKind.Ps5Folder:
                var json = Ps5ParamInfo.Parse(File.ReadAllText(Path.Combine(path, "sce_sys", "param.json")));
                return new BackupInfo
                {
                    Console = ConsoleId.PS5, Title = CleanTitle(json.Title), Id = json.TitleId, ContentId = json.ContentId, Region = RegionOf(json.TitleId, json.ContentId),
                    Version = json.ContentVersion.Length > 0 ? json.ContentVersion : json.MasterVersion, Type = json.CategoryText, Firmware = json.RequiredFirmware,
                };
            case FileKind.Ps3Package or FileKind.PspPackage or FileKind.VitaPackage: return FromNpPackage(path);
            case FileKind.Ps4Package:
                using (var package = Ps4Package.Open(path)) return FromPs4(package.ReadSfo() ?? throw new UserException(T("The package has no PARAM.SFO.")), package);
            case FileKind.Ps5Package:
                using (var package = Ps5Package.Open(path))
                {
                    if (package.Param is null) throw new UserException(package.ParamError ?? T("The details of the package cannot be read."));
                    return new BackupInfo
                    {
                        Console = ConsoleId.PS5, Title = CleanTitle(package.Title), Id = package.TitleId, ContentId = package.ContentId, Region = RegionOf(package.TitleId, package.ContentId), Version = package.Version, Type = package.Kind, Firmware = package.RequiredFirmware,
                    };
                }
            default: return FromDisc(path);
        }
    }

    /// <summary>
    /// Region of a title ID. PS4 and PS5 ids do not tell it, there the content ID counts.
    /// </summary>
    public static string RegionOf(string id, string contentId = "")
    {
        id = id.ToUpperInvariant();
        if (DiscIds.RegionOf(id) is { Length: > 0 } disc) return disc == "US" ? "USA" : disc;
        if (id.StartsWith("PCS", StringComparison.Ordinal) && id.Length > 3)
        {
            return id[3] switch { 'A' or 'E' => "USA", 'B' or 'F' => "Europe", 'C' or 'G' => "Japan", 'D' or 'H' => "Asia", 'I' => "International", _ => "" };
        }
        // Discs and downloads of PS3 and PSP: the third letter is the region.
        if (id.Length > 3 && id[..2] is "BL" or "BC" or "NP" or "UL" or "UC")
        {
            return id[2] switch { 'E' => "Europe", 'U' => "USA", 'J' => "Japan", 'A' or 'H' => "Asia", 'K' => "Korea", 'I' => "International", _ => "" };
        }
        return contentId.Length == 0 ? "" : char.ToUpperInvariant(contentId[0]) switch { 'E' => "Europe", 'U' => "USA", 'J' => "Japan", 'H' => "Asia", 'K' => "Korea", 'C' => "China", 'I' => "International", _ => "" };
    }

    /// <summary>One line without trademark signs and console symbols. "Game [Disc1of2]" becomes "Game (Disc 1)" as in the Redump database.</summary>
    internal static string CleanTitle(string title)
    {
        title = Marks().Replace(title, "");
        title = DiscNumber().Replace(title, " (Disc $1)");
        return Spaces().Replace(title, " ").Trim();
    }

    private static BackupInfo FromPs3(SfoFile sfo) => new()
    {
        Console = ConsoleId.PS3, Title = CleanTitle(sfo.Text("TITLE")), Id = sfo.Text("TITLE_ID"), Region = RegionOf(sfo.Text("TITLE_ID")), Type = "Game", Firmware = Firmware34(sfo.Text("PS3_SYSTEM_VER")),
        Version = sfo.Text("APP_VER") is { Length: > 0 } version ? version : sfo.Text("VERSION"),
    };

    private static BackupInfo FromPsp(SfoFile sfo) => new()
    {
        Console = ConsoleId.PSP, Title = CleanTitle(sfo.Text("TITLE")), Id = sfo.Text("DISC_ID"), Region = RegionOf(sfo.Text("DISC_ID")), Version = sfo.Text("DISC_VERSION"), Type = "Game", Firmware = sfo.Text("PSP_SYSTEM_VER"),
    };

    private static BackupInfo FromVita(SfoFile sfo, string contentId, string firmware)
    {
        if (contentId.Length == 0) contentId = sfo.Text("CONTENT_ID");
        string id = sfo.Text("TITLE_ID");
        return new BackupInfo
        {
            Console = ConsoleId.Vita, Title = CleanTitle(sfo.Text("TITLE")), Id = id, ContentId = contentId, Region = RegionOf(id, contentId), Version = sfo.Text("APP_VER"), Firmware = Firmware34(firmware.Length > 0 ? firmware : sfo.Text("PSP2_DISP_VER")),
            Type = sfo.Text("CATEGORY") switch { "gp" => "Update", "ac" => "Add-on", _ => "Game" },
        };
    }

    private static BackupInfo FromPs4(SfoFile sfo, Ps4Package? package)
    {
        string id = sfo.Text("TITLE_ID"), contentId = package?.ContentId ?? sfo.Text("CONTENT_ID"), category = sfo.Text("CATEGORY");
        long system = sfo.Number("SYSTEM_VER") ?? 0;
        return new BackupInfo
        {
            Console = ConsoleId.PS4, Title = CleanTitle(sfo.Text("TITLE")), Id = id.Length > 0 ? id : package?.TitleId ?? "", ContentId = contentId, Region = RegionOf("", contentId), Version = sfo.Text("APP_VER") is { Length: > 0 } version ? version : sfo.Text("VERSION"),
            Type = package?.Kind ?? category switch { "gp" => "Update", "ac" => "Add-on", _ => "Game" }, Firmware = system > 0 ? $"{system >> 24:X}.{(system >> 16) & 0xFF:X2}" : "",
        };
    }

    private static BackupInfo FromNpPackage(string path)
    {
        using var package = NpPackage.Open(path);
        string type = package.IsUpdate ? "Update" : "Game", region = RegionOf(package.TitleId, package.ContentId);
        var console = package.Platform switch { NpPlatform.Psp => ConsoleId.PSP, NpPlatform.Vita => ConsoleId.Vita, _ => ConsoleId.PS3 };
        if (package.ReadSfo() is not { } sfo)
        {
            // The header is readable, so at least the ids are known.
            return new BackupInfo { Console = console, Id = package.TitleId, ContentId = package.ContentId, Region = region, Type = type, Firmware = package.SystemVersion, TitleProblem = package.FilesProblem ?? T("The package has no PARAM.SFO.") };
        }
        if (package.Platform == NpPlatform.Vita) return FromVita(sfo, package.ContentId, package.SystemVersion);
        return new BackupInfo
        {
            Console = console, Title = CleanTitle(sfo.Text("TITLE")), Id = sfo.Text("TITLE_ID") is { Length: > 0 } id ? id : package.TitleId, ContentId = package.ContentId, Region = region,
            Version = sfo.Text("APP_VER") is { Length: > 0 } version ? version : sfo.Text("VERSION"), Type = type, Firmware = package.SystemVersion.Length > 0 ? package.SystemVersion : Firmware34(sfo.Text("PS3_SYSTEM_VER")),
        };
    }

    private static BackupInfo FromDisc(string path)
    {
        using var disc = DiscImage.Open(path);
        if (disc.ReadFile("PS3_GAME/PARAM.SFO", 1 << 20) is { } ps3) return FromPs3(SfoFile.Parse(ps3));
        if (disc.ReadFile("PSP_GAME/PARAM.SFO", 1 << 20) is { } psp) return FromPsp(SfoFile.Parse(psp));
        if (DiscIds.Read(disc) is not { } id) throw new UserException(T("The disc has no title ID that the program knows."));
        bool isPs2 = DiscIds.IsPs2(disc);
        string? title = isPs2 ? GameTitles.Ps2(id) : GameTitles.Ps1(id);
        return new BackupInfo
        {
            Console = isPs2 ? ConsoleId.PS2 : ConsoleId.PS1, Title = CleanTitle(title ?? ""), Id = id, Region = RegionOf(id), Type = "Game",
            TitleProblem = title is null ? T($"The list {(isPs2 ? "ps2ids.txt" : "ps1ids.txt")} in the Tools folder has no title for {id}.") : null,
        };
    }

    /// <summary>"03.4100" becomes "3.41".</summary>
    private static string Firmware34(string text) => Version34().Match(text) is { Success: true } match ? $"{match.Groups[1].Value}.{match.Groups[2].Value}" : "";

    [GeneratedRegex(@"[™®©\u2120\uE000-\uF8FF\u200B-\u200F\u2060\uFEFF]")]
    private static partial Regex Marks();

    [GeneratedRegex(@"\s*[\[(]Disc\s?(\d+)(\s?of\s?\d+)?[\])]", RegexOptions.IgnoreCase)]
    private static partial Regex DiscNumber();

    [GeneratedRegex(@"[\s\p{Cc}]+")]
    private static partial Regex Spaces();

    [GeneratedRegex(@"^0?(\d+)\.(\d\d)")]
    private static partial Regex Version34();
}
