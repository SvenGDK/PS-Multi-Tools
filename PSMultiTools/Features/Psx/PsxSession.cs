using Avalonia.Threading;
using CommunityToolkit.Mvvm.ComponentModel;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Psx.Drives;

namespace PSMultiTools.Features.Psx;

/// <summary>
/// The drive of the console that all PSX pages work with. Drives need administrator rights: the first action that opens one asks for
/// them, then a helper stays connected until the program ends. The window itself always works without these rights.
/// All members belong to the window thread, only <see cref="UseAsync"/> and <see cref="OpenPartitionAsync"/> can be called from anywhere.
/// </summary>
public sealed partial class PsxSession : ObservableObject
{
    private IDriveHost? host;

    public static PsxSession Current { get; } = new();

    /// <summary>Opens the access to drives, or returns null when the user refuses. Tests use a drive in memory.</summary>
    internal Func<CancellationToken, Task<IDriveHost?>> OpenHost { get; set; } = null!;

    /// <summary>Reads which drivers are installed. Needs no rights and opens no drive.</summary>
    internal Func<Task<(NetworkState Network, DokanState Dokan)>> ReadDrivers { get; set; } = ReadInstalledDriversAsync;

    private PsxSession() => OpenHost = OpenRealHostAsync;

    /// <summary>The chosen drive, or null.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsConnected), nameof(CanWork))]
    public partial Ps2Drive? Drive { get; private set; }

    /// <summary>Partitions of the drive after the last change.</summary>
    [ObservableProperty]
    public partial ApaTable? Table { get; private set; }

    [ObservableProperty]
    public partial NetworkState Network { get; private set; } = new();

    [ObservableProperty]
    public partial DokanState Dokan { get; private set; } = new("", "");

    /// <summary>What runs on the drive right now, or null.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsIdle), nameof(CanWork))]
    public partial string? Job { get; private set; }

    /// <summary>Partition that is open as a drive or folder of the computer, or null.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasOpenPartition), nameof(CanWork))]
    public partial OpenPartition? Opened { get; private set; }

    public bool IsConnected => Drive is not null;

    public bool IsIdle => Job is null;

    public bool HasOpenPartition => Opened is not null;

    /// <summary>The drive is there and nothing else uses it.</summary>
    public bool CanWork => IsConnected && IsIdle && !HasOpenPartition;

    /// <summary>Why the program must stay open, or null.</summary>
    public string? ExitProblem => Job is { } job ? T($"\"{job}\" is still working on the drive of the console. Closing the program now could damage the drive. Wait until it is finished or cancel it first.")
        : Opened is { } open ? T($"The partition {open.Partition} is still open at {open.Target}. Close it first, so all changes reach the drive.") : null;

    // --- Connection ---

    /// <summary>Looks which drivers are installed.</summary>
    public async Task RefreshDriversAsync()
    {
        var (network, dokan) = await ReadDrivers();
        Dokan = dokan;
        // The state from the helper is more exact.
        if (host is null || !Network.HasDriver) Network = network;
    }

    /// <summary>All drives of the computer with the reason why one cannot be used. Null when the user refuses the rights.</summary>
    public Task<IReadOnlyList<DriveCheck>?> FindDrivesAsync(Operation operation) => RunAsync(T("Search for drives"), async () =>
    {
        if (await RequireHostAsync(operation) is not { } access) return null;
        var drives = await Task.Run(() => access.FindDrivesAsync(operation));
        await ReadNetworkAsync(access, operation);
        return drives;
    });

    /// <summary>Uses a drive from the search.</summary>
    public Task SelectAsync(Ps2Drive drive, Operation operation) => RunAsync(T("Open the drive"), async () =>
    {
        Table = await Task.Run(() => host!.ReadTableAsync(drive, operation));
        Drive = drive;
        return true;
    });

    /// <summary>Connects the drive of a console over the network. Never falls back to another drive.</summary>
    /// <returns>False when the user refuses the rights.</returns>
    public Task<bool> ConnectNetworkAsync(string address, Operation operation) => RunAsync(T("Connect to the console"), async () =>
    {
        if (await RequireHostAsync(operation) is not { } access) return false;
        NetworkMapping mapping;
        try { mapping = await Task.Run(() => access.ConnectNetworkAsync(address, operation)); }
        finally { await ReadNetworkAsync(access, operation); }
        await UseMappingAsync(access, mapping, operation);
        return true;
    });

