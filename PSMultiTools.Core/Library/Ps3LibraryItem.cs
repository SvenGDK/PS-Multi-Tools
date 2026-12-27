using System.Security.Cryptography;
using System.Text;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Discs;
using PSMultiTools.Core.Formats;
using PSMultiTools.Core.Ps3;

namespace PSMultiTools.Core.Library;

/// <summary>How a backup in the PS3 library is stored.</summary>
public enum Ps3BackupKind
{
    /// <summary>A disc game as folder.</summary>
    Folder,

    /// <summary>A game that belongs into dev_hdd0/game.</summary>
    Installed,

    Package,

    /// <summary>A disc image.</summary>
    Image,
}

/// <summary>A backup for the PS3: games of the console itself and discs of PS1, PS2 and PSP that it can start.</summary>
public sealed class Ps3LibraryItem : LibraryItem
{
    /// <summary>Group of movies and other discs that are no games.</summary>
    [Text]
    public const string OtherDiscs = "Other ISO";

    public required Ps3BackupKind Kind { get; init; }

    /// <summary>The console the game was made for.</summary>
    public ConsoleId Platform { get; set; } = ConsoleId.PS3;

    /// <summary>True when the files of a disc image are encrypted, null when this is not known.</summary>
    public bool? IsEncrypted { get; set; }

    /// <summary>Way to the files of a remote backup.</summary>
    public Ps3Remote? Remote { get; init; }

    /// <summary>The file or folder of a remote backup.</summary>
    public RemoteFile? File { get; init; }

    /// <summary>True for backups in a folder of a ps3netsrv server.</summary>
    public bool IsOnServer => Remote?.Server is not null;

    /// <summary>Name of the group for a kind of backup.</summary>
    public static string GroupOf(Ps3BackupKind kind, ConsoleId platform) => (kind, platform) switch
    {
        (Ps3BackupKind.Package, _) => "PKG",
        (Ps3BackupKind.Folder, ConsoleId.PSP) => Mark("PSP folders"),
        (Ps3BackupKind.Folder, _) => Mark("PS3 folders"),
        (Ps3BackupKind.Installed, _) => Mark("Installed games"),
        (_, ConsoleId.PS1) => "PS1 ISO",
        (_, ConsoleId.PS2) => "PS2 ISO",
        (_, ConsoleId.PSP) => "PSP ISO",
        _ => "PS3 ISO",
    };
}

/// <summary>Fills library entries from the parameters of a game.</summary>
internal static class Ps3Details
{
    /// <summary>Largest picture and sound that is read.</summary>
    public const int MaxPicture = 8 << 20, MaxSound = 32 << 20;

    public static string IdOf(SfoFile? sfo) => sfo is null ? "" : sfo.Text("TITLE_ID") is { Length: > 0 } id ? id : sfo.Text("DISC_ID");

    /// <summary>Takes title and id from the parameters and adds the rows of the details panel.</summary>
    public static void Fill(Ps3LibraryItem item, SfoFile? sfo, string typeName, string? contentId = null, string? betterTitle = null)
    {
        if ((betterTitle ?? Ps3GameFolder.TitleOf(sfo)) is { Length: > 0 } title) item.Title = title;
        if (IdOf(sfo) is { Length: > 0 } id) item.Id = id;
        item.Details.Clear();
        item.AddDetail(T("Content ID"), contentId ?? sfo?.Text("CONTENT_ID"));
        item.AddDetail(T("Region"), T(RegionOf(item.Id)));
        if (sfo is not null)
        {
            item.AddDetail(T("Category"), SfoKeys.CategoryName(sfo.Text("CATEGORY"), sfo.Console));
            foreach (var (key, label) in new[] { ("RESOLUTION", T("Resolutions")), ("SOUND_FORMAT", T("Sound formats")) })
                if (sfo.Find(key) is { } entry) item.AddDetail(label, SfoKeys.Describe(entry, sfo));
            item.AddDetail(T("Game version"), Version(sfo.Text("VERSION") is { Length: > 0 } version ? version : sfo.Text("DISC_VERSION")));
            item.AddDetail(T("App version"), Version(sfo.Text("APP_VER")));
            item.AddDetail(T("Firmware"), SfoKeys.Firmware(sfo));
        }
        if (item.Size > 0) item.AddDetail(T("Size"), ByteSize.Format(item.Size));
        item.AddDetail(T("Type"), typeName);
        item.AddDetail(T("Folder"), FolderName(item));
        item.AddDetail(T("ISO status"), item.IsEncrypted switch { true => T("Encrypted"), false => T("Decrypted"), _ => null });
    }

    /// <summary>The third letter tells the region: BLES is Europe, NPUB is USA. Discs of PS1 and PS2 have a table of their own.</summary>
    public static string RegionOf(string id)
    {
        if (id.Length < 4) return "";
        if (DiscIds.RegionOf(id) is { Length: > 0 } region) return region == "US" ? "USA" : region;
        if (id[0] is not ('B' or 'N' or 'U' or 'P' or 'X' or 'M')) return "";
        return id[2] switch { 'E' => Mark("Europe"), 'U' => "USA", 'J' => Mark("Japan"), 'A' => Mark("Asia"), 'H' => Mark("Hong Kong"), 'K' => Mark("Korea"), 'I' => Mark("International"), _ => "" };
    }

    /// <summary>Covers of PS1 and PS2 games, whose discs have none.</summary>
    public static IReadOnlyList<string> CoverUrls(ConsoleId platform, string id)
        => platform is ConsoleId.PS1 or ConsoleId.PS2 && id.Length > 0 ? [$"{AppInfo.CoversUrl}{platform}/{id}.jpg"] : [];

    /// <summary>Saves a sound of a package or disc image in the cache and returns the file.</summary>
    public static string? SaveSound(string key, byte[]? sound)
    {
        if (sound is not { Length: > 0 }) return null;
        string file = Path.Combine(AppPaths.CacheFolder("Sound"), $"{Convert.ToHexStringLower(SHA256.HashData(Encoding.UTF8.GetBytes($"{key}|{sound.Length}")))[..24]}.at3");
        if (!File.Exists(file)) OutputFile.WriteAllBytes(file, sound);
        return file;
    }

    private static string Version(string text) => text.TrimStart('0') is { Length: > 0 } version ? (version[0] == '.' ? "0" + version : version) : "";

    private static string FolderName(LibraryItem item)
    {
        string path = item.Path.TrimEnd('/', '\\');
        int cut = path.LastIndexOfAny(['/', '\\']);
        return cut > 0 ? path[..cut] : "";
    }
}
