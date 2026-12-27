using System.Text.RegularExpressions;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.External;

namespace PSMultiTools.Core.Psx.Drives;

/// <summary>Version of the Dokan driver, which pfsfuse needs on Windows.</summary>
public sealed record DokanState(string Library, string Driver)
{
    public bool IsInstalled => Driver.Length > 0;
}

/// <summary>Shows a partition as a drive or folder of the computer with pfsfuse. The program runs as long as the partition is open.</summary>
public sealed partial class PartitionMount : IAsyncDisposable
{
    public const string DokanPage = "https://github.com/dokan-dev/dokany/releases";
    private readonly Task<ToolRun> running;
    private readonly CancellationTokenSource stop;

    private PartitionMount(Task<ToolRun> running, CancellationTokenSource stop, string partition, string target) => (this.running, this.stop, Partition, Target) = (running, stop, partition, target);

    public string Partition { get; }

    /// <summary>Drive letter ("P:") or folder.</summary>
    public string Target { get; }

    /// <summary>Drive letters nobody uses, from the end of the alphabet.</summary>
    public static IReadOnlyList<string> FreeLetters()
    {
        var used = DriveInfo.GetDrives().Select(d => char.ToUpperInvariant(d.Name[0])).ToHashSet();
        return [.. Enumerable.Range(0, 23).Select(i => (char)('Z' - i)).Where(c => !used.Contains(c)).Select(c => c + ":")];
    }

    /// <summary>Arguments of pfsfuse. The name of the volume helps to find it in the file manager.</summary>
    internal static IReadOnlyList<string> Arguments(string device, string partition, string target)
    {
        List<string> arguments = [$"--partition={partition}", device, OperatingSystem.IsWindows() ? target.TrimEnd(':') : target];
        // The driver of Windows and macOS shows the name. "allow_other" lets the user see the files although root has opened them.
        if (!OperatingSystem.IsLinux()) arguments.AddRange(["-o", $"volname={partition}"]);
        // Without this name pfsfuse reports its own path as the file system, which is too long for some programs.
        if (OperatingSystem.IsWindows()) arguments.AddRange(["-o", "fsname=PFS"]);
        if (!OperatingSystem.IsWindows()) arguments.AddRange(["-f", "-o", "allow_other"]);
        return arguments;
    }

    /// <summary>Starts pfsfuse and waits until the files are visible.</summary>
    public static async Task<PartitionMount> OpenAsync(string device, string partition, string target, Operation operation)
    {
        operation.Begin(T($"Opening {partition}"));
        if (OperatingSystem.IsWindows() && !(await ReadDokanAsync(operation).ConfigureAwait(false)).IsInstalled) throw new UserException(T($"The Dokan driver is not installed. Windows needs it to show the partition as a drive. Get it from {DokanPage}."));
        if (!OperatingSystem.IsWindows()) Folders.Create(target);
        var stop = new CancellationTokenSource();
        var running = ExternalTool.Bundled("pfsfuse").RunAsync(Arguments(device, partition, target), new Operation(token: stop.Token));
        for (var end = DateTime.UtcNow.AddSeconds(30); DateTime.UtcNow < end;)
        {
            if (await Task.WhenAny(running, Task.Delay(300, CancellationToken.None)).ConfigureAwait(false) == running)
                throw new UserException(Sentences(T($"{partition} could not be opened."), (await running.ConfigureAwait(false)).LastLine));
            if (IsVisible(target)) return new PartitionMount(running, stop, partition, target);
        }
        await stop.CancelAsync().ConfigureAwait(false);
        throw new UserException(T($"{partition} did not appear at {target}."));
    }

    /// <summary>Closes the partition, so all changes are on the drive.</summary>
    public async Task CloseAsync(Operation operation)
    {
        operation.Begin(T($"Closing {Partition}"));
        if (!running.IsCompleted)
        {
            var (tool, arguments) = OperatingSystem.IsWindows() ? (Dokan(), (string[])["/u", Target.TrimEnd(':')])
                : OperatingSystem.IsMacOS() ? (ExternalTool.At("/sbin/umount"), [Target])
                : (ExternalTool.OnSystem("fusermount") ?? ExternalTool.OnSystem("fusermount3") ?? ExternalTool.At("/bin/umount"), ["-u", Target]);
            if (Path.GetFileName(tool.Path) == "umount") arguments = [Target];
            var run = await tool.RunAsync(arguments, operation).ConfigureAwait(false);
            // pfsfuse writes the last changes and ends by itself. Stopping it would lose them.
            if (await Task.WhenAny(running, Task.Delay(TimeSpan.FromSeconds(30), CancellationToken.None)).ConfigureAwait(false) != running)
                throw new UserException(Sentences(T($"{Target} could not be closed. Close all windows and programs that use it and try again."), run.LastLine));
        }
        stop.Dispose();
    }

    public async ValueTask DisposeAsync()
    {
        try { await CloseAsync(Operation.None).ConfigureAwait(false); }
        catch (Exception ex) when (ex is UserException or InvalidOperationException) { AppLog.Error($"{Partition} could not be closed", ex); }
    }

    /// <summary>Version of the installed Dokan library and driver. Empty values when it is not installed.</summary>
    public static async Task<DokanState> ReadDokanAsync(Operation operation)
    {
        var tool = Dokan();
        if (!OperatingSystem.IsWindows() || !tool.Exists || !File.Exists(Path.Combine(Environment.SystemDirectory, "drivers", "dokan2.sys"))) return new DokanState("", "");
        var run = await tool.RunAsync(["/v"], operation, new ToolRunOptions { LogOutput = false }).ConfigureAwait(false);
        return ParseDokan(run.Output);
    }

    /// <summary>"Dokan version : 210" and "Dokan driver version : 0x190".</summary>
    internal static DokanState ParseDokan(string output)
    {
        var library = LibraryLine().Match(output);
        var driver = DriverLine().Match(output);
        return new DokanState(library.Success ? library.Groups[1].Value : "", driver.Success ? driver.Groups[1].Value : "");
    }

    /// <summary>The program of the installed version, else the one in the tools folder.</summary>
    private static ExternalTool Dokan()
    {
        string root = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "Dokan");
        string? installed = Directory.Exists(root) ? FolderTree.Paths(root, "dokanctl.exe").FirstOrDefault() : null;
        return installed is null ? ExternalTool.Bundled("dokanctl") : ExternalTool.At(installed);
    }

    private static bool IsVisible(string target)
    {
        if (OperatingSystem.IsWindows()) return Directory.Exists(target + "\\");
        // A mounted folder has another device than its parent. DriveInfo knows all mount points.
        return DriveInfo.GetDrives().Any(d => d.Name.TrimEnd('/') == target.TrimEnd('/'));
    }

    [GeneratedRegex(@"Dokan version\s*:\s*(\S+)")]
    private static partial Regex LibraryLine();

    [GeneratedRegex(@"Dokan driver version\s*:\s*(0x[0-9A-Fa-f]*[1-9A-Fa-f][0-9A-Fa-f]*|[1-9]\d*)")]
    private static partial Regex DriverLine();
}
