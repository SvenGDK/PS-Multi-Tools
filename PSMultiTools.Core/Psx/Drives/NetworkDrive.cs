using System.Globalization;
using System.Text.RegularExpressions;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.External;

namespace PSMultiTools.Core.Psx.Drives;

/// <summary>A connection of the network block device driver.</summary>
/// <param name="Name">Name of the connection, "PSXHDD" for those of this program.</param>
/// <param name="DevicePath">The drive that appeared for it, or empty while the system prepares it.</param>
/// <param name="Host">Address of the console.</param>
public sealed record NetworkMapping(string Name, string DevicePath, string Host);

/// <summary>State of the driver and its connection.</summary>
public sealed record NetworkState
{
    /// <summary>The program that controls the driver was found.</summary>
    public bool HasClient { get; init; }

    /// <summary>Version of the driver, or empty when it is not installed.</summary>
    public string DriverVersion { get; init; } = "";

    public NetworkMapping? Mapping { get; init; }

    public bool HasDriver => DriverVersion.Length > 0;
}

/// <summary>Connects the drive of a console over the network, where the console runs an NBD server.</summary>
public interface INetworkDrive
{
    Task<NetworkState> ReadStateAsync(Operation operation);

    /// <summary>Connects and waits until the drive appears.</summary>
    Task<NetworkMapping> ConnectAsync(string host, Operation operation);

    Task DisconnectAsync(NetworkMapping mapping, Operation operation);

    /// <summary>Installs the driver that comes with the program.</summary>
    Task InstallDriverAsync(Operation operation);
}

public static class NetworkDrive
{
    public const int ServerPort = 10809;
    public const string DriverPage = "https://cloudbase.it/ceph-for-windows/";

    /// <summary>Null on systems without a client for network block devices.</summary>
    public static INetworkDrive? Create() => OperatingSystem.IsWindows() ? new WindowsNetworkDrive() : OperatingSystem.IsLinux() && !FreeBsd.IsHost ? new LinuxNetworkDrive() : null;
}

/// <summary>wnbd-client of the Ceph package, or the copy in the tools folder.</summary>
public sealed partial class WindowsNetworkDrive : INetworkDrive
{
    public const string MappingName = "PSXHDD";
    private static readonly TimeSpan ConnectLimit = TimeSpan.FromSeconds(30);

    public static string DriverFile => AppPaths.Tool("wnbd-driver", "wnbd.inf");

    public async Task<NetworkState> ReadStateAsync(Operation operation)
    {
        var client = Client();
        if (!client.Exists) return new NetworkState();
        var version = await client.RunAsync(["-v"], operation, Quiet).ConfigureAwait(false);
        string driver = ParseVersions(version.Output).GetValueOrDefault("wnbd.sys") ?? "";
        // Without administrator rights the driver may not answer. Its file shows that it is there.
        if (driver.Length == 0 && File.Exists(Path.Combine(Environment.SystemDirectory, "drivers", "wnbd.sys"))) driver = "installed";
        return new NetworkState { HasClient = true, DriverVersion = driver, Mapping = driver.Length > 0 ? await FindMappingAsync(client, operation).ConfigureAwait(false) : null };
    }

    public async Task<NetworkMapping> ConnectAsync(string host, Operation operation)
    {
        var client = Client();
        client.Require();
        operation.Begin(T($"Connecting to {host}"));
        if (await FindMappingAsync(client, operation).ConfigureAwait(false) is { } existing)
        {
            if (existing.Host == host && existing.DevicePath.Length > 0) return existing;
            throw new UserException(existing.Host.Length > 0 ? T($"There is already a connection to {existing.Host}. Disconnect it first.") : T("There is already a connection to another server. Disconnect it first."));
        }
        var run = await client.RunAsync(["map", MappingName, host], operation).ConfigureAwait(false);
        if (!run.Succeeded) throw new UserException(Sentences(T($"No connection to {host}. Check the address and that the NBD server is running on the console."), run.LastLine));

        for (var end = DateTime.UtcNow + ConnectLimit; DateTime.UtcNow < end; await Task.Delay(500, operation.Token).ConfigureAwait(false))
            if (await FindMappingAsync(client, operation).ConfigureAwait(false) is { DevicePath.Length: > 0 } mapping) return mapping;
        throw new UserException(T($"The connection to {host} exists, but no drive appeared within {ConnectLimit.TotalSeconds:0} seconds. Disconnect and try again."));
    }

    /// <summary>The soft disconnect waits until Windows has written everything.</summary>
    public async Task DisconnectAsync(NetworkMapping mapping, Operation operation)
    {
        operation.Begin(T("Disconnecting"));
        var client = Client();
        var run = await client.RunAsync(["unmap", mapping.Name, "--no-hard-disconnect-fallback"], operation).ConfigureAwait(false);
        // Old versions of the client do not know this option.
        if (!run.Succeeded && run.LastLine.Contains("option", StringComparison.OrdinalIgnoreCase)) run = await client.RunAsync(["unmap", mapping.Name], operation).ConfigureAwait(false);
        if (!run.Succeeded) throw new UserException(Sentences(T($"The drive could not be disconnected. Close all programs that use it and try again."), run.LastLine));
    }

    public async Task InstallDriverAsync(Operation operation)
    {
        if (!File.Exists(DriverFile)) throw new UserException(T($"The driver file {DriverFile} is missing. Download the driver from {NetworkDrive.DriverPage} instead."));
        operation.Begin(T("Installing the NBD driver"));
        await Client().RunCheckedAsync(["install-driver", DriverFile], operation).ConfigureAwait(false);
    }