    /// <summary>Uses a network connection that exists already, for example from an earlier start of the program.</summary>
    /// <returns>False when the user refuses the rights.</returns>
    public Task<bool> UseConnectionAsync(Operation operation) => RunAsync(T("Open the drive"), async () =>
    {
        if (await RequireHostAsync(operation) is not { } access) return false;
        await ReadNetworkAsync(access, operation);
        await UseMappingAsync(access, Network.Mapping ?? throw new UserException(T("The network connection does not exist anymore. Connect again.")), operation);
        return true;
    });

    /// <summary>Lets the drive go. A network connection is closed after everything is written.</summary>
    public Task DisconnectAsync(Operation operation) => RunAsync(T("Disconnect", "name of a running job"), async () =>
    {
        if (Network.Mapping is { } mapping && (Drive is null || Drive.Device.Path == mapping.DevicePath))
        {
            await Task.Run(() => host!.DisconnectNetworkAsync(mapping, operation));
            await ReadNetworkAsync(host!, operation);
        }
        (Drive, Table) = (null, null);
        return true;
    });

    public Task<bool> InstallNetworkDriverAsync(Operation operation) => RunAsync(T("Install the NBD driver"), async () =>
    {
        if (await RequireHostAsync(operation) is not { } access) return false;
        await Task.Run(() => access.InstallNetworkDriverAsync(operation));
        await ReadNetworkAsync(access, operation);
        return true;
    });

    // --- Work on the drive ---

    /// <summary>
    /// Runs work on the drive. Only one job runs at a time. Afterwards the partitions are read again when something changed or went wrong.
    /// A drive that disappeared is let go then.
    /// </summary>
    /// <param name="job">Name of the job for messages, such as "Install Gran Turismo 4".</param>
    /// <param name="changes">The work writes to the drive.</param>
    public async Task<TResult> UseAsync<TResult>(string job, bool changes, Func<IDriveHost, Ps2Drive, ApaTable, Task<TResult>> work)
    {
        var (access, drive, table) = await Dispatcher.UIThread.InvokeAsync(() => Begin(job));
        bool isDone = false;
        try
        {
            var result = await Task.Run(() => work(access, drive, table));
            isDone = true;
            return result;
        }
        finally
        {
            ApaTable? now = null;
            if (changes || !isDone)
            {
                try { now = await Task.Run(() => access.ReadTableAsync(drive, Operation.None)); }
                catch (Exception ex) { AppLog.Error("The drive cannot be read any more", ex); }
            }
            else now = table;
            await Dispatcher.UIThread.InvokeAsync(() =>
            {
                Job = null;
                if (now is not null) Table = now;
                else if (ReferenceEquals(Drive, drive)) { (Drive, Table) = (null, null); AppHost.Toasts.Error(T($"The drive {drive.Label} cannot be reached anymore. Connect it again.")); }
            });
        }
    }

    /// <summary>Reads the partitions again. A drive that is gone is let go.</summary>
    public Task RefreshAsync() => UseAsync(T("Read the partitions"), changes: true, (_, _, _) => Task.FromResult(true));

    /// <summary>Shows a partition as a drive or folder of the computer. Can be called from any thread.</summary>
    public Task OpenPartitionAsync(string partition, string target, Operation operation) => UseAsync(T($"Opening {partition}"), changes: false, async (access, drive, _) =>
    {
        await access.MountAsync(drive, partition, target, operation).ConfigureAwait(false);
        await Dispatcher.UIThread.InvokeAsync(() => Opened = new OpenPartition(partition, target));
        return true;
    });

    public Task ClosePartitionAsync(Operation operation) => RunAsync(T("Close the partition"), async () =>
    {
        if (Opened is not { } open) return true;
        await Task.Run(() => host!.UnmountAsync(open.Target, operation));
        Opened = null;
        return true;
    });

