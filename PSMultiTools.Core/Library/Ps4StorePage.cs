using System.Globalization;
using System.Net;
using System.Text.Json;
using System.Text.RegularExpressions;
using HtmlAgilityPack;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Net;

namespace PSMultiTools.Core.Library;

/// <summary>A country page of the PlayStation Store.</summary>
public sealed record Ps4Store(string Name, string Locale)
{
    public string Name { get => T(field); init; } = Name;

    public override string ToString() => Name;
}

/// <summary>What the PlayStation Store shows about a product.</summary>
public sealed record Ps4StoreEntry
{
    public required string Name { get; init; }
    public required string Address { get; init; }
    public string Description { get; init; } = "";

    /// <summary>For example "Full Game", "Demo" or "Add-On".</summary>
    public string Category { get; init; } = "";

    public string Sku { get; init; } = "";
    public string Price { get; init; } = "";
    public string? PictureUrl { get; init; }
    public string Platforms { get; init; } = "";
    public string Released { get; init; } = "";
    public string Publisher { get; init; } = "";
    public string Genres { get; init; } = "";
    public string Languages { get; init; } = "";
}

/// <summary>Reads the product page of a content ID. The store sends the data inside of the page, so no browser is needed.</summary>
public static partial class Ps4StorePage
{
    private const string Root = "https://store.playstation.com/";

    /// <summary>Products are only found in the stores of their region.</summary>
    public static IReadOnlyList<Ps4Store> Stores { get; } =
    [
        new(Mark("United States"), "en-us"), new(Mark("United Kingdom"), "en-gb"), new(Mark("Germany"), "de-de"), new(Mark("France"), "fr-fr"), new(Mark("Spain"), "es-es"), new(Mark("Italy"), "it-it"),
        new(Mark("Japan"), "ja-jp"), new(Mark("Hong Kong"), "en-hk"), new(Mark("Korea"), "ko-kr"),
    ];

    /// <summary>The store where a product with this content ID is sold.</summary>
    public static Ps4Store StoreFor(string contentId) => Of(TitleTexts.ContentIdRegion(contentId.ToUpperInvariant()) switch
    {
        "Europe" => "en-gb",
        "Japan" => "ja-jp",
        "Asia" => "en-hk",
        "Korea" => "ko-kr",
        _ => "en-us",
    });

    /// <summary>True for texts such as UP0000-CUSA00000_00-0000000000000000.</summary>
    public static bool IsContentId(string text) => ContentId().IsMatch(text);

    public static string AddressOf(string contentId, Ps4Store store) => $"{Root}{store.Locale}/product/{contentId}";

    /// <summary>Loads the entry, or returns null when this store does not know the product.</summary>
    public static async Task<Ps4StoreEntry?> LoadAsync(string contentId, Ps4Store store, CancellationToken token)
    {
        string address = AddressOf(contentId, store);
        return await Http.GetTextAsync(address, token).ConfigureAwait(false) is { } page ? Parse(page, address) : null;
    }

    /// <summary>The cover in a size that fits the page. The store keeps pictures with up to 4 MB.</summary>
    public static Task<byte[]?> LoadPictureAsync(string url, CancellationToken token) => Http.GetBytesAsync(url + (url.Contains('?', StringComparison.Ordinal) ? "" : "?w=512"), token);

    internal static Ps4StoreEntry? Parse(string html, string address)
    {
        var page = new HtmlDocument();
        page.LoadHtml(html);
        if (page.GetElementbyId("mfe-jsonld-tags")?.InnerText is not { Length: > 0 } text) return null;
        try
        {
            using var json = JsonDocument.Parse(text);
            var product = json.RootElement;
            string name = Text(product, "name");
            // The page for unknown products has the same element without a name.
            if (name.Length == 0) return null;
            string info(string key) => WebUtility.HtmlDecode(Find(page, $"gameInfo#releaseInformation#{key}-value")?.InnerText ?? "").Trim();
            return new Ps4StoreEntry
            {
                Name = name, Address = address, Description = Paragraphs(Find(page, "mfe-game-overview#description")) is { Length: > 0 } description ? description : Text(product, "description").Trim(),
                Category = Text(product, "category"), Sku = Text(product, "sku"), PictureUrl = Text(product, "image") is { } url && url.StartsWith("https://", StringComparison.Ordinal) ? url : null, Price = PriceOf(product),
                Platforms = info("platform"), Released = info("releaseDate"), Publisher = info("publisher"), Genres = info("genre"), Languages = info("subtitles") is { Length: > 0 } subtitles ? subtitles : info("voice"),
            };
        }
        catch (JsonException ex) { throw new UserException(T("The PlayStation Store has changed its pages. The data cannot be read anymore. Open the page in the browser instead."), ex); }
    }

    private static Ps4Store Of(string locale) => Stores.First(s => s.Locale == locale);

    private static string Text(JsonElement element, string name) => element.ValueKind == JsonValueKind.Object && element.TryGetProperty(name, out var value) && value.ValueKind == JsonValueKind.String ? WebUtility.HtmlDecode(value.GetString()!).Trim() : "";

    private static string PriceOf(JsonElement product)
    {
        if (!product.TryGetProperty("offers", out var offer) || offer.ValueKind != JsonValueKind.Object || !offer.TryGetProperty("price", out var price) || price.ValueKind != JsonValueKind.Number) return "";
        decimal value = price.GetDecimal();
        return value == 0 ? T("Free", "price") : $"{value.ToString("0.00", CultureInfo.CurrentCulture)} {Text(offer, "priceCurrency")}".Trim();
    }

    private static HtmlNode? Find(HtmlDocument page, string name) => page.DocumentNode.SelectSingleNode($"//*[@data-qa='{name}']");

    /// <summary>Text with the line breaks of the page. More than one empty line in a row is removed.</summary>
    private static string Paragraphs(HtmlNode? node)
    {
        if (node is null) return "";
        string text = WebUtility.HtmlDecode(Tags().Replace(Breaks().Replace(node.InnerHtml, "\n"), ""));
        return EmptyLines().Replace(string.Join('\n', text.Split('\n').Select(l => l.Trim())), "\n\n").Trim();
    }

    [GeneratedRegex(@"^[A-Z]{2}\d{4}-[A-Z]{4}\d{5}_\d{2}-[A-Z0-9]{16}$")]
    private static partial Regex ContentId();

    [GeneratedRegex(@"<br\s*/?>|</p>|</li>", RegexOptions.IgnoreCase)]
    private static partial Regex Breaks();

    [GeneratedRegex("<[^>]+>")]
    private static partial Regex Tags();

    [GeneratedRegex(@"\n{3,}")]
    private static partial Regex EmptyLines();
}
