using System.Buffers.Binary;
using System.Net;
using System.Net.Sockets;
using System.Reflection;
using System.Text;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Install;

/// <summary>
/// Installs packages through the BinLoader Server of GoldHEN. The small program ps4-installer.bin from the project DirectPackageInstaller (marcussacana, GPL-3.0,
/// https://github.com/marcussacana/DirectPackageInstaller, folder Payload) runs on the PS4, connects to this computer, takes the details of one package and starts
/// its download. Then it connects again for the next package, until it gets the number 0.
/// </summary>
public sealed class GoldHenInstaller : PackageInstaller
{
    private const int MaxIcon = 4 << 20;
    private static readonly int[] UsualPorts = [9090, 9021, 9020];

    /// <summary>Place of the address in the program.</summary>
    private static readonly byte[] AddressMark = [0xB4, 0xB4, 0xB4, 0xB4, 0xB4, 0xB4];

    private readonly string host;
    private readonly string ownAddress;
    private readonly int ownPort;
    private readonly IReadOnlyList<int> ports;
    private readonly TimeSpan confirmTime;
    private TcpListener? listener;

    /// <summary>Connection of the program on the PS4 that waits for the next package.</summary>
    private TcpClient? waiting;

    /// <param name="ownPort">The program on the PS4 connects to this port. 0 takes any free one.</param>
    /// <param name="ports">Only tests change the last two values.</param>
    public GoldHenInstaller(string host, string ownAddress, int ownPort = 0, IReadOnlyList<int>? ports = null, TimeSpan? confirmTime = null)
        => (this.host, this.ownAddress, this.ownPort, this.ports, this.confirmTime) = (host, ownAddress, ownPort, ports ?? UsualPorts, confirmTime ?? TimeSpan.FromSeconds(60));

    public override async Task<IInstallTask?> InstallAsync(InstallRequest request, Operation operation)
    {
        var console = waiting ?? await StartAsync(operation).ConfigureAwait(false);
        waiting = null;
        operation.Begin(T("Asking the console to install the package"));
        using (console)
        {
            try
            {
                await console.GetStream().WriteAsync(MessageFor(request), operation.Token).ConfigureAwait(false);
                // The program connects again when the PS4 has accepted the download. It only shows a message on the PS4 when that failed.
                waiting = await AcceptAsync(confirmTime, request.HasStarted, operation.Token).ConfigureAwait(false);
            }
            catch (Exception ex) when (ex is IOException or SocketException) { throw new UserException(T("The PS4 ended the connection. Look at its messages."), ex); }
        }
        if (waiting is not null || request.HasStarted()) return null;
        Stop();
        throw new UserException(T("The PS4 did not start the download. Look at its messages."));
    }

    public override async ValueTask DisposeAsync()
    {
        try
        {
            using var console = waiting ?? await AcceptAsync(TimeSpan.FromSeconds(1.5), () => false, CancellationToken.None).ConfigureAwait(false);
            waiting = null;
            if (console is not null) await console.GetStream().WriteAsync(new byte[4]).ConfigureAwait(false);
        }
        catch (Exception ex) when (ex is IOException or SocketException) { /* The program on the PS4 has ended already. */ }
        Stop();
        await base.DisposeAsync().ConfigureAwait(false);
    }

    /// <summary>The program with the address it connects to.</summary>
    internal static byte[] ProgramFor(string address, int port)
    {
        using var stream = Assembly.GetExecutingAssembly().GetManifestResourceStream("PSMultiTools.Core.Data.Install.ps4-installer.bin") ?? throw new InvalidOperationException("ps4-installer.bin is not part of the program.");
        byte[] data = new byte[stream.Length];
        stream.ReadExactly(data);
        int place = data.AsSpan().IndexOf(AddressMark);
        if (place < 0) throw new InvalidOperationException("ps4-installer.bin has no place for the address.");
        IPAddress.Parse(address).MapToIPv4().GetAddressBytes().CopyTo(data, place);
        BinaryPrimitives.WriteUInt16BigEndian(data.AsSpan(place + 4), (ushort)port);
        return data;
    }

