using System.Net;
using System.Net.Http.Headers;
using System.Text.Json;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Net;

/// <summary>Shared HTTP clients. One for the internet, one for consoles in the home network.</summary>
public static class Http
{
    /// <summary>For web pages and downloads. Certificates are always checked.</summary>
    public static HttpClient Web { get; } = CreateWeb();

    /// <summary>For services on a console: no proxy, short connect time.</summary>
    public static HttpClient Console { get; } = new(new SocketsHttpHandler { ConnectTimeout = TimeSpan.FromSeconds(4), UseProxy = false }) { Timeout = TimeSpan.FromSeconds(30) };

    /// <summary>Text of a page, or null when it does not exist.</summary>
    public static async Task<string?> GetTextAsync(string url, CancellationToken token = default)
    {
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(token);
        timeout.CancelAfter(TimeSpan.FromSeconds(25));
        using var response = await Web.GetAsync(url, timeout.Token).ConfigureAwait(false);
        if (response.StatusCode == HttpStatusCode.NotFound) return null;
        response.EnsureSuccessStatusCode();
        return await response.Content.ReadAsStringAsync(timeout.Token).ConfigureAwait(false);
    }

    /// <summary>A small file such as a cover, or null when it does not exist.</summary>
    public static async Task<byte[]?> GetBytesAsync(string url, CancellationToken token = default, int maxSize = 32 << 20)
    {
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(token);
        timeout.CancelAfter(TimeSpan.FromSeconds(40));
        using var response = await Web.GetAsync(url, HttpCompletionOption.ResponseHeadersRead, timeout.Token).ConfigureAwait(false);
        if (response.StatusCode == HttpStatusCode.NotFound) return null;
        response.EnsureSuccessStatusCode();
        if (response.Content.Headers.ContentLength > maxSize) throw new UserException(T($"The file at {url} is too large."));
        return await response.Content.ReadAsByteArrayAsync(timeout.Token).ConfigureAwait(false);
    }

    public static async Task<JsonDocument> GetJsonAsync(string url, CancellationToken token = default)
        => JsonDocument.Parse(await GetTextAsync(url, token).ConfigureAwait(false) ?? throw new UserException(T($"Nothing found at {url}.")));

    private static HttpClient CreateWeb()
    {
        var handler = new SocketsHttpHandler
        {
            AutomaticDecompression = DecompressionMethods.All,
            PooledConnectionLifetime = TimeSpan.FromMinutes(5),
            ConnectTimeout = TimeSpan.FromSeconds(15),
            MaxAutomaticRedirections = 10,
        };
        var client = new HttpClient(handler) { Timeout = Timeout.InfiniteTimeSpan };
        client.DefaultRequestHeaders.UserAgent.Add(new ProductInfoHeaderValue("PSMultiTools", AppInfo.VersionText));
        return client;
    }
}
