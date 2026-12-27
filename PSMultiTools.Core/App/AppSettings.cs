using System.Text.Json.Serialization;

namespace PSMultiTools.Core.App;

/// <summary>Address and service numbers of one console.</summary>
public sealed class ConsoleAddress
{
    public string Host { get; set; } = "";
    public int FtpPort { get; set; }
    public int PayloadPort { get; set; }
    public string FtpUser { get; set; } = "anonymous";
    public string FtpPassword { get; set; } = "anonymous";

    [JsonIgnore]
    public bool HasHost => !string.IsNullOrWhiteSpace(Host);
}

public sealed class LibrarySettings
{
    public bool PlayMusic { get; set; } = true;
    public bool LoadIcons { get; set; } = true;
    public bool LoadBackgrounds { get; set; } = true;
    public bool SkipFileChecks { get; set; }
    public int ScanThreads { get; set; } = 8;
    public bool FtpLoadIcons { get; set; } = true;
    public bool FtpLoadBackgrounds { get; set; } = true;
    public bool FtpScanAllUsb { get; set; } = true;
    public bool FtpScanExt0 { get; set; } = true;
    public bool FtpScanExt1 { get; set; } = true;
    public bool DownloadCovers { get; set; } = true;

    /// <summary>Folders loaded last, per console, so a library opens with its content.</summary>
    public Dictionary<string, List<string>> Folders { get; set; } = [];
}

public sealed class WindowPlacement
{
    public double Width { get; set; } = 1280;
    public double Height { get; set; } = 820;
    public int? X { get; set; }
    public int? Y { get; set; }
    public bool Maximized { get; set; }
}

/// <summary>All settings of the user, stored as JSON.</summary>
public sealed class AppSettings
{
    /// <summary>Code of the chosen language, for example "pt-BR". Empty for the language of the system.</summary>
    public string Language { get; set; } = "";
    public string Theme { get; set; } = "Midnight";
    public bool FollowSystemTheme { get; set; }
    public string DownloadFolder { get; set; } = "";
    public bool CheckForUpdates { get; set; } = true;
    public int SoundVolume { get; set; } = 80;

    public ConsoleAddress Ps3 { get; set; } = new() { FtpPort = 21 };
    public ConsoleAddress Ps4 { get; set; } = new() { FtpPort = 2121, PayloadPort = 9090 };
    public ConsoleAddress Ps5 { get; set; } = new() { FtpPort = 2121, PayloadPort = 9021 };
    public LibrarySettings Library { get; set; } = new();
    public WindowPlacement Window { get; set; } = new();

    /// <summary>Paths of emulators by name, for example "PCSX2".</summary>
    public Dictionary<string, string> Emulators { get; set; } = [];

    /// <summary>Last folder of each file dialog.</summary>
    public Dictionary<string, string> LastFolders { get; set; } = [];

    /// <summary>Identifiers of the tools used last, newest first.</summary>
    public List<string> RecentTools { get; set; } = [];

    /// <summary>Free values of single tools, for example the address of a translation service.</summary>
    public Dictionary<string, string> Values { get; set; } = [];

    /// <summary>The folder downloads go to: the own choice or the Downloads folder of the system.</summary>
    [JsonIgnore]
    public string EffectiveDownloadFolder => DownloadFolder is { Length: > 0 } own && Directory.Exists(own) ? own : AppPaths.SystemDownloads;
}

[JsonSourceGenerationOptions(WriteIndented = true, PropertyNamingPolicy = JsonKnownNamingPolicy.CamelCase, AllowTrailingCommas = true, ReadCommentHandling = System.Text.Json.JsonCommentHandling.Skip)]
[JsonSerializable(typeof(AppSettings))]
internal sealed partial class SettingsJson : JsonSerializerContext;
