using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Win32.SafeHandles;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Psx.Drives;

/// <summary>
/// Drives of Windows through the storage functions of the system. The devices are opened without read access, which works without
/// administrator rights and touches no data.
/// </summary>
public sealed partial class WindowsDriveSystem : IDriveSystem
{
    private const uint QueryProperty = 0x002D1400;
    private const uint GetGeometry = 0x000700A0;
    private const uint GetLayout = 0x00070050;
    private const uint GetVolumeExtents = 0x00560000;
    private const uint OpenExisting = 3;
    private const uint ShareAll = 7;
    private const string Prefix = "PhysicalDrive";

    public IReadOnlyList<PhysicalDrive> List()
    {
        var volumes = ReadVolumes();
        int[] system = [.. volumes.Where(v => v.IsSystem).SelectMany(v => v.Drives)];
        var drives = new List<PhysicalDrive>();
        foreach (int number in DriveNumbers())
        {
            string path = $@"\\.\{Prefix}{number}";
            using var handle = OpenDevice(path);
            if (handle.IsInvalid) continue;
            var (model, serial, bus) = ParseDescriptor(Control(handle, QueryProperty, new byte[12], 4096));
            drives.Add(new PhysicalDrive
            {
                Path = path,
                Name = T($"drive {number}"),
                Model = model,
                Serial = serial,
                Size = ParseGeometry(Control(handle, GetGeometry, [], 256)),
                Connection = ConnectionOf(bus, model),
                IsSystem = system.Contains(number),
                HasForeignPartitions = CountPartitions(Control(handle, GetLayout, [], 32 << 10)) > 0,
                Volumes = [.. volumes.Where(v => v.Drives.Contains(number)).Select(v => v.Name).Order(StringComparer.OrdinalIgnoreCase)],
            });
        }
        return drives;
    }

    public IRawDrive Open(PhysicalDrive drive, bool writable) => new WindowsRawDrive(drive.Path, writable);

    /// <summary>All drive numbers the system knows. They can have gaps after a drive was removed.</summary>
    private static IEnumerable<int> DriveNumbers()
    {
        char[] names = new char[1 << 16];
        uint length = QueryDosDevice(null, names, (uint)names.Length);
        while (length == 0 && Marshal.GetLastPInvokeError() == 122)
        {
            names = new char[names.Length * 2];
            length = QueryDosDevice(null, names, (uint)names.Length);
        }
        return ParseDriveNumbers(new string(names, 0, (int)length));
    }

    internal static IReadOnlyList<int> ParseDriveNumbers(string deviceNames) => [.. deviceNames.Split('\0')
        .Where(n => n.StartsWith(Prefix, StringComparison.OrdinalIgnoreCase))
        .Select(n => int.TryParse(n.AsSpan(Prefix.Length), System.Globalization.NumberStyles.None, System.Globalization.CultureInfo.InvariantCulture, out int number) ? number : -1)
        .Where(n => n >= 0).Order()];

    /// <summary>Volumes with their drive letters and the drives they are on. Volumes without a letter count, too.</summary>
    private static List<(string Name, bool IsSystem, int[] Drives)> ReadVolumes()
    {
        var result = new List<(string, bool, int[])>();
        string windows = Path.GetPathRoot(Environment.SystemDirectory) ?? @"C:\";
        char[] name = new char[260];
        nint search = FindFirstVolume(name, (uint)name.Length);
        if (search == -1) throw new UserException(T("Windows could not list its volumes. Without this list no drive can be used safely."), new Win32Exception(Marshal.GetLastPInvokeError()));
        try
        {
            do
            {
                string volume = new string(name).Split('\0')[0];
                // The path with the backslash at the end is the root folder, without it the volume itself.
                using var handle = OpenDevice(volume.TrimEnd('\\'));
                if (handle.IsInvalid) continue;
                int[] drives = ParseExtents(Control(handle, GetVolumeExtents, [], 4096));
                string[] letters = MountPoints(volume);
                result.Add((letters.Length > 0 ? string.Join(" ", letters) : T("volume without letter"), letters.Contains(windows, StringComparer.OrdinalIgnoreCase), drives));
            } while (FindNextVolume(search, name, (uint)name.Length));
        }
        finally { FindVolumeClose(search); }
        if (!result.Any(v => v.Item2)) throw new UserException(T("The Windows drive could not be determined. Without it no drive can be used safely."));
        return result;
    }

    private static string[] MountPoints(string volume)
    {
        char[] names = new char[4096];
        return GetVolumePathNamesForVolumeName(volume, names, (uint)names.Length, out uint length) ? new string(names, 0, (int)Math.Min(length, names.Length)).Split('\0', StringSplitOptions.RemoveEmptyEntries) : [];
    }

    // --- Answers of the driver ---

