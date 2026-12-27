using System.Globalization;
using System.Runtime.InteropServices;
using System.Runtime.Versioning;
using System.Text.Json;
using Microsoft.Win32.SafeHandles;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.External;

namespace PSMultiTools.Core.Drives;

/// <summary>Drives on FreeBSD. Its Linux layer has no /sys/block, so the facts come from the programs of FreeBSD. Writing needs root.</summary>
internal sealed partial class FreeBsdDriveAccess : IDriveAccess
{
    /// <summary>Where users mount their drives. A drive that is mounted anywhere else belongs to the system and is not offered.</summary>
    private static readonly string[] UserPlaces = ["/media/", "/mnt/", "/run/media/", "/var/run/media/"];

    public bool HasRights => Environment.IsPrivilegedProcess;

    public async Task<IReadOnlyList<UsbDrive>> ListAsync(CancellationToken token)
    {
        string disks = await RunAsync("/sbin/geom", ["disk", "list"], token).ConfigureAwait(false);
        // The Linux layer has a "df" of its own that hides the one of FreeBSD, but it has no "mount" at this place.
        string mounts = await RunAsync("/sbin/mount", ["--libxo", "json"], token).ConfigureAwait(false);
        string labels = await RunAsync("/sbin/geom", ["label", "status", "-s"], token).ConfigureAwait(false);
        string flags = await RunAsync("/sbin/sysctl", ["kern.cam.da"], token).ConfigureAwait(false);
        return Parse(disks, mounts, labels, flags);
    }

    [SupportedOSPlatform("linux")]
    public async Task<IOpenDrive> OpenAsync(UsbDrive drive, Operation operation)
    {
        foreach (string place in drive.MountPoints)
        {
            var umount = ExternalTool.At("/sbin/umount");
            var run = await umount.RunAsync([place], operation, new ToolRunOptions { LogOutput = false }).ConfigureAwait(false);
            // The desktop watches every drive that it shows and keeps it in use. Nothing can get lost by force, because the drive is erased anyway.
            if (!run.Succeeded) run = await umount.RunAsync(["-f", place], operation).ConfigureAwait(false);
            if (!run.Succeeded) throw new UserException(T($"{place} could not be unmounted. Close the programs that use it and try again. {run.LastLine}"));
            operation.Log(T($"{place} was unmounted."));
        }
        // FreeBSD itself refuses to open a drive for writing while a part of it is mounted.
        int file = open(drive.Path, ReadWrite | CloseOnExec);
        if (file < 0) throw new UserException(T($"{drive.Name} could not be opened for writing. {Marshal.GetPInvokeErrorMessage(Marshal.GetLastPInvokeError())}."));
        return new OpenDrive(new SafeFileHandle(file, ownsHandle: true));
    }

    /// <param name="disks">Answer of "geom disk list".</param>
    /// <param name="mounts">Answer of "mount --libxo json". The usual text of the programs does not mark spaces in names.</param>
    /// <param name="labels">Answer of "geom label status -s": "msdosfs/STICK N/A da1s1". Drives are often mounted by their label.</param>
    /// <param name="flags">Answer of "sysctl kern.cam.da". USB sticks and card readers have the word PACK_REMOVABLE there.</param>
    internal static IReadOnlyList<UsbDrive> Parse(string disks, string mounts, string labels, string flags)
    {
        var removable = Lines(flags).Where(l => l.Contains(".flags:", StringComparison.Ordinal) && l.Contains("PACK_REMOVABLE", StringComparison.Ordinal))
            .Select(l => "da" + l.Split('.')[3]).ToHashSet(StringComparer.Ordinal);
        var names = Lines(labels).Select(l => l.Split(' ', StringSplitOptions.RemoveEmptyEntries)).Where(p => p.Length >= 3).Select(p => (Label: p[0], Device: p[^1])).ToList();
        var used = ReadMounts(mounts).Where(m => m.Device.StartsWith("/dev/", StringComparison.Ordinal))
            .Select(m => (Device: names.Find(n => n.Label == m.Device["/dev/".Length..]).Device ?? m.Device["/dev/".Length..], m.Folder)).ToList();

        var drives = new List<UsbDrive>();
        foreach (var disk in Blocks(disks))
        {
            string name = disk.GetValueOrDefault("Geom name", "");
            if (!removable.Contains(name) || !TryReadNumber(disk, "Mediasize", out long size) || size <= 0) continue;
            var volumes = names.Where(n => IsPartOf(n.Device, name)).Select(n => (n.Device, Label: n.Label[(n.Label.IndexOf('/') + 1)..]))
                .Concat(used.Where(u => IsPartOf(u.Device, name)).Select(u => (u.Device, Label: ""))).GroupBy(v => v.Device)
                .Select(g => new DriveVolume("/dev/" + g.Key, [.. used.Where(u => u.Device == g.Key).Select(u => u.Folder)], g.Select(v => v.Label).FirstOrDefault(l => l.Length > 0) ?? "")).ToList();
            var folders = volumes.SelectMany(v => v.MountPoints).ToList();
            // "Mode: r1w1e1" counts who uses the drive. When nothing of it is mounted, that is ZFS, swap or an encrypted volume.
            bool isInUse = disk.GetValueOrDefault("Mode", "") is not ("r0w0e0" or "");
            if (folders.Any(f => !IsUserPlace(f)) || (isInUse && folders.Count == 0)) continue;
            string description = disk.GetValueOrDefault("descr", ""), serial = disk.GetValueOrDefault("ident", "");
            drives.Add(new UsbDrive
            {
                Path = "/dev/" + name, Name = description is "" or "(null)" ? T("USB drive") : description, Serial = serial == "(null)" ? "" : serial, Size = size,
                SectorSize = TryReadNumber(disk, "Sectorsize", out long sector) ? (int)Math.Max(512, sector) : 512, Volumes = volumes,
            });
        }
        return drives;
    }