    /// <summary>Forgets everything, for tests.</summary>
    internal void Reset()
    {
        host = null;
        (Drive, Table, Job, Opened, Network, Dokan) = (null, null, null, null, new NetworkState(), new DokanState("", ""));
    }

    /// <summary>The drive of the connection itself, never another one.</summary>
    private async Task UseMappingAsync(IDriveHost access, NetworkMapping mapping, Operation operation)
    {
        var check = await Task.Run(() => access.CheckDriveAsync(mapping.DevicePath, operation));
        if (check.Drive is not { } drive) throw new UserException(Sentences(mapping.Host.Length > 0 ? T($"The connection to {mapping.Host} works, but its drive cannot be used.") : T("The connection works, but its drive cannot be used."), check.Text));
        Table = await Task.Run(() => access.ReadTableAsync(drive, operation));
        Drive = drive;
    }

    private (IDriveHost Host, Ps2Drive Drive, ApaTable Table) Begin(string job)
    {
        if (host is null || Drive is null || Table is null) throw new UserException(T("No drive is connected. Connect the drive of the console first."));
        if (Opened is { } open) throw new UserException(T($"The partition {open.Partition} is open at {open.Target}. Close it first."));
        if (Job is { } running) throw new UserException(T($"The drive is in use: {running}. Wait until this is finished."));
        Job = job;
        return (host, Drive, Table);
    }

    private async Task<TResult> RunAsync<TResult>(string job, Func<Task<TResult>> work)
    {
        if (Job is { } running) throw new UserException(T($"The drive is in use: {running}. Wait until this is finished."));
        Job = job;
        try { return await work(); }
        finally { Job = null; }
    }

    private async Task<IDriveHost?> RequireHostAsync(Operation operation) => host ??= await OpenHost(operation.Token);

    private async Task ReadNetworkAsync(IDriveHost access, Operation operation)
    {
        try { Network = await Task.Run(() => access.ReadNetworkAsync(operation)); }
        catch (Exception ex) when (ex is UserException or IOException) { AppLog.Error("The state of the NBD driver could not be read", ex); }
    }

    private async Task<IDriveHost?> OpenRealHostAsync(CancellationToken token)
    {
        if (DriveSystem.Problem is { } problem) throw new UserException(problem);
        if (DriveHelper.HasRights) return LocalDriveHost.Create();
        string next = OperatingSystem.IsWindows() ? T("Windows will ask for your permission next.") : OperatingSystem.IsMacOS() ? T("macOS will ask for the password of an administrator next.") : T("The system will ask for your password next.");
        if (!await AppHost.Dialogs.ConfirmAsync(T("Administrator rights for drives"), T("Only administrators can open a complete drive. A helper of PS Multi Tools gets these rights. The window itself works without them. The helper ends together with the program.") + "\n\n" + next, T("Continue"))) return null;
        // The question of the system can stay open for a while.
        var remote = await Task.Run(() => DriveHelper.StartAsync(token), token);
        remote.Closed += () => Dispatcher.UIThread.Post(() => OnHostClosed(remote));
        return remote;
    }

    private void OnHostClosed(IDriveHost closed)
    {
        if (!ReferenceEquals(host, closed)) return;
        bool wasConnected = IsConnected;
        host = null;
        (Drive, Table, Opened) = (null, null, null);
        if (wasConnected) AppHost.Toasts.Error(T("The helper with administrator rights has ended. Connect the drive again."));
    }

    private static Task<(NetworkState Network, DokanState Dokan)> ReadInstalledDriversAsync() => Task.Run(async () =>
    {
        var network = new NetworkState();
        var dokan = new DokanState("", "");
        try
        {
            if (NetworkDrive.Create() is { } driver) network = await driver.ReadStateAsync(Operation.None).ConfigureAwait(false);
            dokan = await PartitionMount.ReadDokanAsync(Operation.None).ConfigureAwait(false);
        }
        catch (Exception ex) when (ex is UserException or IOException or UnauthorizedAccessException) { AppLog.Error("The installed drivers could not be read", ex); }
        return (network, dokan);
    });
}

/// <summary>A partition that is open as a drive ("P:") or folder.</summary>
public sealed record OpenPartition(string Partition, string Target);
