using PSMultiTools.Core.Downloads;
using PSMultiTools.Core.Ps5;

namespace PSMultiTools.Features.Ps5Network;

/// <summary>Checks for values that several pages ask for. They return an error text or null.</summary>
internal static class Checks
{
    public static string? WebAddress(string text) => Uri.TryCreate(text, UriKind.Absolute, out var uri) && uri.Scheme is "http" or "https" ? null : T("Enter an address that starts with http:// or https://.");

    public static string? TitleId(string text) => UpdateBlocker.IsTitleId(text.ToUpperInvariant()) ? null : T("A title ID has four letters and five digits, for example PPSA01650.");
}

/// <summary>The download server of the project. Its address is not part of the source code, so it can be missing.</summary>
internal static class DownloadServer
{
    public static string? Address
    {
        get
        {
            string? own = AppHost.Settings.Values.GetValueOrDefault(DownloadCatalog.MirrorKey);
            return (string.IsNullOrEmpty(own) ? DownloadCatalog.MirrorAddress : own)?.TrimEnd('/');
        }
    }
}
