using System.Text.RegularExpressions;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.External;

namespace PSMultiTools.Core.Ps3;

/// <summary>A disc image that is mounted as drive or folder.</summary>
/// <param name="Folder">Root folder of the disc.</param>
/// <param name="Image">The image file.</param>
/// <param name="Device">Device of the system, "" on Windows.</param>
public sealed record MountedDisc(string Folder, string Image, string Device);

/// <summary>Mounts disc images with the programs of the operating system, for emulators that only read folders.</summary>
public static partial class DiscMounter
{
    /// <summary>The path goes through a variable, because names of backups contain quotes and brackets.</summary>
    private const string PathVariable = "PSMT_IMAGE";
    private const string MountScript = """
        $image = Mount-DiskImage -ImagePath $env:PSMT_IMAGE -PassThru -ErrorAction Stop
        for ($i = 0; $i -lt 40; $i++) {
            $letter = ($image | Get-Volume -ErrorAction SilentlyContinue).DriveLetter
            if ($letter) { "DRIVE=$letter"; break }
            Start-Sleep -Milliseconds 250
        }
        """;
    private const string EjectScript = "Dismount-DiskImage -ImagePath $env:PSMT_IMAGE -ErrorAction Stop | Out-Null";

    public static async Task<MountedDisc> MountAsync(string image, Operation operation)
    {
        operation.Begin(T($"Mounting {Path.GetFileName(image)}"));
        MountedDisc? disc;
        if (OperatingSystem.IsWindows()) disc = ParseWindows((await PowerShellAsync(MountScript, image, operation).ConfigureAwait(false)).Output, image);
        else if (OperatingSystem.IsMacOS()) disc = ParseMac((await RunAsync("hdiutil", ["attach", "-nobrowse", "-readonly", image], operation).ConfigureAwait(false)).Output, image);
        else
        {
            string device = ParseLoopDevice((await RunAsync("udisksctl", ["loop-setup", "-r", "-f", image], operation).ConfigureAwait(false)).Output) ?? throw Failed(image, null);
            var run = await RunAsync("udisksctl", ["mount", "-b", device], operation).ConfigureAwait(false);
            disc = ParseMountPoint(run.Output) is { } folder ? new MountedDisc(folder, image, device) : null;
        }
        return disc ?? throw Failed(image, null);
    }

    public static async Task EjectAsync(MountedDisc disc)
    {
        if (OperatingSystem.IsWindows()) await PowerShellAsync(EjectScript, disc.Image, Operation.None).ConfigureAwait(false);
        else if (OperatingSystem.IsMacOS()) await RunAsync("hdiutil", ["detach", disc.Folder], Operation.None).ConfigureAwait(false);
        else
        {
            await RunAsync("udisksctl", ["unmount", "-b", disc.Device], Operation.None).ConfigureAwait(false);
            await RunAsync("udisksctl", ["loop-delete", "-b", disc.Device], Operation.None).ConfigureAwait(false);
        }
    }

    internal static MountedDisc? ParseWindows(string output, string image)
        => DriveLetter().Match(output) is { Success: true } match ? new MountedDisc(match.Groups[1].Value + ":\\", image, "") : null;

    /// <summary>The last column of hdiutil is the folder: "/dev/disk4     	               	/Volumes/PS3VOLUME".</summary>
    internal static MountedDisc? ParseMac(string output, string image)
        => MacVolume().Match(output) is { Success: true } match ? new MountedDisc(match.Groups[2].Value.TrimEnd(), image, match.Groups[1].Value) : null;

    /// <summary>"Mapped file /home/x/Game.iso as /dev/loop0."</summary>
    internal static string? ParseLoopDevice(string output) => LoopDevice().Match(output) is { Success: true } match ? match.Groups[1].Value : null;

    /// <summary>"Mounted /dev/loop0 at /run/media/x/PS3VOLUME."</summary>
    internal static string? ParseMountPoint(string output) => MountPoint().Match(output) is { Success: true } match ? match.Groups[1].Value : null;

    private static Task<ToolRun> PowerShellAsync(string script, string image, Operation operation)
        => RunAsync(ExternalTool.At(Path.Combine(Environment.SystemDirectory, "WindowsPowerShell", "v1.0", "powershell.exe")),
            ["-NoProfile", "-NonInteractive", "-Command", script], image, operation, new() { [PathVariable] = image });

    private static Task<ToolRun> RunAsync(string program, string[] arguments, Operation operation)
    {
        var tool = ExternalTool.OnSystem(program)
            ?? throw new UserException(T($"The system program {program} is missing, so the image cannot be mounted. Extract the image and start the game from the folder."));
        return RunAsync(tool, arguments, arguments[^1], operation, []);
    }

    private static async Task<ToolRun> RunAsync(ExternalTool tool, string[] arguments, string image, Operation operation, Dictionary<string, string> variables)
    {
        var options = new ToolRunOptions { WorkingDirectory = Path.GetTempPath(), LogOutput = false, Environment = variables };
        var run = await tool.RunAsync(arguments, operation, options).ConfigureAwait(false);
        return run.Succeeded ? run : throw Failed(image, run.LastLine);
    }

    private static UserException Failed(string image, string? reason)
    {
        if (string.IsNullOrEmpty(reason)) reason = T("The system reported no drive.");
        return new UserException(T($"{Path.GetFileName(image)} could not be mounted. {reason} Extract the image and start the game from the folder instead."));
    }

    [GeneratedRegex("DRIVE=([A-Z])", RegexOptions.IgnoreCase)]
    private static partial Regex DriveLetter();

    [GeneratedRegex(@"^(/dev/\S+)\s.*?(/Volumes/.+)$", RegexOptions.Multiline)]
    private static partial Regex MacVolume();

    [GeneratedRegex(@" as (/dev/\w+)")]
    private static partial Regex LoopDevice();

    [GeneratedRegex(@"^Mounted \S+ at (.+?)\.?\s*$", RegexOptions.Multiline)]
    private static partial Regex MountPoint();
}
