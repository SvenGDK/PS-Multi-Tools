using System.Buffers.Binary;
using System.Net.Sockets;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Mobile.Apple;

/// <summary>An iPhone or iPad as the service for USB devices knows it.</summary>
/// <param name="Id">Number of the connection. It changes when the user plugs the device in again.</param>
/// <param name="Udid">Identifier of the device.</param>
/// <param name="IsWireless">True for a device in the same Wi-Fi.</param>
public sealed record HubDevice(int Id, string Udid, bool IsWireless);

/// <summary>
/// The service that connects programs with iPhones and iPads. macOS has it, Windows gets it with the app "Apple Devices" or iTunes, Linux with the package usbmuxd.
/// Each object is one connection to the service. After <see cref="ConnectAsync"/> it is a direct line to the device.
/// </summary>
public sealed class DeviceHub : IDisposable
{
    private const string SocketPath = "/var/run/usbmuxd";
    private const int WindowsPort = 27015;
    private const int MaxMessage = 32 << 20;
    private readonly Socket socket;
    private readonly NetworkStream stream;
    private int tag;

    private DeviceHub(Socket socket) => (this.socket, stream) = (socket, new NetworkStream(socket, ownsSocket: true));

    /// <summary>Opens another place than the usual one, for tests.</summary>
    internal static Func<CancellationToken, Task<Socket>>? OpenForTest { get; set; }

    /// <summary>Connects to the service. Null when it does not run on this computer.</summary>
    public static async Task<DeviceHub?> OpenAsync(CancellationToken token)
    {
        if (OpenForTest is { } open) return new DeviceHub(await open(token).ConfigureAwait(false));
        var socket = OperatingSystem.IsWindows() ? new Socket(AddressFamily.InterNetwork, SocketType.Stream, ProtocolType.Tcp) : new Socket(AddressFamily.Unix, SocketType.Stream, ProtocolType.Unspecified);
        try
        {
            if (OperatingSystem.IsWindows()) await socket.ConnectAsync(System.Net.IPAddress.Loopback, WindowsPort, token).ConfigureAwait(false);
            else await socket.ConnectAsync(new UnixDomainSocketEndPoint(SocketPath), token).ConfigureAwait(false);
            return new DeviceHub(socket);
        }
        catch (SocketException) { socket.Dispose(); return null; }
        catch { socket.Dispose(); throw; }
    }

    private static async Task<DeviceHub> RequireAsync(CancellationToken token) => await OpenAsync(token).ConfigureAwait(false) ?? throw new UserException(T("The service for iPhone and iPad is not running on this computer."));

    /// <summary>All devices that are connected at the moment, the ones on a cable first. Null when the service does not run.</summary>
    public static async Task<IReadOnlyList<HubDevice>?> ListAsync(CancellationToken token)
    {
        using var hub = await OpenAsync(token).ConfigureAwait(false);
        if (hub is null) return null;
        var answer = await hub.AskAsync("ListDevices", [], token).ConfigureAwait(false);
        var devices = answer.List("DeviceList").OfType<PlistDictionary>().Select(d => d.Dictionary("Properties")).OfType<PlistDictionary>()
            .Select(p => new HubDevice((int)(p.Number("DeviceID") ?? 0), p.Text("SerialNumber") ?? "", p.Text("ConnectionType") == "Network"));
        // A device on a cable is often in the Wi-Fi, too.
        return [.. devices.Where(d => d.Udid.Length > 0).OrderBy(d => d.IsWireless).DistinctBy(d => d.Udid)];
    }

    /// <summary>Opens a connection to a port of the device.</summary>
    public static async Task<Stream> ConnectAsync(HubDevice device, int port, CancellationToken token)
    {
        var hub = await RequireAsync(token).ConfigureAwait(false);
        try
        {
            var answer = await hub.AskAsync("Connect", new() { ["DeviceID"] = device.Id, ["PortNumber"] = (int)BinaryPrimitives.ReverseEndianness((ushort)port) }, token).ConfigureAwait(false);
            if (answer.Number("Number") is not 0) throw new UserException(T("The device does not answer. Unlock it and connect the cable again."));
            return hub.stream;
        }
        catch { hub.Dispose(); throw; }
    }

    /// <summary>What this computer and the device have agreed on when the user tapped "Trust". Null when that has not happened yet.</summary>
    public static async Task<PlistDictionary?> ReadPairingAsync(string udid, CancellationToken token)
    {
        using var hub = await RequireAsync(token).ConfigureAwait(false);
        var answer = await hub.AskAsync("ReadPairRecord", new() { ["PairRecordID"] = udid }, token).ConfigureAwait(false);
        return answer.Data("PairRecordData") is { } data ? PropertyList.ReadDictionary(data) : null;
    }

    public static async Task SavePairingAsync(HubDevice device, PlistDictionary record, CancellationToken token)
    {
        using var hub = await RequireAsync(token).ConfigureAwait(false);
        await hub.AskAsync("SavePairRecord", new() { ["PairRecordID"] = device.Udid, ["PairRecordData"] = PropertyList.Write(record), ["DeviceID"] = device.Id }, token).ConfigureAwait(false);
    }

    /// <summary>The identifier of this computer for all devices.</summary>
    public static async Task<string> ReadComputerIdAsync(CancellationToken token)
    {
        using var hub = await RequireAsync(token).ConfigureAwait(false);
        return (await hub.AskAsync("ReadBUID", [], token).ConfigureAwait(false)).Text("BUID") ?? Guid.NewGuid().ToString().ToUpperInvariant();
    }

    private async Task<PlistDictionary> AskAsync(string type, PlistDictionary message, CancellationToken token)
    {
        const int HeaderSize = 16, Version = 1, PlistMessage = 8;
        message["MessageType"] = type;
        message["ClientVersionString"] = message["ProgName"] = "PS Multi Tools";
        message["kLibUSBMuxVersion"] = 3;
        byte[] body = PropertyList.Write(message), packet = new byte[HeaderSize + body.Length];
        BinaryPrimitives.WriteInt32LittleEndian(packet, packet.Length);
        BinaryPrimitives.WriteInt32LittleEndian(packet.AsSpan(4), Version);
        BinaryPrimitives.WriteInt32LittleEndian(packet.AsSpan(8), PlistMessage);
        BinaryPrimitives.WriteInt32LittleEndian(packet.AsSpan(12), ++tag);
        body.CopyTo(packet, HeaderSize);

        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(token);
        timeout.CancelAfter(TimeSpan.FromSeconds(15));
        try
        {
            await stream.WriteAsync(packet, timeout.Token).ConfigureAwait(false);
            byte[] header = new byte[HeaderSize];
            await stream.ReadExactlyAsync(header, timeout.Token).ConfigureAwait(false);
            int size = BinaryPrimitives.ReadInt32LittleEndian(header) - HeaderSize;
            if (size is < 0 or > MaxMessage) throw new InvalidDataException(T("The answer has an unknown format."));
            byte[] answer = new byte[size];
            await stream.ReadExactlyAsync(answer, timeout.Token).ConfigureAwait(false);
            return PropertyList.ReadDictionary(answer);
        }
        catch (OperationCanceledException) when (!token.IsCancellationRequested) { throw new TimeoutException(); }
    }

    public void Dispose()
    {
        stream.Dispose();
        socket.Dispose();
    }
}
