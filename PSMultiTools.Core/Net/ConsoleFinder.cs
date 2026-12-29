using System.Collections.Concurrent;
using System.Net;
using System.Net.Sockets;
using System.Text;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Install;

namespace PSMultiTools.Core.Net;

/// <summary>A console in the home network.</summary>
/// <param name="Console">Null when the services do not tell which console it is.</param>
/// <param name="Version">Version of the system software such as "9.60", "" when it is not known.</param>
/// <param name="Services">Names of the services that answer.</param>
public sealed record FoundConsole(string Address, ConsoleId? Console, string Name, string Version, bool IsStandby, IReadOnlyList<string> Services);

/// <summary>Ports that <see cref="ConsoleFinder"/> uses. Only tests change them.</summary>
internal sealed record FinderPorts
{
    /// <summary>Port and protocol version of the discovery message, for PS4 and PS5.</summary>
    public IReadOnlyDictionary<int, string> Discovery { get; init; } = new Dictionary<int, string> { [987] = "00020020", [9302] = "00030010" };

    public int Beacon { get; init; } = 12801;
    public int WebMan { get; init; } = 80;
    public IReadOnlyList<int> Ftp { get; init; } = [2121, 1337];
    public IReadOnlyList<int> Log { get; init; } = [3232, 9081];
    public IReadOnlyList<int> Installer { get; init; } = [12800, 12801];
    public TimeSpan Timeout { get; init; } = TimeSpan.FromSeconds(1.5);
}

/// <summary>
/// Looks for consoles in three ways at the same time: it asks for them with the discovery message that the remote play apps use, it listens for the pkg-sender
/// receiver, which announces itself, and it tries the ports of the usual services on all devices of the network.
/// </summary>
public sealed class ConsoleFinder
{
    private const int MostConnections = 400;
    private readonly IReadOnlyList<LocalNetwork> networks;
    private readonly FinderPorts ports;
    private readonly ConcurrentDictionary<string, FoundConsole> found = new();

    public ConsoleFinder() : this(LocalNetwork.All(), new FinderPorts()) { }

    internal ConsoleFinder(IReadOnlyList<LocalNetwork> networks, FinderPorts ports) => (this.networks, this.ports) = (networks, ports);

    /// <summary>Searches for a few seconds.</summary>
    /// <param name="onChange">Gets the consoles found so far, from worker threads.</param>
    public async Task<IReadOnlyList<FoundConsole>> FindAsync(Operation operation, Action<IReadOnlyList<FoundConsole>>? onChange = null)
    {
        // Addresses that the system gives itself have no other device to talk to.
        var usable = networks.Where(n => n.Prefix is >= 8 and <= 30 && !n.Address.ToString().StartsWith("169.254.", StringComparison.Ordinal)).ToList();
        if (usable.Count == 0) return [];
        operation.Begin(T("Looking for consoles"));
        using var stop = CancellationTokenSource.CreateLinkedTokenSource(operation.Token);
        void Add(FoundConsole item)
        {
            found.AddOrUpdate(item.Address, item, (_, known) => Join(known, item));
            onChange?.Invoke(List());
        }

        var questions = usable.Select(n => QuietlyAsync(() => AskAsync(n, Add, operation.Token))).ToList();
        var beacon = QuietlyAsync(() => ListenAsync(Add, stop.Token));
        var hosts = usable.SelectMany(n => n.Hosts()).Distinct().ToList();
        int[] services = [.. ports.Ftp.Concat(ports.Log).Concat(ports.Installer).Append(ports.WebMan).Distinct()];
        using var free = new SemaphoreSlim(MostConnections);
        int done = 0;
        try
        {
            await Task.WhenAll(hosts.Select(async host =>
            {
                var open = await OpenPortsAsync(host, services, free, operation.Token).ConfigureAwait(false);
                if (open.Count > 0 && await IdentifyAsync(host.ToString(), open, operation.Token).ConfigureAwait(false) is { } console) Add(console);
                operation.Report(Interlocked.Increment(ref done), hosts.Count);
            })).ConfigureAwait(false);
            await Task.WhenAll(questions).ConfigureAwait(false);
        }
        finally
        {
            await stop.CancelAsync().ConfigureAwait(false);
            await beacon.ConfigureAwait(false);
        }
        return List();
    }