    /// <summary>1 for a new package, then the texts with their length, the size and the icon.</summary>
    internal static byte[] MessageFor(InstallRequest request)
    {
        using var output = new MemoryStream();
        using var writer = new BinaryWriter(output);
        void Write(ReadOnlySpan<byte> data) { writer.Write(data.Length); writer.Write(data); }
        writer.Write(1);
        // The buffers of the program have 2048, 601, 48 and 16 bytes.
        Write(Limited((request.Manifest ?? request.Address).AbsoluteUri, 2047));
        Write(Limited(request.Name.Length > 0 ? request.Name : request.ContentId, 200));
        Write(Limited(request.ContentId, 47));
        Write(Limited("PS4" + (request.ContentType.Length > 0 ? request.ContentType : "GD"), 15));
        writer.Write(request.Size);
        Write(request.Icon is { Length: <= MaxIcon } icon ? icon : []);
        return output.ToArray();
    }

    /// <summary>Cuts a text between two letters.</summary>
    private static ReadOnlySpan<byte> Limited(string text, int most)
    {
        byte[] bytes = Encoding.UTF8.GetBytes(text);
        if (bytes.Length <= most) return bytes;
        while (most > 0 && (bytes[most] & 0xC0) == 0x80) most--;
        return bytes.AsSpan(0, most);
    }

    private void Stop()
    {
        waiting?.Dispose();
        listener?.Dispose();
        (waiting, listener) = (null, null);
    }

    /// <summary>Starts the program on the PS4 and returns its first connection.</summary>
    private async Task<TcpClient> StartAsync(Operation operation)
    {
        Stop();
        operation.Begin(T("Starting the installer on the PS4"));
        listener = Listen(ownPort);
        await SendProgramAsync(ProgramFor(ownAddress, ((IPEndPoint)listener.LocalEndpoint).Port), operation).ConfigureAwait(false);
        return await AcceptAsync(TimeSpan.FromSeconds(15), () => false, operation.Token).ConfigureAwait(false)
            ?? throw new UserException(T("The PS4 did not connect to this device. Both devices need the same network. Look at the messages of the PS4."));
    }

    private static TcpListener Listen(int port)
    {
        var result = new TcpListener(IPAddress.Any, port);
        try { result.Start(); }
        catch (SocketException) when (port != 0)
        {
            // Another program uses the port. The PS4 gets the number with the program, so every free one is fine.
            result.Dispose();
            return Listen(0);
        }
        return result;
    }

    private async Task SendProgramAsync(byte[] program, Operation operation)
    {
        Exception? last = null;
        for (int attempt = 1; attempt <= 2; attempt++)
        {
            foreach (int port in ports)
            {
                using var client = new TcpClient { NoDelay = true };
                using var limit = CancellationTokenSource.CreateLinkedTokenSource(operation.Token);
                limit.CancelAfter(TimeSpan.FromSeconds(3));
                try
                {
                    await client.ConnectAsync(host.Trim(), port, limit.Token).ConfigureAwait(false);
                    await client.GetStream().WriteAsync(program, operation.Token).ConfigureAwait(false);
                    client.Client.Shutdown(SocketShutdown.Send);
                    operation.Log(T($"The PS4 has received the installer on port {port}."));
                    return;
                }
                catch (Exception ex) when (ex is SocketException or IOException or OperationCanceledException)
                {
                    operation.ThrowIfCancelled();
                    last = ex;
                }
            }
            if (attempt == 1) await Task.Delay(2000, operation.Token).ConfigureAwait(false);
        }
        throw new UserException(T($"GoldHEN does not answer at {host}. Turn on \"BinLoader Server\" in its settings."), last!);
    }

    /// <summary>Waits for a connection of the program. Null when the time is over. <paramref name="isStarted"/> ends the waiting a few seconds after the download has begun.</summary>
    private async Task<TcpClient?> AcceptAsync(TimeSpan time, Func<bool> isStarted, CancellationToken token)
    {
        if (listener is null) return null;
        using var limit = CancellationTokenSource.CreateLinkedTokenSource(token);
        limit.CancelAfter(time);
        bool isShort = false;
        var client = listener.AcceptTcpClientAsync(limit.Token).AsTask();
        while (await Task.WhenAny(client, Task.Delay(250, CancellationToken.None)).ConfigureAwait(false) != client)
        {
            if (isShort || !isStarted()) continue;
            isShort = true;
            limit.CancelAfter(TimeSpan.FromSeconds(5));
        }
        try
        {
            var connection = await client.ConfigureAwait(false);
            connection.NoDelay = true;
            return connection;
        }
        catch (OperationCanceledException) when (!token.IsCancellationRequested) { return null; }
    }
}
