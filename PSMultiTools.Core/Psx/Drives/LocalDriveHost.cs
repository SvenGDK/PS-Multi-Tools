using PSMultiTools.Core.Common;
using PSMultiTools.Core.External;

namespace PSMultiTools.Core.Psx.Drives;

/// <summary>Works on the drives in this process. Only one job runs at a time.</summary>
public sealed class LocalDriveHost(IDriveSystem system, INetworkDrive? network) : IDriveHost
{
    private readonly SemaphoreSlim gate = new(1);
    private readonly List<PartitionMount> mounts = [];

    /// <summary>More variables for hdl_dump, for tests with image files.</summary>
    internal IReadOnlyDictionary<string, string>? ToolEnvironment { get; init; }

    public static LocalDriveHost Create() => new(DriveSystem.Create(), NetworkDrive.Create());

    public Task<IReadOnlyList<DriveCheck>> FindDrivesAsync(Operation operation) => RunAsync(operation, () => Task.FromResult(DriveGuard.CheckAll(system, operation)));

    public Task<DriveCheck> CheckDriveAsync(string path, Operation operation) => RunAsync(operation, () =>
    {
        var drive = system.Find(path) ?? throw new UserException(T($"There is no drive {path}."));
        return Task.FromResult(DriveGuard.Check(system, drive));
    });

    public Task<ApaTable> ReadTableAsync(Ps2Drive drive, Operation operation) => RunAsync(operation, () =>
    {
        operation.Begin(T("Reading the partitions"));
        DriveGuard.Require(system, drive);
        return Task.FromResult(ReadTable(drive, operation, withTitles: true));
    });

    public Task<IReadOnlyList<HeaderFile>> ReadHeaderAsync(Ps2Drive drive, long partitionStart, Operation operation) => RunAsync(operation, () =>
    {
        DriveGuard.Require(system, drive);
        using var raw = system.Open(drive.Device, writable: false);
        return Task.FromResult(PartitionHeader.Read(raw, partitionStart, operation));
    });

    public Task<ToolRun> HdlDumpAsync(Ps2Drive drive, HdlCommand command, IReadOnlyList<string> arguments, string folder, string? link, Operation operation) => RunAsync(operation, async () =>
    {
        if (HdlDump.Writes(command)) RequireNoMounts();
        if (link is not null) CreateLink(folder, link);
        var environment = new Dictionary<string, string>(ToolEnvironment ?? new Dictionary<string, string>());
        // Windows takes the word "installer" in the description of hdl_dump for a setup program and refuses to start it without a question.
        if (OperatingSystem.IsWindows()) environment["__COMPAT_LAYER"] = "RunAsInvoker";
        var options = new ToolRunOptions
        {
            WorkingDirectory = folder,
            LogOutput = false,
            Environment = environment,
            RequestStop = ProcessControl.Interrupt,
            OnLine = line => Follow(line, operation),
        };
        ProcessControl.AllowInterrupt();
        operation.Log(T($"hdl_dump {HdlDump.NameOf(command)} {string.Join(' ', arguments)}"));
        DriveGuard.Require(system, drive);
        var run = await ExternalTool.Bundled("hdl_dump").RunAsync([HdlDump.NameOf(command), drive.Device.HdlDumpName, .. arguments], operation, options).ConfigureAwait(false);
        return run.Succeeded ? run : throw new UserException(HdlDump.DescribeError(run, command).TrimEnd());
    });

    public Task<string> PfsShellAsync(Ps2Drive drive, IReadOnlyList<ShellStep> steps, string folder, Operation operation) => RunAsync(operation, async () =>
    {
        foreach (var step in steps) CheckStep(step);
        if (steps.FirstOrDefault(s => s.Status is not null) is { } first && steps.All(s => s.Size == 0)) operation.Begin(first.Status!);
        RequireNoMounts();
        DriveGuard.Require(system, drive);
        return await PfsShell.RunAsync(drive.Device.Path, steps, folder, operation).ConfigureAwait(false);
    });

    public Task RenameAsync(Ps2Drive drive, string partition, string newName, Operation operation) => RunAsync(operation, async () =>
    {
        operation.Begin(T($"Renaming {partition}"));
        RequireNoMounts();
        DriveGuard.Require(system, drive);
        var table = ReadTable(drive, operation);
        if (table.HasUnfinishedChange)
        {
            // Opening the drive with pfsshell finishes a change that was interrupted.
            await PfsShell.RunAsync(drive.Device.Path, [], Path.GetTempPath(), operation).ConfigureAwait(false);
            table = ReadTable(drive, operation);
        }
        using var raw = system.Open(drive.Device, writable: true);
        ApaEditor.Rename(raw, table, partition, newName);
        operation.Log(T($"{partition} is now {newName}."));
        return true;
    });

    public Task SetGameTitleAsync(Ps2Drive drive, string partition, string title, Operation operation) => RunAsync(operation, () =>
    {
        RequireNoMounts();
        DriveGuard.Require(system, drive);
        var found = ReadTable(drive, operation).Find(partition) ?? throw new UserException(T($"There is no partition with the name {partition}."));
        using var raw = system.Open(drive.Device, writable: true);
        HdlGameHeader.WriteTitle(raw, found.Start, title);
        return Task.FromResult(true);
    });