    /// <summary>Reads the answer to the discovery message. Null for other messages.</summary>
    internal static FoundConsole? ReadAnswer(string text, string address)
    {
        string[] lines = [.. text.Split('\n').Select(l => l.Trim('\r', ' ', '\0'))];
        string[] first = lines[0].Split(' ');
        if (!first[0].StartsWith("HTTP/", StringComparison.Ordinal)) return null;
        var values = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        foreach (string line in lines.Skip(1)) if (line.IndexOf(':') is > 0 and var colon) values[line[..colon].Trim()] = line[(colon + 1)..].Trim();
        ConsoleId? console = values.GetValueOrDefault("host-type")?.ToUpperInvariant() switch { "PS4" => ConsoleId.PS4, "PS5" => ConsoleId.PS5, _ => null };
        if (console is null) return null;
        // "09600004" is version 9.60.
        string version = values.GetValueOrDefault("system-version") is { Length: 8 } digits && digits.All(char.IsAsciiDigit) ? $"{digits[..2].TrimStart('0').PadLeft(1, '0')}.{digits[2..4]}" : "";
        return new FoundConsole(address, console, values.GetValueOrDefault("host-name", ""), version, first.ElementAtOrDefault(1) == "620", []);
    }

    private IReadOnlyList<FoundConsole> List() => [.. found.Values.OrderBy(c => c.Console is null).ThenByDescending(c => c.Console).ThenBy(c => IPAddress.Parse(c.Address).GetAddressBytes().Aggregate(0L, (sum, part) => (sum * 256) + part))];

    /// <summary>The answer to the discovery message knows most, so its values win.</summary>
    private static FoundConsole Join(FoundConsole a, FoundConsole b) => new(a.Address, a.Name.Length == 0 && b.Name.Length > 0 ? b.Console ?? a.Console : a.Console ?? b.Console,
        a.Name.Length > 0 ? a.Name : b.Name, a.Version.Length > 0 ? a.Version : b.Version, a.IsStandby || b.IsStandby, [.. a.Services.Union(b.Services)]);

    /// <summary>Part of the search that must not end the others, for example because another program uses the port.</summary>
    private static async Task QuietlyAsync(Func<Task> work)
    {
        try { await work().ConfigureAwait(false); }
        catch (OperationCanceledException) { /* The search has ended. */ }
        catch (SocketException ex) { AppLog.Error("A part of the search for consoles failed", ex); }
    }

    /// <summary>Sends the discovery message three times and collects the answers.</summary>
    private async Task AskAsync(LocalNetwork network, Action<FoundConsole> add, CancellationToken token)
    {
        using var client = new UdpClient(new IPEndPoint(network.Address, 0)) { EnableBroadcast = true };
        using var limit = CancellationTokenSource.CreateLinkedTokenSource(token);
        limit.CancelAfter(TimeSpan.FromSeconds(4));
        var sender = Task.Run(async () =>
        {
            for (int i = 0; i < 3; i++)
            {
                foreach (var (port, version) in ports.Discovery)
                {
                    byte[] message = Encoding.ASCII.GetBytes($"SRCH * HTTP/1.1\ndevice-discovery-protocol-version:{version}\n");
                    try { await client.SendAsync(message, new IPEndPoint(network.Broadcast, port), limit.Token).ConfigureAwait(false); }
                    catch (SocketException) { /* Some adapters of virtual machines allow no messages to all devices. */ }
                }
                await Task.Delay(700, limit.Token).ConfigureAwait(false);
            }
        }, limit.Token);
        try
        {
            while (true)
            {
                UdpReceiveResult answer;
                try { answer = await client.ReceiveAsync(limit.Token).ConfigureAwait(false); }
                // Windows reports here that a device has refused an earlier message.
                catch (SocketException ex) when (ex.SocketErrorCode == SocketError.ConnectionReset) { continue; }
                if (ReadAnswer(Encoding.UTF8.GetString(answer.Buffer), answer.RemoteEndPoint.Address.ToString()) is { } console) add(console);
            }
        }
        catch (OperationCanceledException) when (!token.IsCancellationRequested) { /* The time for answers is over. */ }
        finally { await QuietlyAsync(() => sender).ConfigureAwait(false); }
    }

