using System.Text.Json.Nodes;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Formats;
using PSMultiTools.Core.Packages;
using PSMultiTools.Core.Ps5;

namespace PSMultiTools.Core.Library;

public enum Ps5Source
{
    /// <summary>Folder on the computer.</summary>
    Folder,

    /// <summary>Package on the computer.</summary>
    Package,

    /// <summary>Folder on the console.</summary>
    Console,
}

/// <summary>An application, update or add-on in the PS5 library.</summary>
public sealed class Ps5Item : LibraryItem
{
    [Text]
    public const string Games = "Games", Applications = "Apps", Updates = "Updates", AddOns = "Add-ons", Homebrew = "Homebrew";
    public const string Ps4 = "PS4";

    /// <summary>Highest firmware for which homebrew support is known. Newer requirements get a warning.</summary>
    private const ulong HighestFirmware = 0x1001_0000_0000_0000;

    public required Ps5Source Source { get; init; }

    /// <summary>Values of param.json, null for PS4 folders and homebrew without this file.</summary>
    public Ps5ParamInfo? Param { get; private set; }

    /// <summary>Values of param.sfo, only for PS4 folders and packages.</summary>
    public SfoFile? Sfo { get; private set; }

    public string ContentId { get; private set; } = "";

    /// <summary>Names of the files and folders directly in the backup, in lower case.</summary>
    public IReadOnlySet<string> Content { get; set; } = new HashSet<string>();

    /// <summary>The folder "decrypted" with programs that can be changed.</summary>
    public bool HasDecrypted => Content.Contains("decrypted");

    public bool HasFakelib => Content.Contains("fakelib");

    public bool HasManifest => Content.Contains("manifest.json");

    /// <summary>Content IDs of the same game in all regions, from contentids.json.</summary>
    public IReadOnlyList<string> ContentIds { get; set; } = [];

    /// <summary>Result of the file check, null when it was switched off or not possible.</summary>
    public Ps5FileCheck? Files { get; set; }

    /// <summary>State of eboot.bin and the libraries, read when the entry is selected.</summary>
    public string? Programs { get; set; }

    /// <summary>True when at least one program has to be signed before the console starts it.</summary>
    public bool NeedsSigning { get; set; }

    /// <summary>True while the size of the folder is calculated.</summary>
    public bool IsMeasuring { get; set; }

    /// <summary>Only on the console: true when the title is registered there.</summary>
    public bool? IsInstalled { get; set; }

    /// <summary>"Debug", "Retail" or "Metadata only" for packages.</summary>
    public string PackageType { get; set; } = "";

    /// <summary>Why param.json of a package could not be read, or null.</summary>
    public string? Problem { get; set; }

    /// <summary>All files of a split package, the one to open first. Empty for everything else.</summary>
    public IReadOnlyList<string> Parts { get; set; } = [];

    /// <summary>File with the newest version on the servers of Sony, "" when unknown.</summary>
    public string UpdateAddress => Param?.Root.Text("versionFileUri").Trim() ?? "";

    /// <summary>Content version, for PS4 the version of the application.</summary>
    public string Version => Param is { } param ? param.ContentVersion : Sfo is { } sfo ? sfo.Text("APP_VER") is { Length: > 0 } version ? version : sfo.Text("VERSION") : "";

    /// <summary>Required firmware as "09.00", "" when any version is fine.</summary>
    public string Firmware => Param is { } param ? param.RequiredFirmware : Sfo?.Number("SYSTEM_VER") is { } system and > 0 ? $"{system >> 24:x2}.{(system >> 16) & 0xFF:x2}" : "";

    public string Region => Ps5ParamInfo.RegionOf(ContentId) is { Length: > 0 } region ? region : Id is ['E', 'L', 'J', ..] ? Mark("Japan") : Id is ['E', 'C', 'A', ..] or ['E', 'L', 'A', ..] ? Mark("Asia") : "";

