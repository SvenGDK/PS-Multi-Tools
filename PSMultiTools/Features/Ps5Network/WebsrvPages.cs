using PSMultiTools.Core.Net;
using PSMultiTools.Services;

namespace PSMultiTools.Features.Ps5Network;

/// <summary>Opens the web pages of the payload websrv.</summary>
internal static class WebsrvPages
{
    public const int Port = 8080;

    /// <summary>Opens a page in the browser when websrv answers. Returns an error text otherwise.</summary>
    public static async Task<string?> OpenAsync(string host, string path)
    {
        if (!await PayloadSender.IsOpenAsync(host, Port, TimeSpan.FromSeconds(4), CancellationToken.None)) return T($"websrv does not answer at {host}:{Port}. Send the websrv payload to the PS5 first.");
        SystemOpen.Url($"http://{host}:{Port}{path}");
        return null;
    }
}