    private static ToolRunOptions Quiet => new() { LogOutput = false };

    private static ExternalTool Client()
    {
        string installed = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "Ceph", "bin", "wnbd-client.exe");
        return File.Exists(installed) ? ExternalTool.At(installed) : ExternalTool.Bundled("wnbd-client");
    }

    /// <summary>Only connections of wnbd-client count. The own name comes first when there are several.</summary>
    private static async Task<NetworkMapping?> FindMappingAsync(ExternalTool client, Operation operation)
    {
        var list = await client.RunAsync(["list"], operation, Quiet).ConfigureAwait(false);
        if (ParseList(list.Output) is not { Count: > 0 } rows) return null;
        var (name, number) = rows.OrderByDescending(r => r.Name == MappingName).First();
        var show = await client.RunAsync(["show", name], operation, Quiet).ConfigureAwait(false);
        return new NetworkMapping(name, number < 0 ? "" : $@"\\.\PhysicalDrive{number}", ParseShow(show.Output).GetValueOrDefault("Hostname") ?? "");
    }

    /// <summary>"wnbd.sys: 0.5.0-15-g8f7e" and the lines of the client and the library.</summary>
    internal static Dictionary<string, string> ParseVersions(string output) => ParsePairs(output);

    /// <summary>"InstanceName : PSXHDD" and so on. Values can contain colons.</summary>
    internal static Dictionary<string, string> ParseShow(string output) => ParsePairs(output);

    /// <summary>Rows with the columns Pid, DiskNumber, Nbd, Owner and InstanceName.</summary>
    internal static IReadOnlyList<(string Name, int DiskNumber)> ParseList(string output)
        => [.. output.Split('\n').Select(l => ListLine().Match(l.TrimEnd('\r', ' '))).Where(m => m.Success).Select(m => (m.Groups["name"].Value, int.Parse(m.Groups["disk"].Value, CultureInfo.InvariantCulture)))];

    private static Dictionary<string, string> ParsePairs(string output)
    {
        var pairs = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        foreach (string line in output.Split('\n'))
            if (line.IndexOf(':') is > 0 and var cut) pairs.TryAdd(line[..cut].Trim(), line[(cut + 1)..].Trim());
        return pairs;
    }

    [GeneratedRegex(@"^\s*\d+\s+(?<disk>-?\d+)\s+\S+\s+wnbd-client\s+(?<name>\S.*)$")]
    private static partial Regex ListLine();
}

/// <summary>nbd-client and the driver "nbd" of the Linux kernel.</summary>
public sealed class LinuxNetworkDrive : INetworkDrive
{
    private const string Blocks = "/sys/block";

    public Task<NetworkState> ReadStateAsync(Operation operation)
    {
        bool hasClient = ExternalTool.OnSystem("nbd-client") is not null;
        bool hasDriver = Directory.Exists("/sys/block/nbd0") || Directory.Exists("/sys/module/nbd");
        var used = Devices().FirstOrDefault(d => SizeOf(d) > 0);
        return Task.FromResult(new NetworkState { HasClient = hasClient, DriverVersion = hasDriver ? T("Part of the kernel") : "", Mapping = used is null ? null : new NetworkMapping(used, "/dev/" + used, "") });
    }

    public async Task<NetworkMapping> ConnectAsync(string host, Operation operation)
    {
        var client = ExternalTool.OnSystem("nbd-client") ?? throw new UserException(T("The program nbd-client is missing. Install the package \"nbd-client\" (Debian, Ubuntu) or \"nbd\" (Fedora, Arch) of your distribution."));
        operation.Begin(T($"Connecting to {host}"));
        if (!Devices().Any() && ExternalTool.OnSystem("modprobe") is { } modprobe) await modprobe.RunCheckedAsync(["nbd"], operation).ConfigureAwait(false);
        string device = Devices().FirstOrDefault(d => SizeOf(d) == 0) ?? throw new UserException(T("There is no free network block device. Load the driver with \"modprobe nbd\"."));
        var run = await client.RunAsync([host, ServerPort, "/dev/" + device], operation).ConfigureAwait(false);
        if (!run.Succeeded || SizeOf(device) == 0) throw new UserException(Sentences(T($"No connection to {host}. Check the address and that the NBD server is running on the console."), run.LastLine));
        return new NetworkMapping(device, "/dev/" + device, host);
    }

    public async Task DisconnectAsync(NetworkMapping mapping, Operation operation)
    {
        operation.Begin(T("Disconnecting"));
        var client = ExternalTool.OnSystem("nbd-client") ?? throw new UserException(T("The program nbd-client is missing."));
        await client.RunCheckedAsync(["-d", mapping.DevicePath], operation).ConfigureAwait(false);
    }

    public async Task InstallDriverAsync(Operation operation)
        => await (ExternalTool.OnSystem("modprobe") ?? throw new UserException(T("The program modprobe is missing."))).RunCheckedAsync(["nbd"], operation).ConfigureAwait(false);

    private static string ServerPort => NetworkDrive.ServerPort.ToString(CultureInfo.InvariantCulture);

    private static IEnumerable<string> Devices() => !Directory.Exists(Blocks) ? [] : Directory.EnumerateDirectories(Blocks, "nbd*").Select(d => Path.GetFileName(d)!).OrderBy(d => d.Length).ThenBy(d => d, StringComparer.Ordinal);

    private static long SizeOf(string device) => long.TryParse(File.ReadAllText(Path.Combine(Blocks, device, "size")).Trim(), NumberStyles.None, CultureInfo.InvariantCulture, out long sectors) ? sectors : 0;
}
