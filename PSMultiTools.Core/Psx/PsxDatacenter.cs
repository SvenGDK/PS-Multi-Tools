using System.Text.RegularExpressions;
using HtmlAgilityPack;
using PSMultiTools.Core.Net;

namespace PSMultiTools.Core.Psx;

/// <summary>Facts about a game from psxdatacenter.com.</summary>
public sealed record GameFacts
{
    public string Title { get; init; } = "";
    public string TitleId { get; init; } = "";

    /// <summary>"E", "U" or "J".</summary>
    public string Area { get; init; } = "";
    public string Genre { get; init; } = "";
    public string Developer { get; init; } = "";
    public string Publisher { get; init; } = "";
    public string ReleaseDate { get; init; } = "";

    /// <summary>Addresses of pictures, empty when the page has none.</summary>
    public string CoverUrl { get; init; } = "";
    public string BackgroundUrl { get; init; } = "";
    public IReadOnlyList<string> ScreenshotUrls { get; init; } = [];

    /// <summary>Home page of the publisher, or empty when it is not known.</summary>
    public string Website => Publishers.FirstOrDefault(p => Publisher.Contains(p.Name, StringComparison.OrdinalIgnoreCase)).Url ?? "";

    private static readonly (string Name, string Url)[] Publishers =
    [
        ("2K", "https://2k.com/"),
        ("Activision", "https://www.activision.com/"),
        ("Bandai", "http://www.bandai.com/"),
        ("Capcom", "http://www.capcom.com/"),
        ("Electronic Arts", "http://ea.com/"),
        ("EA Sports", "https://www.easports.com/"),
        ("Konami", "https://www.konami.com/"),
        ("Rockstar Games", "https://www.rockstargames.com/"),
        ("Sega", "http://sega.com/"),
        ("Sony Computer Entertainment", "https://www.sie.com/en/index.html"),
        ("THQ", "https://www.thqnordic.com/"),
        ("Ubisoft", "https://www.ubisoft.com/"),
    ];
}

/// <summary>Reads the pages of psxdatacenter.com. PS1 and PS2 games use the same tables.</summary>
public static partial class PsxDatacenter
{
    private const string Site = "https://psxdatacenter.com/";

    /// <summary>
    /// Address of a game. PS1 pages are sorted into folders by region and first letter of the title, PS2 pages are not.
    /// </summary>
    public static string PageOf(string titleId, string title, bool isPs2)
    {
        if (isPs2) return $"{Site}psx2/games2/{titleId}.html";
        string region = titleId.Length < 3 ? "" : titleId[2] switch { 'E' => "P", 'U' => "U", _ => "J" };
        char first = title.FirstOrDefault(char.IsAsciiLetterOrDigit);
        string folder = char.IsAsciiLetter(first) ? char.ToUpperInvariant(first).ToString() : "0-9";
        return $"{Site}games/{region}/{folder}/{titleId}.html";
    }

    /// <summary>Loads the facts of a game, or null when the site does not know it.</summary>
    public static async Task<GameFacts?> LoadAsync(string titleId, string title, bool isPs2, CancellationToken token)
    {
        string address = PageOf(titleId, title, isPs2);
        string? page = await Http.GetTextAsync(address, token).ConfigureAwait(false);
        if (page is null && !isPs2)
        {
            // The site can sort a game under another letter, for example without "The". The list of the region has the right address.
            string list = $"{Site}{(titleId.Length < 3 ? "" : titleId[2] switch { 'E' => "p", 'U' => "u", _ => "j" })}list.html";
            string? found = FindLink(await Http.GetTextAsync(list, token).ConfigureAwait(false) ?? "", titleId);
            if (found is null) return null;
            address = Site + found;
            page = await Http.GetTextAsync(address, token).ConfigureAwait(false);
        }
        return page is null ? null : Parse(page, new Uri(address));
    }

    /// <summary>The link "games/U/M/SLUS-00594.html" in a list of all games.</summary>
    internal static string? FindLink(string list, string titleId)
    {
        int end = list.IndexOf($"/{titleId}.html\"", StringComparison.OrdinalIgnoreCase);
        int start = end < 0 ? -1 : list.LastIndexOf('"', end);
        return start < 0 || !list.AsSpan(start + 1).StartsWith("games/", StringComparison.Ordinal) ? null : list[(start + 1)..(end + titleId.Length + 6)];
    }

    /// <summary>
    /// The facts are in "table4": one line for each, the value in the second cell. The lines are found by their label, so an additional
    /// line does not move the others. Cover and screenshots are in "table2" and "table22".
    /// </summary>
    internal static GameFacts Parse(string html, Uri address)
    {
        var document = new HtmlDocument();
        document.LoadHtml(html);
        var rows = new List<(string Label, string Value)>();
        foreach (var row in document.GetElementbyId("table4")?.SelectNodes(".//tr") ?? Enumerable.Empty<HtmlNode>())
            if (row.SelectNodes("./td|./th") is { Count: >= 2 } cells) rows.Add((Text(cells[0]).ToUpperInvariant(), Text(cells[1])));
        string Value(string label) => rows.FirstOrDefault(r => r.Label.StartsWith(label, StringComparison.Ordinal)).Value ?? "";

        string official = Value("OFFICIAL TITLE");
        var pictures = Images(document, "table22");
        // The cover is in the third line of the table. Smaller pictures such as flags come before it.
        var covers = Images(document, "table2");
        return new GameFacts
        {
            Title = official.Length > 0 ? official : Value("COMMON TITLE"),
            TitleId = SerialNumber().Match(Value("SERIAL NUMBER")) is { Success: true } id ? id.Value : "",
            Area = Value("REGION") switch { var r when r.Contains("PAL", StringComparison.OrdinalIgnoreCase) => "E", var r when r.Contains("NTSC-U", StringComparison.OrdinalIgnoreCase) => "U", var r when r.Contains("NTSC-J", StringComparison.OrdinalIgnoreCase) => "J", _ => "" },
            Genre = Value("GENRE"),
            Developer = Name(Value("DEVELOPER")),
            Publisher = Name(Value("PUBLISHER")),
            ReleaseDate = Value("DATE RELEASED"),
            CoverUrl = covers.FirstOrDefault(u => u.Contains("/covers", StringComparison.OrdinalIgnoreCase)) ?? "",
            BackgroundUrl = pictures.ElementAtOrDefault(0) ?? "",
            ScreenshotUrls = [.. pictures.Skip(1).Take(2)],
        };

        // The site ends names with a full stop.
        static string Name(string value) => value.EndsWith('.') ? value[..^1] : value;

        List<string> Images(HtmlDocument page, string id) => [.. (page.GetElementbyId(id)?.SelectNodes(".//img[@src]") ?? Enumerable.Empty<HtmlNode>())
            .Select(i => Uri.TryCreate(address, HtmlEntity.DeEntitize(i.GetAttributeValue("src", "")), out var url) && url.Scheme is "http" or "https" ? url.AbsoluteUri : "").Where(u => u.Length > 0)];
    }

    private static string Text(HtmlNode node) => Spaces().Replace(HtmlEntity.DeEntitize(node.InnerText).Replace('\u00A0', ' '), " ").Trim();

    [GeneratedRegex(@"\s+")]
    private static partial Regex Spaces();

    [GeneratedRegex(@"[A-Z]{4}-\d{5}")]
    private static partial Regex SerialNumber();
}
