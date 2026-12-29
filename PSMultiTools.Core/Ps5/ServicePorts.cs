using PSMultiTools.Core.Net;

namespace PSMultiTools.Core.Ps5;

/// <summary>A network service of a PS5 and its usual port.</summary>
public sealed record ConsoleService(int Port, string Name, string Provider)
{
    public string Name { get => T(field); init; } = Name;

    public string Provider { get => T(field); init; } = Provider;
}

/// <summary>The services that homebrew on a PS5 offers.</summary>
public static class ServicePorts
{
    public static IReadOnlyList<ConsoleService> All { get; } =
    [
        new(9020, Mark("ELF loader"), Mark("The exploit itself")),
        new(9021, Mark("ELF loader"), "elfldr, etaHEN"),
        new(1337, Mark("FTP server"), "etaHEN, FTPS5"),
        new(2121, Mark("FTP server"), "ftpsrv"),
        new(3232, Mark("Kernel log"), "klogsrv"),
        new(9081, Mark("Kernel log"), "etaHEN"),
        new(8000, Mark("Discord RPC"), "etaHEN"),
        new(9090, Mark("PKG installer"), Mark("etaHEN (Direct Package Installer V1)")),
        new(12800, Mark("PKG installer"), Mark("etaHEN (Direct Package Installer V2)")),
        new(8080, Mark("Web server"), "websrv"),
        new(8084, Mark("Payload manager"), "Payload Manager (PLK)"),
        new(2323, Mark("Shell server"), "shsrv"),
        new(50000, Mark("Lapse loader"), "Y2JB"),
    ];

    /// <summary>Checks one port.</summary>
    public static Task<bool> CheckAsync(string host, int port, CancellationToken token) => PayloadSender.IsOpenAsync(host, port, TimeSpan.FromSeconds(2), token);
}
