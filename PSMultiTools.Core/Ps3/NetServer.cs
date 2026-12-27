using System.Globalization;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.External;
using PSMultiTools.Core.Net;

namespace PSMultiTools.Core.Ps3;

/// <summary>What the server shares.</summary>
/// <param name="Folder">The shared folder.</param>
/// <param name="Port">TCP port.</param>
/// <param name="AllowedHost">Address of the only computer that may connect, or null for all.</param>
public sealed record NetServerOptions(string Folder, int Port = NetIsoClient.DefaultPort, string? AllowedHost = null);

/// <summary>Runs the bundled program ps3netsrv, which gives webMAN MOD access to folders of this computer.</summary>
public static class NetServer
{
    public static ExternalTool Tool => ExternalTool.Bundled("ps3netsrv/ps3netsrv");

    /// <summary>Program and arguments. Tests replace it, because the server listens on all network adapters.</summary>
    internal static Func<NetServerOptions, (ExternalTool Tool, string[] Arguments)> Command { get; set; } = UsualCommand;

    /// <summary>With the port behind the folder the server never builds an ISO file instead of sharing. It would do this with a folder that is a game.</summary>
    internal static (ExternalTool Tool, string[] Arguments) UsualCommand(NetServerOptions options)
        => (Tool, [options.Folder, options.Port.ToString(CultureInfo.InvariantCulture), .. options.AllowedHost is { } host ? (string[])[host] : []]);

    /// <summary>Runs the server until the operation is cancelled. Fails when it ends by itself.</summary>
    public static async Task RunAsync(NetServerOptions options, Operation operation)
    {
        Check(options);
        var (tool, arguments) = Command(options);
        operation.Begin(T($"Sharing {options.Folder}"));
        var run = await tool.RunAsync(arguments, operation).ConfigureAwait(false);
        string reason = run.Output.Split('\n').Select(l => l.Trim()).LastOrDefault(l => l.StartsWith("ERROR", StringComparison.OrdinalIgnoreCase)
            || l.StartsWith("Wrong", StringComparison.Ordinal)) ?? "";
        throw new UserException(Sentences(T($"ps3netsrv ended unexpectedly."), reason));
    }

    public static void Check(NetServerOptions options)
    {
        Command(options).Tool.Require();
        if (!Directory.Exists(options.Folder)) throw new UserException(T($"The folder {options.Folder} does not exist."));
        if (Path.GetFullPath(options.Folder) == "/") throw new UserException(T("ps3netsrv cannot share the root of the file system. Choose a folder below it."));
        if (options.Port is < 1024 or > 65535) throw new UserException(T("Enter a port from 1024 to 65535."));
        if (IsInUse(options.Port)) throw new UserException(T($"Port {options.Port} is in use. ps3netsrv may already be running, started by you or by another program."));
    }

    /// <summary>True when a program on this computer waits for connections on the port.</summary>
    public static bool IsInUse(int port) => TcpTable.IsListening(port);

    /// <summary>Addresses of the devices that are connected to the port.</summary>
    public static IReadOnlyList<string> Clients(int port) => TcpTable.ClientsOf(port);

    /// <summary>All IPv4 addresses of this computer.</summary>
    public static IReadOnlyList<string> LocalAddresses() => [.. Adapters().Select(a => a.Address.ToString()).Distinct()];

    /// <summary>The addresses that a console can reach: those in its own network, otherwise those of adapters with a router. Virtual adapters have none.</summary>
    /// <param name="console">Address of the console, or "" when it is not known.</param>
    public static IReadOnlyList<string> AddressesFor(string console) => Choose(Adapters(), IPAddress.TryParse(console, out var address) ? address : null);

    internal static IReadOnlyList<string> Choose(IReadOnlyList<LocalAddress> adapters, IPAddress? console)
    {
        var near = adapters.Where(a => console is { AddressFamily: AddressFamily.InterNetwork } && IsSameNetwork(a, console)).ToList();
        if (near.Count == 0) near = adapters.Where(a => a.HasRouter).ToList();
        if (near.Count == 0) near = [.. adapters];
        return [.. near.Select(a => a.Address.ToString()).Distinct()];
    }

    private static bool IsSameNetwork(LocalAddress adapter, IPAddress other)
    {
        byte[] own = adapter.Address.GetAddressBytes(), mask = adapter.Mask.GetAddressBytes(), remote = other.GetAddressBytes();
        return Enumerable.Range(0, 4).All(i => (own[i] & mask[i]) == (remote[i] & mask[i]));
    }

    private static List<LocalAddress> Adapters()
    {
        try
        {
            return [.. NetworkInterface.GetAllNetworkInterfaces()
                .Where(n => n.OperationalStatus == OperationalStatus.Up && n.NetworkInterfaceType is not (NetworkInterfaceType.Loopback or NetworkInterfaceType.Tunnel))
                .Select(n => n.GetIPProperties()).SelectMany(p => p.UnicastAddresses.Select(a => (p.GatewayAddresses, Unicast: a)))
                .Where(a => a.Unicast.Address.AddressFamily == AddressFamily.InterNetwork && !a.Unicast.Address.ToString().StartsWith("169.254.", StringComparison.Ordinal))
                .Select(a => new LocalAddress(a.Unicast.Address, a.Unicast.IPv4Mask, a.GatewayAddresses.Any(IsRouter)))];
        }
        catch (NetworkInformationException) { return []; }

        static bool IsRouter(GatewayIPAddressInformation gateway) => gateway.Address.AddressFamily == AddressFamily.InterNetwork && !gateway.Address.Equals(IPAddress.Any);
    }
}

/// <summary>An address of this computer.</summary>
internal sealed record LocalAddress(IPAddress Address, IPAddress Mask, bool HasRouter);