    /// <summary>The receiver of pkg-sender announces itself every three seconds.</summary>
    private async Task ListenAsync(Action<FoundConsole> add, CancellationToken token)
    {
        using var client = new UdpClient();
        client.Client.SetSocketOption(SocketOptionLevel.Socket, SocketOptionName.ReuseAddress, true);
        client.Client.Bind(new IPEndPoint(IPAddress.Any, ports.Beacon));
        while (true)
        {
            var message = await client.ReceiveAsync(token).ConfigureAwait(false);
            if (message.Buffer.AsSpan().StartsWith("PKGSENDER "u8)) add(new FoundConsole(message.RemoteEndPoint.Address.ToString(), ConsoleId.PS5, "", "", false, ["pkg-sender"]));
        }
    }

    private async Task<IReadOnlyList<int>> OpenPortsAsync(IPAddress host, IReadOnlyList<int> services, SemaphoreSlim free, CancellationToken token)
    {
        bool[] open = await Task.WhenAll(services.Select(async port =>
        {
            await free.WaitAsync(token).ConfigureAwait(false);
            try { return await PayloadSender.IsOpenAsync(host.ToString(), port, ports.Timeout, token).ConfigureAwait(false); }
            finally { free.Release(); }
        })).ConfigureAwait(false);
        return [.. services.Where((_, i) => open[i])];
    }

    /// <summary>Finds out what is behind open ports. Null when it is no console.</summary>
    private async Task<FoundConsole?> IdentifyAsync(string host, IReadOnlyList<int> open, CancellationToken token)
    {
        ConsoleId? console = null;
        var services = new List<string>();
        if (open.Contains(ports.WebMan) && await PageAsync(host, ports.WebMan, token).ConfigureAwait(false) is { } page
            && (page.Contains("webMAN", StringComparison.OrdinalIgnoreCase) || page.Contains("wMAN MOD", StringComparison.OrdinalIgnoreCase)))
        {
            console = ConsoleId.PS3;
            services.Add("webMAN MOD");
        }
        foreach (int port in ports.Installer.Where(open.Contains))
        {
            if (await InstallerFinder.WebServiceAsync(host, port, token).ConfigureAwait(false) is not { } installer) continue;
            console = installer.Kind.Console;
            services.Add(installer.Kind.Label);
        }
        if (ports.Ftp.FirstOrDefault(open.Contains) is > 0 and var ftpPort)
        {
            try
            {
                await using var ftp = await ConsoleFtp.ConnectAsync(new ConsoleAddress { Host = host, FtpPort = ftpPort }, token).ConfigureAwait(false);
                services.Add(T("FTP server"));
                console ??= await SystemOfAsync(ftp, token).ConfigureAwait(false);
            }
            catch (Exception ex) when (ex is not OperationCanceledException || !token.IsCancellationRequested) { /* Another service uses the port. */ }
        }
        if (services.Count > 0 && ports.Log.Any(open.Contains)) services.Add(T("Kernel log"));
        return services.Count == 0 ? null : new FoundConsole(host, console, "", "", false, services);
    }

    private static async Task<string?> PageAsync(string host, int port, CancellationToken token)
    {
        try { return await ConsoleRequest.SendAsync(HttpMethod.Get, host, port, "/", null, TimeSpan.FromSeconds(5), token).ConfigureAwait(false); }
        catch (Exception ex) when (ex is TimeoutException or HttpRequestException) { return null; }
    }

    /// <summary>The system apps of the PS4 have IDs such as NPXS20103, the ones of the PS5 such as NPXS40002.</summary>
    private static async Task<ConsoleId?> SystemOfAsync(ConsoleFtp ftp, CancellationToken token)
    {
        foreach (string folder in new[] { "/system_ex/app", "/system/vsh/app" })
        {
            IReadOnlyList<string> names;
            try { names = [.. (await ftp.ListAsync(folder, token).ConfigureAwait(false)).Select(e => e.Name)]; }
            catch (Exception ex) when (ex is not OperationCanceledException) { continue; }
            if (names.Any(n => n.StartsWith("NPXS4", StringComparison.Ordinal))) return ConsoleId.PS5;
            if (names.Any(n => n.StartsWith("NPXS2", StringComparison.Ordinal))) return ConsoleId.PS4;
        }
        return null;
    }
}
