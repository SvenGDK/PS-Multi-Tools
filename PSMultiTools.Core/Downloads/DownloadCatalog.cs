using System.Reflection;
using System.Text.Json;
using System.Text.Json.Serialization;
using PSMultiTools.Core.Consoles;

namespace PSMultiTools.Core.Downloads;

/// <summary>One file of the download list.</summary>
public sealed class DownloadEntry
{
    public required ConsoleId Console { get; init; }

    /// <summary>Filter, for example "Homebrew" or "Firmware", in English. It is translated where it is shown, like the title and the note.</summary>
    public required string Category { get; init; }

    public required string Title { get; init; }

    // Not "init": the JSON generator replaces defaults of init properties by null when a value is missing.
    public string Author { get; set; } = "";

    public string Version { get; set; } = "";

    /// <summary>Web address, "mirror:/path" for the own download server or "sony:console:type" for the newest official firmware.</summary>
    public required string Url { get; init; }

    /// <summary>GitHub repository "owner/name". With <see cref="Asset"/> the newest release is looked up before the download.</summary>
    public string? Repo { get; init; }

    /// <summary>Name of the file in a release. * stands for any text.</summary>
    public string? Asset { get; init; }

    /// <summary>Home page of the project.</summary>
    public string? Page { get; init; }

    /// <summary>Hint about the file.</summary>
    public string? Note { get; init; }

    /// <summary>"Windows", "Linux" or "macOS" for programs that run on a computer.</summary>
    public string? System { get; init; }

    public long Size { get; init; }

    /// <summary>Own file name, needed for firmware files that all have the same name.</summary>
    public string? FileName { get; init; }

    [JsonIgnore]
    public bool IsMirror => Url.StartsWith("mirror:", StringComparison.Ordinal);

    [JsonIgnore]
    public bool IsFirmwareFeed => Url.StartsWith("sony:", StringComparison.Ordinal);

    /// <summary>Where the file comes from, as shown in the list.</summary>
    [JsonIgnore]
    public string Source => IsMirror ? T("Mirror") : IsFirmwareFeed ? "Sony" : Uri.TryCreate(Url, UriKind.Absolute, out var uri) ? uri.Host switch
    {
        "github.com" or "raw.githubusercontent.com" => "GitHub",
        "buildbot.libretro.com" => "RetroArch",
        var host => host,
    } : "";
}

[JsonSourceGenerationOptions(PropertyNamingPolicy = JsonKnownNamingPolicy.CamelCase, UseStringEnumConverter = true, DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingDefault)]
[JsonSerializable(typeof(List<DownloadEntry>))]
[JsonSerializable(typeof(List<GuideEntry>))]
internal sealed partial class CatalogJson : JsonSerializerContext;

/// <summary>The download list that is part of the program (Data/downloads.json).</summary>
public sealed class DownloadCatalog
{
    /// <summary>Name of the setting with an own server address.</summary>
    public const string MirrorKey = "mirror";

    private static readonly Lazy<DownloadCatalog> Loaded = new(() => new DownloadCatalog(ReadResource("downloads.json", CatalogJson.Default.ListDownloadEntry)));

    private DownloadCatalog(List<DownloadEntry> entries) => Entries = entries;

    public static DownloadCatalog Current => Loaded.Value;

    public IReadOnlyList<DownloadEntry> Entries { get; }

    /// <summary>
    /// Address of the server for files without an official source. It is not part of the public source code:
    /// Data/mirror.txt is ignored by git and only included when it exists.
    /// </summary>
    public static string? MirrorAddress { get; } = ReadMirror();

    /// <summary>Replaces "mirror:" by the address of the server. Null when there is no address.</summary>
    public static string? ExpandMirror(string? text, string? mirror) => text?.StartsWith("mirror:", StringComparison.Ordinal) != true ? text : mirror is null ? null : mirror.TrimEnd('/') + text["mirror:".Length..];

    public IEnumerable<DownloadEntry> For(ConsoleId console) => Entries.Where(e => e.Console == console);

    public IEnumerable<DownloadEntry> Search(SearchWords words)
        => Entries.Where(e => words.FitIn($"{T(e.Title)} {e.Title} {e.Author} {T(e.Category)} {e.Category} {e.Version} {e.Console}"));

    internal static List<T> ReadResource<T>(string name, System.Text.Json.Serialization.Metadata.JsonTypeInfo<List<T>> type)
    {
        using var stream = Assembly.GetExecutingAssembly().GetManifestResourceStream($"PSMultiTools.Core.Data.{name}") ?? throw new InvalidOperationException($"{name} is not part of the program.");
        return JsonSerializer.Deserialize(stream, type) ?? [];
    }

    private static string? ReadMirror()
    {
        using var stream = Assembly.GetExecutingAssembly().GetManifestResourceStream("PSMultiTools.Core.Data.mirror.txt");
        if (stream is null) return null;
        using var reader = new StreamReader(stream);
        string text = reader.ReadToEnd().Trim().TrimEnd('/');
        return Uri.TryCreate(text, UriKind.Absolute, out _) ? text : null;
    }
}

/// <summary>A link, address or value on the Guides tab.</summary>
public sealed class GuideEntry
{
    public required ConsoleId Console { get; init; }

    /// <summary>Heading, for example "Firmware 9.00".</summary>
    public required string Section { get; init; }

    public required string Title { get; init; }

    public string Text { get; set; } = "";

    /// <summary>Page to open.</summary>
    public string? Url { get; init; }

    /// <summary>Value to copy, such as a DNS address. "mirror:/path" stands for a page of the own download server.</summary>
    public string? Value { get; init; }

    public static IReadOnlyList<GuideEntry> All { get; } = DownloadCatalog.ReadResource("guides.json", CatalogJson.Default.ListGuideEntry);
}
