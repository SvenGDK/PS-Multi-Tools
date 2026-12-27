using System.Net;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using System.Text.RegularExpressions;
using HtmlAgilityPack;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Discs;
using PSMultiTools.Core.Net;

namespace PSMultiTools.Core.Library;

/// <summary>What psxdatacenter.com knows about a game. Missing values are empty.</summary>
public sealed record GameData
{
    public string Title { get; init; } = "";
    public string Region { get; init; } = "";
    public string Genre { get; init; } = "";
    public string Developer { get; init; } = "";
    public string Publisher { get; init; } = "";
    public string ReleaseDate { get; init; } = "";
    public string Description { get; init; } = "";
    public string CoverUrl { get; init; } = "";

    /// <summary>Address of the page.</summary>
    public string Page { get; init; } = "";
}

[JsonSerializable(typeof(GameData))]
internal sealed partial class GameDataJson : JsonSerializerContext;

/// <summary>Reads the pages of psxdatacenter.com for PS1 and PS2 games. Pages and lists are kept in the cache.</summary>
public static partial class Ps1Ps2DataCenter
{
    private const string Site = "https://psxdatacenter.com/";
    private static readonly TimeSpan ListAge = TimeSpan.FromDays(60);
    private static readonly TimeSpan MissingAge = TimeSpan.FromDays(14);
    private static readonly SemaphoreSlim ListGate = new(1);

    /// <summary>Data of a game, or null when the site does not know the id. Throws when there is no connection.</summary>
    /// <param name="console">PS1 or PS2.</param>
    /// <param name="id">Title ID such as SLUS-00594. The other discs of a game have the same page.</param>
    /// <param name="title">Title for guessing the address when the list of the site is not available.</param>
    /// <param name="token">Stops the request.</param>
    public static async Task<GameData?> GetAsync(ConsoleId console, string id, string title, CancellationToken token)
    {
        if (DiscIds.Normalize(id) is not { } key) return null;
        var file = new FileInfo(Path.Combine(AppPaths.CacheFolder("PsxDataCenter"), $"{key}.json"));
        if (file.Exists && (file.Size > 2 || DateTime.UtcNow - file.LastWriteTimeUtc < MissingAge)) return file.Size <= 2 ? null : ReadCache(file.FullName);

        GameData? data = null;
        string? page = await FindPageAsync(console, key, title, token).ConfigureAwait(false);
        if (page is not null && await Http.GetBytesAsync(page, token).ConfigureAwait(false) is { } html) data = Parse(Decode(html), page);
        OutputFile.WriteAllBytes(file.FullName, data is null ? "{}"u8 : JsonSerializer.SerializeToUtf8Bytes(data, GameDataJson.Default.GameData));
        return data;
    }

    /// <summary>Address of the page of a game. The lists of the site name it for every disc.</summary>
    public static async Task<string?> FindPageAsync(ConsoleId console, string id, string title, CancellationToken token)
    {
        string region = RegionLetter(id);
        try
        {
            var pages = await LoadListAsync(console, region, token).ConfigureAwait(false);
            return pages.GetValueOrDefault(id);
        }
        catch (Exception ex) when (ex is HttpRequestException or IOException || (ex is OperationCanceledException && !token.IsCancellationRequested))
        {
            AppLog.Info($"The game list of psxdatacenter.com is not available: {ex.Message}");
            return GuessPage(console, id, title);
        }
    }

    /// <summary>Address of the page as the site builds it: the PS1 pages are sorted by the first letter of the title.</summary>
    public static string? GuessPage(ConsoleId console, string id, string title)
    {
        if (console == ConsoleId.PS2) return $"{Site}psx2/games2/{id}.html";
        char first = title.FirstOrDefault(char.IsLetterOrDigit);
        return first == 0 ? null : $"{Site}games/{RegionLetter(id)}/{(char.IsDigit(first) ? "0-9" : char.ToUpperInvariant(first).ToString())}/{id}.html";
    }

    /// <summary>Address of the cover without loading the page, or null.</summary>
    public static string? GuessCover(ConsoleId console, string id, string title)
        => console == ConsoleId.PS2 ? $"{Site}psx2/images2/covers/{id}.jpg"
            : GuessPage(console, id, title)?.Replace("/games/", "/images/covers/", StringComparison.Ordinal).Replace(".html", ".jpg", StringComparison.Ordinal);

    /// <summary>Reads the tables of a page. The rows are found by their labels.</summary>
    internal static GameData Parse(string html, string page)
    {
        var document = new HtmlDocument();
        document.LoadHtml(html);
        var values = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        foreach (var row in document.DocumentNode.SelectNodes("//*[@id='table4']//tr")?.AsEnumerable() ?? [])
        {
            var cells = row.SelectNodes("./td");
            if (cells is { Count: >= 2 } && Text(cells[0]) is { Length: > 0 } label) values.TryAdd(label, Text(cells[1]));
        }
        string Value(string label) => values.GetValueOrDefault(label)?.Trim(' ', '.', '/') ?? "";
        var cover = document.DocumentNode.SelectSingleNode("//*[@id='table2']//td[contains(@class,'sectional')]//img[contains(@src,'covers/')]");
        return new GameData
        {
            Title = Value("OFFICIAL TITLE"), Genre = Value("GENRE / STYLE"), Developer = Value("DEVELOPER"), Publisher = Value("PUBLISHER"), ReleaseDate = Value("DATE RELEASED"),
            Region = Value("REGION").ToUpperInvariant() switch { "PAL" => "Europe", "NTSC-U" => "US", "NTSC-J" => "Japan", _ => "" },
            Description = Paragraphs(document.DocumentNode.SelectSingleNode("//*[@id='table16']//td")),
            CoverUrl = cover?.GetAttributeValue("src", "") is { Length: > 0 } source && Uri.TryCreate(new Uri(page), source, out var address) ? address.AbsoluteUri : "",
            Page = page,
        };
    }