    /// <summary>One group of "key: value" lines for every drive.</summary>
    private static IEnumerable<Dictionary<string, string>> Blocks(string text)
    {
        Dictionary<string, string>? block = null;
        foreach (string line in Lines(text))
        {
            string trimmed = line.Trim();
            if (trimmed.IndexOf(": ", StringComparison.Ordinal) is not (> 0 and var colon)) continue;
            string key = trimmed[..colon], value = trimmed[(colon + 2)..].Trim();
            if (key == "Geom name")
            {
                if (block is not null) yield return block;
                block = [];
            }
            block?.TryAdd(key, value);
        }
        if (block is not null) yield return block;
    }

    private static IEnumerable<string> Lines(string text) => text.Split('\n', StringSplitOptions.RemoveEmptyEntries).Select(l => l.TrimEnd('\r'));

    /// <summary>da1, da1s1, da1p2 and da1s1a belong to da1, but da10 does not.</summary>
    private static bool IsPartOf(string device, string drive) => device.StartsWith(drive, StringComparison.Ordinal) && (device.Length == drive.Length || !char.IsAsciiDigit(device[drive.Length]));

    private static bool IsUserPlace(string place) => place == "/mnt" || UserPlaces.Any(p => place.StartsWith(p, StringComparison.Ordinal));

    private static List<(string Device, string Folder)> ReadMounts(string json)
    {
        try
        {
            using var document = JsonDocument.Parse(json);
            return [.. document.RootElement.GetProperty("mount").GetProperty("mounted").EnumerateArray()
                .Select(m => (m.GetProperty("special").GetString() ?? "", m.GetProperty("node").GetString() ?? ""))];
        }
        // Without this list a drive of the running system could be offered.
        catch (Exception ex) when (ex is JsonException or KeyNotFoundException or InvalidOperationException) { throw new UserException(T("The list of the mounted drives cannot be read."), ex); }
    }

    /// <summary>Reads the first number of "67108864 (64M)".</summary>
    private static bool TryReadNumber(Dictionary<string, string> values, string key, out long number)
        => long.TryParse(values.GetValueOrDefault(key, "").Split(' ')[0], NumberStyles.None, CultureInfo.InvariantCulture, out number);

    private static async Task<string> RunAsync(string program, string[] arguments, CancellationToken token)
        => (await ExternalTool.At(program).RunCheckedAsync(arguments, new Operation(token: token), new ToolRunOptions { LogOutput = false }).ConfigureAwait(false)).Output;

    /// <summary>An open drive. FreeBSD keeps nothing of it in memory, so the comparison reads from the drive.</summary>
    [SupportedOSPlatform("linux")]
    private sealed class OpenDrive(SafeFileHandle drive) : IOpenDrive
    {
        public void Write(long position, ReadOnlySpan<byte> data) => RandomAccess.Write(drive, data, position);

        public void Read(long position, Span<byte> data) => UnixDrive.Read(drive, position, data);

        public void Flush() => fsync(drive);

        /// <summary>FreeBSD reads the partitions again as soon as the drive is closed.</summary>
        public void Refresh() { }

        public void Dispose() => drive.Dispose();
    }

    private const int ReadWrite = 2, CloseOnExec = 0x80000;

    [LibraryImport("libc", StringMarshalling = StringMarshalling.Utf8, SetLastError = true)]
    private static partial int open(string path, int flags);

    [LibraryImport("libc", SetLastError = true)]
    private static partial int fsync(SafeFileHandle file);
}