    /// <summary>True when the required firmware is newer than any version with homebrew support.</summary>
    public bool NeedsNewerFirmware => Param?.Root.Text("requiredSystemSoftwareVersion").Trim() is { Length: 18 } text && text.StartsWith("0x", StringComparison.OrdinalIgnoreCase)
        && ulong.TryParse(text.AsSpan(2), System.Globalization.NumberStyles.AllowHexSpecifier, System.Globalization.CultureInfo.InvariantCulture, out ulong version) && version > HighestFirmware;

    /// <summary>Takes title, ids and group from a param.json.</summary>
    /// <param name="kind">"Update" or "Add-on" when it is known from a package or folder name.</param>
    public void Use(Ps5ParamInfo param, string fallbackTitle, string kind = "")
    {
        Param = param;
        ContentId = param.ContentId.Trim();
        Id = param.TitleId.Trim();
        Title = param.Title.Trim() is { Length: > 0 } title ? title : fallbackTitle;
        Group = kind switch { "Update" => Updates, "Add-on" => AddOns, _ => GroupOf(param) };
    }

    public void Use(SfoFile sfo, string fallbackTitle)
    {
        Sfo = sfo;
        ContentId = sfo.Text("CONTENT_ID").Trim();
        Id = sfo.Text("TITLE_ID").Trim();
        Title = sfo.Text("TITLE").Trim() is { Length: > 0 } title ? title : fallbackTitle;
        Group = Ps4;
    }

    private static string GroupOf(Ps5ParamInfo param)
    {
        if (param.Category is not (0 or null) || param.TitleId.StartsWith("NPXS", StringComparison.OrdinalIgnoreCase)) return Applications;
        // Homebrew has no real content ID, or an SDK version of zero and no address for updates. Repacked games can have a zero as well, but they keep the address.
        bool hasNoSdk = param.SdkVersion.Length > 0 && Ps5ParamInfo.FirmwareText(param.SdkVersion).Length == 0;
        bool isHomebrew = param.ContentId.Trim().Length == 0 || param.ContentId.StartsWith("IV", StringComparison.OrdinalIgnoreCase)
            || (hasNoSdk && param.Root.Text("versionFileUri").Trim().Length == 0);
        return isHomebrew ? Homebrew : Games;
    }

    /// <summary>Fills the texts of the details panel again. Call it on the UI thread once the entry is shown.</summary>
    public void Describe()
    {
        Details.Clear();
        var root = Param?.Root;
        AddDetail(T("Type"), TypeText);
        AddDetail(T("Version"), Version);
        if (Param is not null) AddDetail(T("Firmware"), Firmware.Length > 0 ? NeedsNewerFirmware ? T($"{Firmware} (may be too new)") : T($"{Firmware} (compatible)") : T("Any"));
        else AddDetail(T("Firmware"), Firmware.Length > 0 ? $"PS4 {Firmware}" : "");
        AddDetail(T("Size"), Size > 0 ? ByteSize.Format(Size) : IsMeasuring ? T("Calculating") : "");
        AddDetail(T("Region"), T(Region));
        if (IsInstalled is { } installed) AddDetail(T("Installed"), installed ? T("Yes") : T("No"));
        AddDetail(T("Package"), PackageType.Length == 0 ? "" : Parts.Count > 1 ? ListOf([PackageType, Counts.Files(Parts.Count)]) : PackageType);
        AddDetail(T("Master version"), Param?.MasterVersion);
        AddDetail(T("SDK version"), Param is { } p ? Ps5ParamInfo.FirmwareText(p.SdkVersion) : "");
        AddDetail(T("License"), JsonParamKeys.LicenseName(Param?.DrmType));
        AddDetail(T("Content ID"), ContentId);
        AddDetail(T("All content IDs"), string.Join('\n', ContentIds));
        AddDetail(T("Concept ID"), Param?.ConceptId);
        AddDetail(T("Programs"), Programs);
        AddDetail(T("Files"), ListOf(Files?.Included ?? []));
        AddDetail(T("More folders"), ListOf([HasDecrypted ? "decrypted" : "", HasFakelib ? "fakelib" : ""]));
        if (root?.Find("localizedParameters") is JsonObject titles) DescribeTitles(titles);
        AddDetail("PubTools", root is null ? "" : ListOf([root.Text("pubtools", "toolVersion"), root.Text("pubtools", "creationDate")]));
        AddDetail(T("Opens"), Param?.DeeplinkUri);
        // The last part of the address names the update file. The whole address is opened with an action.
        AddDetail(T("Update file"), UpdateAddress[(UpdateAddress.LastIndexOf('/') + 1)..].Replace("-version.xml", "", StringComparison.OrdinalIgnoreCase));
        AddDetail(Source == Ps5Source.Package ? T("File") : T("Folder"), Path);

        var notes = new List<string>();
        if (Problem is not null) notes.Add(Problem);
        if (NeedsNewerFirmware) notes.Add(T($"Needs firmware {Firmware}. It may not start on consoles with homebrew support (10.01 and older)."));
        if (Files is { Missing.Count: > 0 } check) notes.Add(T($"Files are missing: {ListOf(check.Missing)}."));
        Note = notes.Count > 0 ? string.Join('\n', notes) : null;
    }

