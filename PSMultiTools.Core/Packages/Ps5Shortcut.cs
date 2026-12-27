using System.Globalization;
using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Imaging;
using PSMultiTools.Core.Sound;

namespace PSMultiTools.Core.Packages;

/// <summary>
/// An app for the home screen of the PS5 without a program of its own: it opens a web page, a page of the system or a homebrew app.
/// The project is a folder with manifest.json and sce_sys (param.json, pictures, music) and an INI file with the paths of its parts.
/// param.json and manifest.json are changed in place, so values that are not known here stay.
/// </summary>
public sealed partial class Ps5Shortcut
{
    public const string DefaultContentId = "IV9999-NPXS12345_00-XXXXXXXXXXXXXXXX";
    public const int IconSize = 512;
    private const string Section = "PKGProject";
    private const long MediaCategory = 65536;

    private const string Countries = "US AE AR AT AU BE BG BH BO BR CA CH CL CN CO CR CY CZ DE DK EC ES FI FR GB GR GT HK HN HR HU ID IE IL IN IS IT JP KR KW LB LU MT MX MY NI NL NO NZ OM PA PE PL PT PY QA RO RU SA SE SG SI SK SV TH TR TW UA UY ZA default";
    private const string Languages = "ar-AE cs-CZ da-DK de-DE defaultLanguage el-GR en-GB en-US es-419 es-ES fi-FI fr-CA fr-FR hu-HU id-ID it-IT ja-JP ko-KR nl-NL no-NO pl-PL pt-BR pt-PT ro-RO ru-RU sv-SE th-TH tr-TR vi-VN zh-Hans zh-Hant";
    private static readonly JsonSerializerOptions Readable = new() { WriteIndented = true, Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping };

    private JsonObject param = CreateParam();
    private JsonObject manifest = CreateManifest();

    /// <summary>Folder of the project, null when it was never saved.</summary>
    public string? Folder { get; private set; }

    public string? IniPath { get; private set; }

    /// <summary>Name on the home screen, for all languages.</summary>
    public string Title { get; set; } = T("No title");

    /// <summary>Address that the console opens, for example "https://example.org" or "pssettings:play?function=debug_settings".</summary>
    public string Link { get; set; } = "";

    /// <summary>Shows the app below Media instead of Games.</summary>
    public bool IsMedia { get; set; }

    public string ContentId { get; set; } = DefaultContentId;

    /// <summary>Nine characters of the content ID.</summary>
    public string TitleId => Ps5ParamInfo.TitleIdOf(ContentId);

    /// <summary>Version as "01.000.000".</summary>
    public string Version { get; set; } = "01.000.000";

    /// <summary>Lowest firmware as 16 digits after "0x". Only zeros mean any firmware.</summary>
    public string RequiredFirmware { get; set; } = "0x0000000000000000";

    /// <summary>The console keeps the data of the web page.</summary>
    public bool UsesHttpCache { get; set; }

    /// <summary>More power for the web page.</summary>
    public bool IsTwinTurbo { get; set; }

    /// <summary>Picture for the icon in any format, null for none.</summary>
    public string? Icon { get; set; }

    /// <summary>Picture for the background in any format, null for none.</summary>
    public string? Background { get; set; }

    /// <summary>AT9 file that plays on the home screen, null for none.</summary>
    public string? Music { get; set; }

    /// <summary>Address that starts a program with the payload websrv on the console.</summary>
    /// <param name="path">Program on the console, for example "/data/homebrew/App/app.elf".</param>
    public static string HomebrewLink(string path, string arguments)
    {
        string folder = path[..Math.Max(1, path.LastIndexOf('/'))];
        string values = string.Join('+', new[] { path }.Concat(arguments.Split(' ', StringSplitOptions.RemoveEmptyEntries)).Select(Uri.EscapeDataString));
        return $"http://127.0.0.1:8080/hbldr?pipe=0&daemon=1&path={Uri.EscapeDataString(path)}&args={values}&cwd={Uri.EscapeDataString(folder)}".Replace("%2F", "/",
            StringComparison.Ordinal);
    }

    /// <summary>The program and its arguments of an address made by <see cref="HomebrewLink"/>, null for other addresses.</summary>
    public static (string Path, string Arguments)? ParseHomebrewLink(string link)
    {
        if (HomebrewPattern().Match(link) is not { Success: true } match) return null;
        string[] values = [.. match.Groups["args"].Value.Split('+').Select(Uri.UnescapeDataString)];
        return (Uri.UnescapeDataString(match.Groups["path"].Value), string.Join(' ', values.Skip(1)));
    }