    /// <summary>STORAGE_DEVICE_DESCRIPTOR: offsets of the texts for vendor, model and serial number.</summary>
    internal static (string Model, string Serial, int Bus) ParseDescriptor(ReadOnlySpan<byte> data)
    {
        if (data.Length < 0x24) return ("", "", 0);
        string vendor = Text(data, 0x0C), product = Text(data, 0x10), serial = Text(data, 0x18);
        return ($"{vendor} {product}".Trim(), serial, (int)data.U32Le(0x1C));

        static string Text(ReadOnlySpan<byte> data, int field)
        {
            uint offset = data.U32Le(field);
            return offset is 0 or uint.MaxValue || offset >= data.Length ? "" : data.ZeroTerminated((int)offset, 256, Encoding.ASCII).Trim();
        }
    }

    /// <summary>DISK_GEOMETRY_EX: the size follows after the 24 bytes of the geometry.</summary>
    internal static long ParseGeometry(ReadOnlySpan<byte> data) => data.Length < 32 ? 0 : (long)data.U64Le(24);

    /// <summary>DRIVE_LAYOUT_INFORMATION_EX: number of partitions of a computer. An unknown format gives 0.</summary>
    internal static int CountPartitions(ReadOnlySpan<byte> data)
    {
        const int Entries = 48, EntrySize = 144, Raw = 2, Gpt = 1;
        if (data.Length < Entries || data.U32Le(0) == Raw) return 0;
        bool gpt = data.U32Le(0) == Gpt;
        int count = 0;
        for (int i = 0; i < Math.Min(data.U32Le(4), 256) && Entries + ((i + 1) * EntrySize) <= data.Length; i++)
        {
            var entry = data.Slice(Entries + (i * EntrySize), EntrySize);
            if (entry.U64Le(16) > 0 && (gpt || entry[32] != 0)) count++;
        }
        return count;
    }

    /// <summary>VOLUME_DISK_EXTENTS: a volume can lie on several drives.</summary>
    internal static int[] ParseExtents(ReadOnlySpan<byte> data)
    {
        if (data.Length < 8) return [];
        int[] drives = new int[Math.Min(data.U32Le(0), (data.Length - 8) / 24)];
        for (int i = 0; i < drives.Length; i++) drives[i] = (int)data.U32Le(8 + (i * 24));
        return drives;
    }

    internal static DriveConnection ConnectionOf(int bus, string model) => model.Contains("WNBD", StringComparison.OrdinalIgnoreCase) ? DriveConnection.Network : bus switch
    {
        1 or 10 => DriveConnection.Scsi,
        3 or 8 or 11 => DriveConnection.Sata,
        7 => DriveConnection.Usb,
        9 => DriveConnection.Network,
        12 or 13 => DriveConnection.Card,
        14 or 15 or 16 => DriveConnection.Virtual,
        17 => DriveConnection.Nvme,
        _ => DriveConnection.Unknown,
    };

    // --- System functions ---

    private static SafeFileHandle OpenDevice(string path) => CreateFile(path, 0, ShareAll, 0, OpenExisting, 0, 0);

    /// <summary>Sends a query to a device. An empty answer means that the device does not support it.</summary>
    private static byte[] Control(SafeFileHandle device, uint code, byte[] input, int answerSize)
    {
        byte[] answer = new byte[answerSize];
        return DeviceIoControl(device, code, input, (uint)input.Length, answer, (uint)answer.Length, out uint length, 0) ? answer[..(int)length] : [];
    }

    [LibraryImport("kernel32.dll", EntryPoint = "CreateFileW", SetLastError = true, StringMarshalling = StringMarshalling.Utf16)]
    private static partial SafeFileHandle CreateFile(string path, uint access, uint share, nint security, uint disposition, uint flags, nint template);

    [LibraryImport("kernel32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool DeviceIoControl(SafeFileHandle device, uint code, [In] byte[] input, uint inputSize, [Out] byte[] output, uint outputSize, out uint returned, nint overlapped);

    [LibraryImport("kernel32.dll", EntryPoint = "QueryDosDeviceW", SetLastError = true, StringMarshalling = StringMarshalling.Utf16)]
    private static partial uint QueryDosDevice(string? name, [Out] char[] target, uint size);

    [LibraryImport("kernel32.dll", EntryPoint = "FindFirstVolumeW", SetLastError = true, StringMarshalling = StringMarshalling.Utf16)]
    private static partial nint FindFirstVolume([Out] char[] name, uint size);

    [LibraryImport("kernel32.dll", EntryPoint = "FindNextVolumeW", SetLastError = true, StringMarshalling = StringMarshalling.Utf16)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool FindNextVolume(nint search, [Out] char[] name, uint size);

    [LibraryImport("kernel32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool FindVolumeClose(nint search);

    [LibraryImport("kernel32.dll", EntryPoint = "GetVolumePathNamesForVolumeNameW", SetLastError = true, StringMarshalling = StringMarshalling.Utf16)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool GetVolumePathNamesForVolumeName(string volume, [Out] char[] names, uint size, out uint length);
}
