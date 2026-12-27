using System.Text.RegularExpressions;
using HtmlAgilityPack;
using PSMultiTools.Core.Net;

namespace PSMultiTools.Core.Ps5;

/// <summary>What the update site tells about a title.</summary>
public sealed record UpdateTitle(string TitleId, string Name, string ContentId, string Publisher, string Region, string? CoverUrl);

/// <summary>
/// The public title pages of prosperopatches.com. The list of updates and the downloads are protected against programs, so the user opens them
/// in the page itself. Only the data at the top of the page is read here.
/// </summary>
public static partial class UpdateSite
{
    public const string Address = "https://prosperopatches.com/";

    /// <summary>Hides the parts of the page that take away space: its menu, footer, share buttons.</summary>
    public const string LayoutScript = """
        (function () {
          var style = document.createElement('style');
          style.textContent = 'header.navbar, footer.bd-footer, .share-icon, .skippy { display: none !important; }';
          document.head.appendChild(style);
        })();
        """;

    public static Uri PageOf(string titleId) => new(Address + titleId);

    /// <summary>True for addresses of package files.</summary>
    public static bool IsPackage(Uri address) => address.Scheme is "http" or "https" && address.AbsolutePath.EndsWith(".pkg", StringComparison.OrdinalIgnoreCase);

    /// <summary>Data of a title, or null when the site does not know it.</summary>
    public static async Task<UpdateTitle?> FindAsync(string titleId, CancellationToken token)
        => await Http.GetTextAsync(PageOf(titleId).AbsoluteUri, token).ConfigureAwait(false) is { } html ? Parse(html, titleId) : null;

    /// <summary>Reads the name, the cover and the list "Title ID", "Content ID" ... at the side of the page.</summary>
    internal static UpdateTitle? Parse(string html, string titleId)
    {
        var document = new HtmlDocument();
        document.LoadHtml(html);
        var values = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        foreach (var item in document.DocumentNode.SelectNodes("//li[contains(@class, 'bd-links-group')]") ?? Enumerable.Empty<HtmlNode>())
        {
            var heading = item.SelectSingleNode("./strong");
            if (heading is null) continue;
            // The heading can contain a link such as "View" behind its text.
            string key = Clean(string.Concat(heading.ChildNodes.Where(n => n.NodeType == HtmlNodeType.Text).Select(n => n.InnerText)));
            string value = Clean(string.Concat(item.ChildNodes.Where(n => n != heading).Select(n => n.InnerText)));
            if (key.Length > 0) values.TryAdd(key, value);
        }
        string name = Clean(document.DocumentNode.SelectSingleNode("//h1[contains(@class, 'bd-title')]")?.InnerText ?? "");
        if (name.Length == 0 && !values.ContainsKey("Title ID")) return null;
        string? cover = document.DocumentNode.SelectSingleNode("//meta[@name='twitter:image']")?.GetAttributeValue("content", "");
        return new UpdateTitle(values.GetValueOrDefault("Title ID") is { Length: > 0 } id ? id : titleId, name, values.GetValueOrDefault("Content ID") ?? "", values.GetValueOrDefault("Publisher") ?? "",
            values.GetValueOrDefault("Region") ?? "", Uri.TryCreate(cover, UriKind.Absolute, out var uri) && uri.Scheme == "https" ? cover : null);
    }

    private static string Clean(string text) => Spaces().Replace(HtmlEntity.DeEntitize(text), " ").Trim();

    [GeneratedRegex(@"\s+")]
    private static partial Regex Spaces();
}
