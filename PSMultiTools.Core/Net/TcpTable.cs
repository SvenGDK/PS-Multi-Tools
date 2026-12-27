using System.Net;
using System.Net.NetworkInformation;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.External;

namespace PSMultiTools.Core.Net;

/// <summary>The TCP connections of this computer.</summary>
internal static class TcpTable
{
    /// <summary>True when a program on this computer waits for connections on the port.</summary>
    public static bool IsListening(int port)
    {
        if (FreeBsd.IsHost) return ParseSockstat(RunSockstat("-l")).Any(c => c.Port == port);
        try { return IPGlobalProperties.GetIPGlobalProperties().GetActiveTcpListeners().Any(e => e.Port == port); }
        catch (NetworkInformationException) { return false; }
    }

    /// <summary>Addresses of the devices that are connected to a port of this computer.</summary>
    public static IReadOnlyList<string> ClientsOf(int port)
    {
        if (FreeBsd.IsHost) return [.. ParseSockstat(RunSockstat("-c")).Where(c => c.Port == port && c.Remote.Length > 0).Select(c => c.Remote).Distinct()];
        try
        {
            return [.. IPGlobalProperties.GetIPGlobalProperties().GetActiveTcpConnections().Where(c => c.State == TcpState.Established && c.LocalEndPoint.Port == port)
                .Select(c => (c.RemoteEndPoint.Address.IsIPv4MappedToIPv6 ? c.RemoteEndPoint.Address.MapToIPv4() : c.RemoteEndPoint.Address).ToString()).Distinct()];
        }
        catch (NetworkInformationException) { return []; }
    }

    /// <summary>
    /// Reads the lines of sockstat. The last two columns are the own and the other address, for example "*:38008 *:*". Names of programs
    /// can contain spaces, so the columns are counted from the end.
    /// </summary>
    internal static IReadOnlyList<(int Port, string Remote)> ParseSockstat(string output)
    {
        var connections = new List<(int, string)>();
        foreach (string line in output.Split('\n'))
        {
            string[] columns = line.Split(' ', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);
            if (columns.Length < 7 || !int.TryParse(columns[^2].AsSpan(columns[^2].LastIndexOf(':') + 1), out int port)) continue;
            string remote = columns[^1].LastIndexOf(':') is > 0 and var colon ? columns[^1][..colon] : "";
            connections.Add((port, IPAddress.TryParse(remote, out var address) ? address.ToString() : ""));
        }
        return connections;
    }

    /// <summary>The Linux layer of FreeBSD has no /proc/net/tcp, but this program belongs to every FreeBSD.</summary>
    private static string RunSockstat(string kind)
    {
        try { return ExternalTool.At("/usr/bin/sockstat").RunAsync(["-4", "-6", kind, "-P", "tcp"], Operation.None, new ToolRunOptions { LogOutput = false }).GetAwaiter().GetResult().Output; }
        catch (UserException ex) { AppLog.Error("The network connections could not be read", ex); return ""; }
    }
}
