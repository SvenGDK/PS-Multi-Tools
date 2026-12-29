using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Net;

namespace PSMultiTools.Core.Install;

/// <summary>Finds out which installers run on a console.</summary>
public static class InstallerFinder
{
    /// <summary>Port of the ELF loader on the PS5, which can start the receiver.</summary>
    public const int LoaderPort = 9021;

    private static readonly TimeSpan ConnectTime = TimeSpan.FromSeconds(2.5);
    private static readonly TimeSpan AnswerTime = TimeSpan.FromSeconds(4);

    /// <summary>
    /// All installers that answer, the most convenient one first. GoldHEN is never in the list: its BinLoader ends after every connection,
    /// so a test would break what it tests. It is the way to try when a PS4 has no other installer.
    /// </summary>
    public static async Task<IReadOnlyList<FoundInstaller>> FindAsync(string host, ConsoleId console, CancellationToken token)
    {
        Task<FoundInstaller?>[] checks = console == ConsoleId.PS4
            ? [WebServiceAsync(host, InstallerKind.RemoteInstaller.Port, token), WebServiceAsync(host, RemoteInstaller.SecondPort, token)]
            : [WebServiceAsync(host, InstallerKind.EtaHen2.Port, token), PortAsync(InstallerKind.EtaHen1), PortAsync(InstallerKind.EzRemote)];
        return [.. (await Task.WhenAll(checks).ConfigureAwait(false)).OfType<FoundInstaller>().Where(f => f.Kind.Console == console)];

        async Task<FoundInstaller?> PortAsync(InstallerKind kind) => await PayloadSender.IsOpenAsync(host, kind.Port, ConnectTime, token).ConfigureAwait(false) ? new FoundInstaller(kind) : null;
    }

    /// <summary>Three installers use the same port. Their answers to a harmless request tell them apart.</summary>
    public static async Task<FoundInstaller?> WebServiceAsync(string host, int port, CancellationToken token)
    {
        if (await GetAsync(host, port, "/api", token).ConfigureAwait(false) is not { } answer) return null;
        if (ConsoleRequest.ReadObject(answer) is { } values && values.Text("status") == "fail")
            return new FoundInstaller(values.Text("error").Contains("POST /api/install", StringComparison.Ordinal) ? InstallerKind.Receiver : InstallerKind.RemoteInstaller, port);
        string page = answer.Contains("etaHEN", StringComparison.Ordinal) ? answer : await GetAsync(host, port, "/", token).ConfigureAwait(false) ?? "";
        return page.Contains("etaHEN", StringComparison.OrdinalIgnoreCase) || page.Contains("DPIv2", StringComparison.OrdinalIgnoreCase) ? new FoundInstaller(InstallerKind.EtaHen2, port) : null;
    }

    private static async Task<string?> GetAsync(string host, int port, string path, CancellationToken token)
    {
        if (!await PayloadSender.IsOpenAsync(host, port, ConnectTime, token).ConfigureAwait(false)) return null;
        try { return await ConsoleRequest.SendAsync(HttpMethod.Get, host, port, path, null, AnswerTime, token).ConfigureAwait(false); }
        catch (Exception ex) when (ex is TimeoutException or HttpRequestException) { return null; }
    }
}
