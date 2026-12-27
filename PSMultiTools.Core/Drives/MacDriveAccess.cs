using System.Globalization;
using System.Runtime.InteropServices;
using System.Runtime.Versioning;
using System.Xml;
using System.Xml.Linq;
using Microsoft.Win32.SafeHandles;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.External;

namespace PSMultiTools.Core.Drives;

/// <summary>Drives on macOS. The list comes from diskutil, writing needs an administrator.</summary>
internal sealed partial class MacDriveAccess : IDriveAccess
{
    public bool HasRights => Environment.IsPrivilegedProcess;

    public async Task<IReadOnlyList<UsbDrive>> ListAsync(CancellationToken token)
    {
        var drives = new List<UsbDrive>();
        foreach (var (name, volumes) in ParseList(await RunAsync(token, "list", "-plist", "external", "physical").ConfigureAwait(false)))
            if (ParseInfo(await RunAsync(token, "info", "-plist", name).ConfigureAwait(false), volumes) is { } drive) drives.Add(drive);
        return drives;
    }

    [SupportedOSPlatform("macos")]
    public async Task<IOpenDrive> OpenAsync(UsbDrive drive, Operation operation)
    {
        var run = await Diskutil().RunAsync(["unmountDisk", drive.Path], operation).ConfigureAwait(false);
        if (!run.Succeeded) throw new UserException(T($"{drive.Name} could not be unmounted. Close the programs that use it and try again. {run.LastLine}"));
        // The raw device is much faster than the one with buffers.
        int file = open(drive.Path.Replace("/dev/disk", "/dev/rdisk", StringComparison.Ordinal), ReadWrite | CloseOnExec);
        if (file < 0) throw new UserException(T($"{drive.Name} could not be opened for writing. {Marshal.GetPInvokeErrorMessage(Marshal.GetLastPInvokeError())}."));
        return new OpenDrive(new SafeFileHandle(file, ownsHandle: true));
    }

    /// <summary>Names of the external drives with their volumes from "diskutil list -plist external physical".</summary>
    internal static IReadOnlyList<(string Name, IReadOnlyList<DriveVolume> Volumes)> ParseList(string plist)
    {
        if (Dictionary(plist).GetValueOrDefault("AllDisksAndPartitions") is not { } disks) return [];
        var list = new List<(string, IReadOnlyList<DriveVolume>)>();
        foreach (var disk in disks.Elements("dict").Select(Read))
        {
            string name = Text(disk, "DeviceIdentifier");
            if (name.Length == 0) continue;
            var parts = (disk.GetValueOrDefault("Partitions")?.Elements("dict").Select(Read) ?? []).Prepend(disk);
            list.Add((name, [.. parts.Select(p => (Mount: Text(p, "MountPoint"), Label: Text(p, "VolumeName"), Device: Text(p, "DeviceIdentifier")))
                .Where(p => p.Mount.Length > 0 || p.Label.Length > 0).Select(p => new DriveVolume("/dev/" + p.Device, p.Mount.Length > 0 ? [p.Mount] : [], p.Label))]));
        }
        return list;
    }

    /// <summary>One drive from "diskutil info -plist disk4". Null when it is not a removable USB drive or when the system runs from it.</summary>
    internal static UsbDrive? ParseInfo(string plist, IReadOnlyList<DriveVolume> volumes)
    {
        var info = Dictionary(plist);
        bool removable = IsTrue(info, "RemovableMedia") || IsTrue(info, "Removable");
        if (Text(info, "BusProtocol") != "USB" || IsTrue(info, "Internal") || !removable || !IsTrue(info, "WholeDisk") || Text(info, "VirtualOrPhysical") == "Virtual") return null;
        if (volumes.SelectMany(v => v.MountPoints).Any(m => !m.StartsWith("/Volumes/", StringComparison.Ordinal))) return null;
        long size = Number(info, "TotalSize") is > 0 and var total ? total : Number(info, "Size");
        if (size <= 0 || (info.ContainsKey("WritableMedia") && !IsTrue(info, "WritableMedia"))) return null;
        string name = Text(info, "MediaName") is { Length: > 0 } media ? media : Text(info, "IORegistryEntryName");
        return new UsbDrive
        {
            Path = Text(info, "DeviceNode"), Name = name.Length > 0 ? name : T("USB drive"), Serial = Text(info, "DiskUUID"), Size = size,
            SectorSize = (int)Math.Max(512, Number(info, "DeviceBlockSize")), Volumes = volumes,
        };
    }

    private static ExternalTool Diskutil() => ExternalTool.OnSystem("diskutil") ?? throw new UserException(T("The program diskutil is missing."));

    private static async Task<string> RunAsync(CancellationToken token, params string[] arguments)
        => (await Diskutil().RunCheckedAsync(arguments, new Operation(token: token), new ToolRunOptions { LogOutput = false }).ConfigureAwait(false)).Output;

    private static Dictionary<string, XElement> Dictionary(string plist)
    {
        try
        {
            // The document names a definition on a web server, which must not be loaded.
            using var reader = XmlReader.Create(new StringReader(plist), new XmlReaderSettings { DtdProcessing = DtdProcessing.Ignore, XmlResolver = null });
            return XDocument.Load(reader).Root?.Element("dict") is { } root ? Read(root) : [];
        }
        catch (XmlException ex) { throw new UserException(T("The answer from diskutil cannot be read."), ex); }
    }

    /// <summary>Keys and values follow each other as elements.</summary>
    private static Dictionary<string, XElement> Read(XElement dictionary)
    {
        var values = new Dictionary<string, XElement>();
        foreach (var key in dictionary.Elements("key")) if (key.ElementsAfterSelf().FirstOrDefault() is { } value) values[key.Value] = value;
        return values;
    }

    private static string Text(Dictionary<string, XElement> values, string key) => values.GetValueOrDefault(key)?.Value.Trim() ?? "";

    private static bool IsTrue(Dictionary<string, XElement> values, string key) => values.GetValueOrDefault(key)?.Name.LocalName == "true";

    private static long Number(Dictionary<string, XElement> values, string key) => long.TryParse(Text(values, key), NumberStyles.None, CultureInfo.InvariantCulture, out long number) ? number : 0;

    /// <summary>An open raw device. It has no cache, so the comparison reads from the drive.</summary>
    [SupportedOSPlatform("macos")]
    private sealed class OpenDrive(SafeFileHandle drive) : IOpenDrive
    {
        public void Write(long position, ReadOnlySpan<byte> data) => RandomAccess.Write(drive, data, position);

        public void Read(long position, Span<byte> data) => UnixDrive.Read(drive, position, data);

        /// <summary>Raw devices do not know every way of flushing. Nothing is waiting in memory there, so an error does not matter.</summary>
        public void Flush() => fsync(drive);

        public void Refresh() { }

        public void Dispose() => drive.Dispose();
    }

    private const int ReadWrite = 2, CloseOnExec = 0x1000000;

    [LibraryImport("libc", StringMarshalling = StringMarshalling.Utf8, SetLastError = true)]
    private static partial int open(string path, int flags);

    [LibraryImport("libc", SetLastError = true)]
    private static partial int fsync(SafeFileHandle file);
}
