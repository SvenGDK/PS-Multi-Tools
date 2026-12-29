using System.Buffers.Binary;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using PSMultiTools.Core.App;

namespace PSMultiTools.Core.Net;

/// <summary>An IPv4 network that this computer is part of.</summary>
/// <param name="Adapter">Name of the network adapter.</param>
/// <param name="Address">The own address.</param>
/// <param name="Prefix">Number of bits that all addresses of the network share.</param>
public sealed record LocalNetwork(string Adapter, IPAddress Address, int Prefix)
{
    private uint Mask => Prefix == 0 ? 0 : uint.MaxValue << (32 - Prefix);

    public IPAddress Broadcast => AddressOf(ValueOf(Address) | ~Mask);

    public bool Contains(IPAddress other) => other.AddressFamily == AddressFamily.InterNetwork && (ValueOf(other) & Mask) == (ValueOf(Address) & Mask);

    /// <summary>All addresses of other devices, the ones close to the own address first. Large networks are limited to the 1024 addresses around the own one.</summary>
    public IReadOnlyList<IPAddress> Hosts()
    {
        uint own = ValueOf(Address), rest = (1u << Math.Min(32 - Math.Min(Prefix, 30), 10)) - 1;
        long first = own & ~rest, last = own | rest;
        return [.. Enumerable.Range(1, (int)(last - first - 1)).Select(i => first + i).Where(a => a != own).OrderBy(a => Math.Abs(a - own)).Select(a => AddressOf((uint)a))];
    }

    /// <summary>The networks of all adapters that are connected.</summary>
    public static IReadOnlyList<LocalNetwork> All()
    {
        try
        {
            return [.. NetworkInterface.GetAllNetworkInterfaces().Where(n => n.OperationalStatus == OperationalStatus.Up && n.NetworkInterfaceType != NetworkInterfaceType.Loopback)
                .SelectMany(n => n.GetIPProperties().UnicastAddresses.Where(a => a.Address.AddressFamily == AddressFamily.InterNetwork).Select(a => new LocalNetwork(n.Name, a.Address, a.PrefixLength)))];
        }
        catch (NetworkInformationException ex) { AppLog.Error("The network adapters could not be read", ex); return []; }
    }

    /// <summary>The own address on the way to a console. Nothing is sent, the system only looks up its routes. Null when there is no way.</summary>
    public static string? AddressTowards(string host)
    {
        try
        {
            using var socket = new Socket(AddressFamily.InterNetwork, SocketType.Dgram, ProtocolType.Udp);
            socket.Connect(host.Trim(), 9);
            return ((IPEndPoint)socket.LocalEndPoint!).Address.ToString();
        }
        catch (Exception ex) when (ex is SocketException or ArgumentException) { return null; }
    }

    private static uint ValueOf(IPAddress address) => BinaryPrimitives.ReadUInt32BigEndian(address.GetAddressBytes());

    private static IPAddress AddressOf(uint value)
    {
        byte[] bytes = new byte[4];
        BinaryPrimitives.WriteUInt32BigEndian(bytes, value);
        return new IPAddress(bytes);
    }
}
