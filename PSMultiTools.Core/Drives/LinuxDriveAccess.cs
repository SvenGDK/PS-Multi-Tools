using System.Globalization;
using System.Runtime.InteropServices;
using System.Runtime.Versioning;
using System.Text.Json;
using Microsoft.Win32.SafeHandles;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.External;

namespace PSMultiTools.Core.Drives;

/// <summary>Drives on Linux. The list comes from lsblk, writing needs root.</summary>
internal sealed partial class LinuxDriveAccess : IDriveAccess
{
    private static readonly string[] Columns = ["PATH", "NAME", "TYPE", "TRAN", "RM", "RO", "SIZE", "LOG-SEC", "VENDOR", "MODEL", "SERIAL", "LABEL", "MOUNTPOINT"];

    /// <summary>Where the desktop and users mount their drives. A drive that is mounted anywhere else belongs to the system and is not offered.</summary>
    private static readonly string[] UserPlaces = ["/media/", "/run/media/", "/mnt/"];

    public bool HasRights => Environment.IsPrivilegedProcess;

    public async Task<IReadOnlyList<UsbDrive>> ListAsync(CancellationToken token)
    {
        var lsblk = ExternalTool.OnSystem("lsblk") ?? throw new UserException(T("The program lsblk is missing. It belongs to the package util-linux."));
        var run = await lsblk.RunCheckedAsync(["-J", "-b", "-o", string.Join(',', Columns)], new Operation(token: token), new ToolRunOptions { LogOutput = false }).ConfigureAwait(false);
        return Parse(run.Output);
    }

    [SupportedOSPlatform("linux")]
    public async Task<IOpenDrive> OpenAsync(UsbDrive drive, Operation operation)
    {
        var umount = ExternalTool.OnSystem("umount") ?? throw new UserException(T("The program umount is missing."));
        foreach (string place in drive.MountPoints)
        {
            var run = await umount.RunAsync([place], operation).ConfigureAwait(false);
            if (!run.Succeeded) throw new UserException(T($"{place} could not be unmounted. Close the programs that use it and try again. {run.LastLine}"));
            operation.Log(T($"{place} was unmounted."));
        }
        // With O_EXCL the system refuses drives that are still in use, for example by an encrypted partition.
        int file = open(drive.Path, ReadWrite | Exclusive | CloseOnExec);
        if (file < 0) throw new UserException(T($"{drive.Name} could not be opened for writing. {Marshal.GetPInvokeErrorMessage(Marshal.GetLastPInvokeError())}."));
        return new OpenDrive(new SafeFileHandle(file, ownsHandle: true));
    }

    /// <summary>Reads the JSON output of lsblk. Older versions write numbers and truth values as text.</summary>
    internal static IReadOnlyList<UsbDrive> Parse(string json)
    {
        var drives = new List<UsbDrive>();
        using var document = JsonDocument.Parse(json);
        foreach (var device in document.RootElement.GetProperty("blockdevices").EnumerateArray())
        {
            if (Text(device, "type") != "disk" || Text(device, "tran") != "usb" || !IsSet(device, "rm") || IsSet(device, "ro")) continue;
            var volumes = Volumes(device).ToList();
            if (Number(device, "size") is not (> 0 and var size) || !volumes.SelectMany(v => v.MountPoints).All(IsUserPlace)) continue;
            string name = string.Join(' ', new[] { Text(device, "vendor"), Text(device, "model") }.Where(t => t.Length > 0));
            drives.Add(new UsbDrive
            {
                Path = Text(device, "path") is { Length: > 0 } path ? path : "/dev/" + Text(device, "name"), Name = name.Length > 0 ? name : T("USB drive"), Serial = Text(device, "serial"),
                Size = size, SectorSize = (int)Math.Max(512, Number(device, "log-sec")), Volumes = volumes,
            });
        }
        return drives;
    }

    /// <summary>The drive itself, its partitions and what is built on them, such as encrypted volumes.</summary>
    private static IEnumerable<DriveVolume> Volumes(JsonElement device)
    {
        string mount = Text(device, "mountpoint"), label = Text(device, "label");
        if (mount.Length > 0 || label.Length > 0) yield return new DriveVolume(Text(device, "path"), mount.Length > 0 ? [mount] : [], label);
        if (!device.TryGetProperty("children", out var children) || children.ValueKind != JsonValueKind.Array) yield break;
        foreach (var child in children.EnumerateArray())
            foreach (var volume in Volumes(child)) yield return volume;
    }

    private static bool IsUserPlace(string place) => place == "/mnt" || UserPlaces.Any(p => place.StartsWith(p, StringComparison.Ordinal));

    private static string Text(JsonElement device, string name) => device.TryGetProperty(name, out var value) && value.ValueKind is not (JsonValueKind.Null or JsonValueKind.Undefined) ? value.ToString().Trim() : "";

    private static long Number(JsonElement device, string name) => long.TryParse(Text(device, name), NumberStyles.None, CultureInfo.InvariantCulture, out long number) ? number : 0;

    private static bool IsSet(JsonElement device, string name) => Text(device, name) is "1" or "True" or "true";

    /// <summary>An open block device.</summary>
    [SupportedOSPlatform("linux")]
    private sealed class OpenDrive(SafeFileHandle drive) : IOpenDrive
    {
        public void Write(long position, ReadOnlySpan<byte> data) => RandomAccess.Write(drive, data, position);

        public void Read(long position, Span<byte> data) => UnixDrive.Read(drive, position, data);

        public void Flush()
        {
            RandomAccess.FlushToDisk(drive);
            // Without this the kernel would answer the comparison from its memory.
            if (ioctl(drive, FlushBuffers, 0) != 0) throw new IOException(T($"The cache of the drive could not be emptied. {Marshal.GetPInvokeErrorMessage(Marshal.GetLastPInvokeError())}."));
        }

        public void Refresh() => ioctl(drive, ReadPartitions, 0);

        public void Dispose() => drive.Dispose();
    }

    private const int ReadWrite = 2, Exclusive = 0x80, CloseOnExec = 0x80000;
    private const nuint FlushBuffers = 0x1261, ReadPartitions = 0x125F;

    [LibraryImport("libc", StringMarshalling = StringMarshalling.Utf8, SetLastError = true)]
    private static partial int open(string path, int flags);

    [LibraryImport("libc", SetLastError = true)]
    private static partial int ioctl(SafeFileHandle file, nuint request, nint argument);
}