    /// <summary>Id and page of every disc in a list of the site.</summary>
    internal static Dictionary<string, string> ParseList(string html, string address)
    {
        var pages = new Dictionary<string, string>();
        foreach (Match row in ListRow().Matches(html))
        {
            if (PageLink().Match(row.Value) is not { Success: true } link || !Uri.TryCreate(new Uri(address), link.Groups[1].Value, out var page)) continue;
            foreach (Match id in ListedId().Matches(Tag().Replace(row.Value, " "))) pages.TryAdd(id.Value, page.AbsoluteUri);
        }
        return pages;
    }

    /// <summary>Text of a page. Some pages are UTF-16, the others use the old Windows code page.</summary>
    internal static string Decode(byte[] html)
    {
        if (html is [0xFF, 0xFE, ..]) return Encoding.Unicode.GetString(html.AsSpan(2));
        if (html is [0xFE, 0xFF, ..]) return Encoding.BigEndianUnicode.GetString(html.AsSpan(2));
        if (System.Text.Unicode.Utf8.IsValid(html)) return Encoding.UTF8.GetString(html);
        Encoding.RegisterProvider(CodePagesEncodingProvider.Instance);
        return Encoding.GetEncoding(1252).GetString(html);
    }

    /// <summary>The site knows three regions: U, P (Europe) and J with all Asian countries.</summary>
    private static string RegionLetter(string id) => DiscIds.RegionOf(id) switch { "US" => "U", "Europe" => "P", _ => "J" };

    private static async Task<Dictionary<string, string>> LoadListAsync(ConsoleId console, string region, CancellationToken token)
    {
        string name = $"{region.ToLowerInvariant()}list", address = console == ConsoleId.PS2 ? $"{Site}psx2/{name}2.html" : $"{Site}{name}.html";
        string file = Path.Combine(AppPaths.CacheFolder("PsxDataCenter"), $"{console}-{name}.txt");
        await ListGate.WaitAsync(token).ConfigureAwait(false);
        try
        {
            var info = new FileInfo(file);
            if (info.Exists && DateTime.UtcNow - info.LastWriteTimeUtc < ListAge)
                return File.ReadLines(file).Select(l => l.Split('\t')).Where(p => p.Length == 2).ToDictionary(p => p[0], p => p[1]);
            byte[] html = await Http.GetBytesAsync(address, token).ConfigureAwait(false) ?? throw new HttpRequestException("The list does not exist.", null, HttpStatusCode.NotFound);
            var pages = ParseList(Decode(html), address);
            if (pages.Count == 0) throw new HttpRequestException("The list has another form.");
            OutputFile.WriteAllText(file, string.Concat(pages.Select(p => $"{p.Key}\t{p.Value}\n")));
            return pages;
        }
        finally { ListGate.Release(); }
    }

    private static GameData? ReadCache(string file)
    {
        try { return JsonSerializer.Deserialize(File.ReadAllBytes(file), GameDataJson.Default.GameData); }
        catch (JsonException) { File.Delete(file); return null; }
    }

    private static string Text(HtmlNode node) => Spaces().Replace(WebUtility.HtmlDecode(node.InnerText), " ").Trim();

    private static string Paragraphs(HtmlNode? node)
    {
        if (node is null) return "";
        string html = LineBreak().Replace(Spaces().Replace(node.InnerHtml, " "), "\n");
        var lines = WebUtility.HtmlDecode(Tag().Replace(html, "")).Split('\n', StringSplitOptions.TrimEntries | StringSplitOptions.RemoveEmptyEntries);
        return string.Join("\n\n", lines);
    }

    [GeneratedRegex(@"[\s\u00A0]+")]
    private static partial Regex Spaces();

    [GeneratedRegex("<br\\s*/?>|</p>", RegexOptions.IgnoreCase)]
    private static partial Regex LineBreak();

    [GeneratedRegex("<[^>]+>")]
    private static partial Regex Tag();

    [GeneratedRegex("<tr.*?</tr>", RegexOptions.IgnoreCase | RegexOptions.Singleline)]
    private static partial Regex ListRow();

    [GeneratedRegex("href=\"([^\"]*games2?/[^\"]+\\.html)\"", RegexOptions.IgnoreCase)]
    private static partial Regex PageLink();

    [GeneratedRegex(@"\b[A-Z]{4}-\d{5}\b")]
    private static partial Regex ListedId();
}
