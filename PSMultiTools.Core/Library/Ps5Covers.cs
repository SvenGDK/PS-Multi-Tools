using System.Collections.Concurrent;
using HtmlAgilityPack;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Net;

namespace PSMultiTools.Core.Library;

/// <summary>Finds icons of PS5 titles on prosperopatches.com, for backups and packages without an own icon.</summary>
public static class Ps5Covers
{
    private const string Site = "https://prosperopatches.com/";
    private static readonly ConcurrentDictionary<string, Task<string?>> Known = new(StringComparer.OrdinalIgnoreCase);
    private static readonly SemaphoreSlim Slots = new(2);

    /// <summary>The icon of a title, null when the site does not know it or cannot be reached.</summary>
    public static async Task<byte[]?> GetAsync(string titleId, CancellationToken token)
    {
        if (Ps5.JsonRules.TitleId(titleId) is not null || !titleId.StartsWith("PPSA", StringComparison.Ordinal)) return null;
        // Several entries can belong to one title. The page is read once per title.
        string? address = await Known.GetOrAdd(titleId, FindAsync).WaitAsync(token).ConfigureAwait(false);
        return address is null ? null : Ps5Pictures.Icon(await CoverCache.GetAsync([address], token).ConfigureAwait(false));
    }

    /// <summary>The address of the icon stands in the head of the page: &lt;meta name="twitter:image" content="..."&gt;.</summary>
    internal static string? ReadIconAddress(string page)
    {
        var document = new HtmlDocument();
        document.LoadHtml(page);
        string? address = document.DocumentNode.SelectSingleNode("//meta[@name='twitter:image' or @property='og:image']")?.GetAttributeValue("content", "");
        return Uri.TryCreate(address, UriKind.Absolute, out var uri) && uri.Scheme == Uri.UriSchemeHttps && uri.AbsolutePath.Contains("icon0", StringComparison.Ordinal) ? uri.AbsoluteUri : null;
    }

    private static async Task<string?> FindAsync(string titleId)
    {
        await Slots.WaitAsync().ConfigureAwait(false);
        try { return await Http.GetTextAsync(Site + titleId).ConfigureAwait(false) is { } page ? ReadIconAddress(page) : null; }
        catch (Exception ex) when (ex is HttpRequestException or IOException or OperationCanceledException or UserException)
        {
            AppLog.Info($"No icon for {titleId}: {ex.Message}");
            return null;
        }
        finally { Slots.Release(); }
    }
}
