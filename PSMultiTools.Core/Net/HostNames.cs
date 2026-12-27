using System.Net;

namespace PSMultiTools.Core.Net;

/// <summary>Checks addresses typed by the user.</summary>
public static class HostNames
{
    /// <summary>True for a full IPv4 address, an IPv6 address or a host name.</summary>
    public static bool IsValid(string host)
    {
        if (IPAddress.TryParse(host, out var address)) return address.AddressFamily != System.Net.Sockets.AddressFamily.InterNetwork || host.Count(c => c == '.') == 3;
        // "192.168.0" or "192.168.0.999" are typing errors, not host names.
        if (host.All(c => char.IsAsciiDigit(c) || c == '.')) return false;
        return Uri.CheckHostName(host) == UriHostNameType.Dns;
    }

    public static bool IsValidPort(int port) => port is > 0 and < 65536;
}