    /// <summary>The INI file of the project in a folder, null when there is none.</summary>
    public static string? FindIn(string folder)
        => Directory.EnumerateFiles(folder, "*.ini", FileNames.TopFiles)
            .FirstOrDefault(f => ByteSize.OfFile(f) < 1 << 20 && IniFile.Load(f).Sections.Contains(Section, StringComparer.OrdinalIgnoreCase));

    /// <summary>Null when a content ID can be used, else the reason.</summary>
    public static string? CheckContentId(string id) => ContentIdPattern().IsMatch(id) ? null : T("Enter a content ID such as IV9999-NPXS12345_00-XXXXXXXXXXXXXXXX.");

    public static string? CheckVersion(string version) => VersionPattern().IsMatch(version) ? null : T("Enter a version such as 01.000.000.");

    /// <summary>Accepts "09.00", "9.00" and "0x0900000000000000".</summary>
    /// <returns>The form for param.json, or null when the text is no firmware version.</returns>
    public static string? ParseFirmware(string text)
    {
        text = text.Trim();
        if (text.Length == 0) return "0x0000000000000000";
        if (HexPattern().Match(text) is { Success: true } hex) return "0x" + hex.Groups[1].Value.PadRight(16, '0').ToUpperInvariant();
        var match = FirmwarePattern().Match(text);
        return match.Success ? $"0x{match.Groups[1].Value.PadLeft(2, '0')}{match.Groups[2].Value}000000000000" : null;
    }

    /// <summary>Null when a link can be used, else the reason.</summary>
    public static string? CheckLink(string link) => link.Length == 0 ? T("Enter the address that the app opens.")
        : link.Any(char.IsWhiteSpace) || !LinkPattern().IsMatch(link)
            ? T("Enter an address that starts with its scheme, for example https://example.org or pssettings:play?function=debug_settings.") : null;

    /// <summary>Opens a project by its INI file. Projects of version 16 can be opened too.</summary>
    public static Ps5Shortcut Load(string iniPath)
    {
        iniPath = Path.GetFullPath(iniPath);
        var ini = IniFile.Load(iniPath);
        if (!ini.Sections.Contains(Section, StringComparer.OrdinalIgnoreCase)) throw new UserException(T($"{Path.GetFileName(iniPath)} is not a shortcut project."));
        // The folder may have been moved together with the INI file.
        string own = Path.GetDirectoryName(iniPath)!, stored = ini[Section, "Path"] ?? "";
        string folder = File.Exists(Path.Combine(own, "sce_sys", "param.json")) || stored.Length == 0 || !Directory.Exists(stored) ? own : stored;
        var project = new Ps5Shortcut { Folder = folder, IniPath = iniPath };

        string paramPath = Path.Combine(folder, "sce_sys", "param.json"), manifestPath = Path.Combine(folder, "manifest.json");
        if (File.Exists(paramPath))
        {
            var info = Ps5ParamInfo.Parse(File.ReadAllText(paramPath));
            project.param = info.Root;
            (project.Title, project.Link, project.IsMedia) = (info.Title, info.DeeplinkUri, info.Category == MediaCategory);
            if (info.ContentId.Length > 0) project.ContentId = info.ContentId;
            if (info.ContentVersion.Length > 0) project.Version = info.ContentVersion;
            if (TextOf(info.Root["requiredSystemSoftwareVersion"]) is { Length: > 0 } firmware) project.RequiredFirmware = firmware;
        }
        else
        {
            project.Title = ini[Section, "Title"] is { Length: > 0 } title ? title : project.Title;
            project.Link = ini[Section, "URL"] ?? "";
            project.IsMedia = ini[Section, "Category"] is { Length: > 0 } category && category != "Game";
        }
        if (File.Exists(manifestPath))
        {
            try { project.manifest = JsonNode.Parse(File.ReadAllText(manifestPath).TrimStart('\uFEFF')) as JsonObject ?? project.manifest; }
            catch (JsonException ex) { throw new UserException(Sentences(T("manifest.json is damaged."), UserException.PlaceOf(ex)), ex); }
            (project.UsesHttpCache, project.IsTwinTurbo) = (IsTrue(project.manifest["enableHttpCache"]), IsTrue(project.manifest["twinTurbo"]));
        }
        project.Icon = Existing(Path.Combine(folder, "sce_sys", "icon0.png"), ini[Section, "Icon"]);
        project.Background = Existing(Path.Combine(folder, "sce_sys", "pic0.png"), ini[Section, "Background"]);
        project.Music = Existing(Path.Combine(folder, "sce_sys", "snd0.at9"), ini[Section, "Soundtrack"]);
        return project;
    }