    public Task<NetworkState> ReadNetworkAsync(Operation operation) => RunAsync(operation, () => network is null ? Task.FromResult(new NetworkState()) : network.ReadStateAsync(operation));

    public Task<NetworkMapping> ConnectNetworkAsync(string host, Operation operation) => RunAsync(operation, () => RequireNetwork().ConnectAsync(host, operation));

    public Task DisconnectNetworkAsync(NetworkMapping mapping, Operation operation) => RunAsync(operation, async () =>
    {
        await CloseMountsAsync(operation).ConfigureAwait(false);
        if (system.Find(mapping.DevicePath) is { } drive && DriveGuard.Check(system, drive).Drive is not null)
        {
            using var raw = system.Open(drive, writable: true);
            raw.Flush();
        }
        await RequireNetwork().DisconnectAsync(mapping, operation).ConfigureAwait(false);
        return true;
    });

    public Task InstallNetworkDriverAsync(Operation operation) => RunAsync(operation, async () =>
    {
        await RequireNetwork().InstallDriverAsync(operation).ConfigureAwait(false);
        return true;
    });

    public Task MountAsync(Ps2Drive drive, string partition, string target, Operation operation) => RunAsync(operation, async () =>
    {
        DriveGuard.Require(system, drive);
        if (mounts.Any(m => m.Partition == partition)) throw new UserException(T($"{partition} is already open."));
        // pfsfuse keeps parts of the partition table in memory. Two of them would overwrite the changes of each other.
        RequireNoMounts();
        mounts.Add(await PartitionMount.OpenAsync(drive.Device.Path, partition, target, operation).ConfigureAwait(false));
        return true;
    });

    public Task UnmountAsync(string target, Operation operation) => RunAsync(operation, async () =>
    {
        if (mounts.FirstOrDefault(m => m.Target == target) is not { } mount) return true;
        await mount.CloseAsync(operation).ConfigureAwait(false);
        mounts.Remove(mount);
        return true;
    });

    public async ValueTask DisposeAsync()
    {
        await gate.WaitAsync().ConfigureAwait(false);
        foreach (var mount in mounts) await mount.DisposeAsync().ConfigureAwait(false);
        mounts.Clear();
        gate.Release();
    }

    /// <summary>The last barrier for system partitions, whatever the caller asked for.</summary>
    internal static void CheckStep(ShellStep step)
    {
        if (step.Verb == ShellVerb.RemovePartition && PartitionNames.IsSystem(step.Arguments[0])) throw new UserException(T($"{step.Arguments[0]} belongs to the console and cannot be deleted."));
        if (step.Verb != ShellVerb.MakePartition) return;
        if (PartitionNames.Check(step.Arguments[0]) is { } problem) throw new UserException(problem);
        // Newer versions of pfsshell also create smaller parts. hdl_dump and the console then take the whole table for damaged.
        if (!int.TryParse(step.Arguments[1].TrimEnd('M'), out int size) || size <= 0 || size % 128 != 0) throw new UserException(T("The size of a partition has to be a multiple of 128 MB."));
    }

    /// <summary>Windows allows links only with administrator rights, which this process has when it can open the drive.</summary>
    private static void CreateLink(string folder, string target)
    {
        try { File.CreateSymbolicLink(Path.Combine(folder, "image" + Path.GetExtension(target)), target); }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { throw new UserException(T($"The path {target} has characters that hdl_dump cannot read. Rename the file and its folders, or move the file."), ex); }
    }

    private static void Follow(string line, Operation operation)
    {
        if (HdlDump.ParseProgress(line) is not { } progress) { operation.Log(line); return; }
        string text = progress.Remaining.Length > 0 ? ListOf([T("Writing the game"), T($"{progress.Remaining} left"), T($"{progress.Speed} MB/s")]) : T("Writing the game");
        // A cancellation is passed on as a key press, so the program can end between two blocks.
        try { operation.Report(progress.Percent, 100, text); }
        catch (OperationCanceledException) { /* hdl_dump is stopping. */ }
    }

    private ApaTable ReadTable(Ps2Drive drive, Operation operation, bool withTitles = false)
    {
        using var raw = system.Open(drive.Device, writable: false);
        return ApaTable.Read(raw, drive.Device.Size, operation, withTitles);
    }

    private void RequireNoMounts()
    {
        if (mounts.FirstOrDefault() is { } mount) throw new UserException(T($"{mount.Partition} is open at {mount.Target}. Close it first, otherwise changes could be lost."));
    }

    private async Task CloseMountsAsync(Operation operation)
    {
        foreach (var mount in mounts.ToList())
        {
            await mount.CloseAsync(operation).ConfigureAwait(false);
            mounts.Remove(mount);
        }
    }

    private INetworkDrive RequireNetwork() => network ?? throw new UserException(T("This system has no driver for network block devices. Connect the drive directly to the computer."));

    private async Task<T> RunAsync<T>(Operation operation, Func<Task<T>> work)
    {
        await gate.WaitAsync(operation.Token).ConfigureAwait(false);
        try { return await work().ConfigureAwait(false); }
        finally { gate.Release(); }
    }
}