    private string TypeText => Param is not { } param ? Sfo is null ? T("Homebrew") : T("PS4 app")
        : Group == Updates ? T("Update") : Group == AddOns ? T("Add-on") : param.Category is 0 && param.DeeplinkUri.Trim().Length > 0 ? T("Shortcut") : T(param.CategoryText);

    /// <summary>Games often repeat the same title in every language. Only different ones are worth reading.</summary>
    private void DescribeTitles(JsonObject titles)
    {
        var all = titles.Where(t => t.Value is JsonObject).Select(t => (t.Key, Text: ((JsonObject)t.Value!).Text(JsonRegions.TitleName).Trim())).Where(t => t.Text.Length > 0).ToList();
        var others = all.Where(t => !t.Text.Equals(Title, StringComparison.OrdinalIgnoreCase)).GroupBy(t => t.Text);
        AddDetail(T("Other titles"), string.Join('\n', others.Select(g => Titled(ListOf(g.Select(t => JsonRegions.LanguageName(t.Key))), g.Key))));
        AddDetail(T("Languages"), all.Count > 1 ? ListOf(all.Select(t => JsonRegions.LanguageName(t.Key))) : "");
    }
}

/// <summary>Which files a backup contains.</summary>
/// <param name="Missing">Files that every complete backup of a game has.</param>
/// <param name="Included">Further files that tell something about the backup.</param>
public sealed record Ps5FileCheck(IReadOnlyList<string> Missing, IReadOnlyList<string> Included)
{
    private static readonly string[] Expected = ["eboot.bin", "sce_module/libc.prx", "sce_sys/icon0.png", "sce_sys/keystone", "sce_sys/nptitle.dat", "sce_sys/about/right.sprx"];

    private static readonly (string File, string Name)[] Known =
    [
        ("sce_sys/trophy2/trophy00.ucp", "trophies"), ("sce_sys/uds/uds00.ucp", "UDS"), ("sce_sys/keystone", "keystone"), ("sce_sys/nptitle.dat", "nptitle.dat"),
        ("disc_info.dat", "disc_info.dat"), ("sce_sys/disc_info.dat", "disc_info.dat"),
        ("ext_info.dat", "ext_info.dat"), ("sce_sys/ext_info.dat", "ext_info.dat"), ("sce_sys/about/right.sprx", "right.sprx"),
        ("sce_sys/about/right.sprx.auth_info", "right.sprx.auth_info"), ("sce_sys/snd0.at9", "music"),
    ];

    /// <param name="files">Relative paths with "/", compared without regard to case.</param>
    /// <param name="isGame">False for shortcuts and homebrew, which do not need the files of a game.</param>
    public static Ps5FileCheck Of(IReadOnlySet<string> files, bool isGame)
        => new(isGame ? [.. Expected.Where(f => !files.Contains(f))] : [], [.. Known.Where(k => files.Contains(k.File)).Select(k => k.Name).Distinct()]);
}