    /// <summary>Writes only the files that belong into the package, for a build without saving the project.</summary>
    public void Export(string folder) => WriteContent(folder);

    /// <summary>Writes the project into a folder: param.json, manifest.json, pictures, music, the package project and the INI file.</summary>
    public void Save(string folder)
    {
        folder = Path.GetFullPath(folder);
        (Icon, Background, Music) = WriteContent(folder);

        string name = FileNames.Clean(Title, "shortcut"), ini = Path.Combine(folder, name + ".ini"), project = Path.Combine(folder, name + ".gp5");
        // After a change of the title the files with the old name belong to nothing.
        if (IniPath is not null && Path.GetDirectoryName(IniPath) == folder && !string.Equals(IniPath, ini, StringComparison.OrdinalIgnoreCase))
        {
            File.Delete(IniPath);
            File.Delete(Path.ChangeExtension(IniPath, ".gp5"));
        }
        ToProject(folder).Save(project);
        var file = new IniFile();
        file[Section, "Title"] = Title;
        file[Section, "Background"] = Background ?? "";
        file[Section, "Category"] = IsMedia ? "Media" : "Game";
        file[Section, "Icon"] = Icon ?? "";
        file[Section, "Soundtrack"] = Music ?? "";
        file[Section, "URL"] = Link;
        file[Section, "Path"] = folder;
        file[Section, "GP5Created"] = "True";
        file.Save(ini);
        (Folder, IniPath) = (folder, ini);
    }

    private (string? Icon, string? Background, string? Music) WriteContent(string folder)
    {
        Check();
        string system = Path.Combine(folder, "sce_sys");
        // Everything is read before something is written, because the pictures can come from this folder.
        byte[]? icon = Icon is null ? null : ReadPicture(Icon, IconSize, IconSize, exact: true);
        byte[]? background = Background is null ? null : ReadPicture(Background, 3840, 2160, exact: false);
        byte[]? music = Music is null ? null : ReadMusic(Music);

        UpdateParam();
        UpdateManifest();
        OutputFile.WriteAllText(Path.Combine(system, "param.json"), param.ToJsonString(Readable));
        OutputFile.WriteAllText(Path.Combine(folder, "manifest.json"), manifest.ToJsonString(Readable));
        return (Write(Path.Combine(system, "icon0.png"), icon), Write(Path.Combine(system, "pic0.png"), background), Write(Path.Combine(system, "snd0.at9"), music));
    }

    /// <summary>The package project with exactly the files of the shortcut. Other files in the folder are not packed.</summary>
    public static Ps5Project ToProject(string folder)
    {
        var project = Ps5Project.Create();
        foreach (string file in (string[])["manifest.json", "sce_sys/param.json", "sce_sys/icon0.png", "sce_sys/pic0.png", "sce_sys/snd0.at9"])
            if (Path.Combine([folder, .. file.Split('/')]) is var path && File.Exists(path)) project.Add(path, file, 0);
        return project;
    }

    /// <summary>The three parts of a version as they are written in manifest.json and param.json.</summary>
    internal static (string App, string React, string Master) SplitVersion(string version)
    {
        int[] parts = [.. version.Split('.').Select(p => int.Parse(p, CultureInfo.InvariantCulture))];
        string plain = string.Create(CultureInfo.InvariantCulture, $"{parts[0]}.{parts[1]}.{parts[2]}");
        return (plain + "+000", plain + "-000.0", string.Create(CultureInfo.InvariantCulture, $"{parts[0]:00}.{parts[1] % 100:00}"));
    }

    private void Check()
    {
        if (Title.Trim().Length == 0) throw new UserException(T("Enter a title."));
        if ((CheckLink(Link) ?? CheckContentId(ContentId) ?? CheckVersion(Version)) is { } problem) throw new UserException(problem);
    }

    private void UpdateParam()
    {
        param["applicationCategoryType"] = IsMedia ? MediaCategory : 0;
        param["contentId"] = ContentId;
        param["contentVersion"] = Version;
        param["masterVersion"] = SplitVersion(Version).Master;
        param["titleId"] = TitleId;
        SetAfter(param, "deeplinkUri", Link, "downloadDataSize");
        SetAfter(param, "requiredSystemSoftwareVersion", RequiredFirmware, "masterVersion");
        if (param["localizedParameters"] is not JsonObject languages) param["localizedParameters"] = languages = CreateParam()["localizedParameters"]!.DeepClone().AsObject();
        foreach (string language in languages.Where(l => l.Value is JsonObject).Select(l => l.Key).ToList()) languages[language]!["titleName"] = Title;
    }

    private void UpdateManifest()
    {
        var (app, react, _) = SplitVersion(Version);
        manifest["applicationName"] = Title;
        manifest["applicationVersion"] = app;
        manifest["reactNativePlaystationVersion"] = react;
        manifest["titleId"] = TitleId;
        manifest["enableHttpCache"] = UsesHttpCache;
        manifest["twinTurbo"] = IsTwinTurbo;
    }

    /// <summary>Sets a value and puts a new one behind the key it follows in files of the console.</summary>
    private static void SetAfter(JsonObject target, string key, string value, string previous)
    {
        if (target.ContainsKey(key) || !target.ContainsKey(previous)) target[key] = value;
        else target.Insert(target.IndexOf(previous) + 1, key, value);
    }

    /// <summary>A picture as PNG. The size is changed when it has to be exact or when the shape is another one.</summary>
    private static byte[] ReadPicture(string path, int width, int height, bool exact)
    {
        byte[] data = File.ReadAllBytes(path);
        var (w, h) = Pictures.SizeOf(data);
        bool fits = exact ? (w, h) == (width, height) : w * height == h * width;
        return fits ? Pictures.IsPng(data) ? data : Pictures.ToPng(data) : Pictures.ToPng(data, width, height, PictureMode.Fill);
    }

    private static byte[] ReadMusic(string path)
    {
        if (!SoundInfo.Read(path).IsAtrac9) throw new UserException(T($"{Path.GetFileName(path)} is not an AT9 file. Convert it first."));
        return File.ReadAllBytes(path);
    }

    private static string? Write(string path, byte[]? data)
    {
        if (data is null) { File.Delete(path); return null; }
        OutputFile.WriteAllBytes(path, data);
        return path;
    }

    private static string? Existing(params string?[] paths) => paths.FirstOrDefault(p => p is { Length: > 0 } && File.Exists(p));

    private static string TextOf(JsonNode? node) => node is JsonValue value && value.TryGetValue(out string? text) ? text : "";

    private static bool IsTrue(JsonNode? node) => node is JsonValue value && value.TryGetValue(out bool flag) && flag;

    private static JsonObject CreateParam()
    {
        var ages = new JsonObject();
        foreach (string country in Countries.Split(' ')) ages[country] = 0;
        var languages = new JsonObject();
        foreach (string language in Languages.Split(' ')) languages[language] = language == "defaultLanguage" ? "en-US" : new JsonObject { ["titleName"] = "" };
        return new JsonObject
        {
            ["ageLevel"] = ages, ["applicationCategoryType"] = 0, ["applicationDrmType"] = "free", ["attribute"] = 0, ["attribute2"] = 0, ["attribute3"] = 0,
            ["conceptId"] = "99999", ["contentBadgeType"] = 0, ["contentId"] = DefaultContentId, ["contentVersion"] = "01.000.000", ["downloadDataSize"] = 0,
            ["localizedParameters"] = languages, ["masterVersion"] = "01.00", ["titleId"] = "NPXS12345",
        };
    }

    private static JsonObject CreateManifest() => new()
    {
        ["applicationData"] = new JsonObject { ["branchType"] = "release" }, ["applicationName"] = "", ["applicationVersion"] = "0.0.0+000", ["bootAnimation"] = "default",
        ["commitHash"] = "",
        ["enableHttpCache"] = false, ["repositoryUrl"] = "", ["reactNativePlaystationVersion"] = "0.00.0-000.0", ["titleId"] = "NPXS12345", ["twinTurbo"] = false,
    };

    [GeneratedRegex(@"^[A-Z]{2}\d{4}-[A-Z]{4}\d{5}_\d{2}-[A-Z0-9]{16}$", RegexOptions.CultureInvariant)]
    private static partial Regex ContentIdPattern();

    [GeneratedRegex(@"^\d{2}\.\d{3}\.\d{3}$", RegexOptions.CultureInvariant)]
    private static partial Regex VersionPattern();

    [GeneratedRegex(@"^0x([0-9A-Fa-f]{1,16})$", RegexOptions.CultureInvariant)]
    private static partial Regex HexPattern();

    [GeneratedRegex(@"^http://127\.0\.0\.1:8080/hbldr\?.*\bpath=(?<path>[^&]+)&args=(?<args>[^&]*)", RegexOptions.CultureInvariant)]
    private static partial Regex HomebrewPattern();

    [GeneratedRegex(@"^(\d{1,2})\.(\d{2})$", RegexOptions.CultureInvariant)]
    private static partial Regex FirmwarePattern();

    [GeneratedRegex(@"^[A-Za-z][A-Za-z0-9+.-]*:\S+$", RegexOptions.CultureInvariant)]
    private static partial Regex LinkPattern();
}
