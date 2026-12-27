using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Runtime.Versioning;
using System.Text;
using Microsoft.Win32.SafeHandles;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Drives;

/// <summary>Drives on Windows. The list needs no special rights, writing needs an administrator.</summary>
[SupportedOSPlatform("windows")]
internal sealed partial class WindowsDriveAccess : IDriveAccess
{
    private const int MaxDrives = 64;
    private const int BusUsb = 7;

    public bool HasRights => Environment.IsPrivilegedProcess;

    public Task<IReadOnlyList<UsbDrive>> ListAsync(CancellationToken token) => Task.Run<IReadOnlyList<UsbDrive>>(() =>
    {
        var volumes = ReadVolumes();
        var system = SystemDrives(volumes);
        var drives = new List<UsbDrive>();
        for (int number = 0; number < MaxDrives; number++)
        {
            token.ThrowIfCancellationRequested();
            if (Inspect(number) is not { IsRemovable: true, Bus: BusUsb } drive || system.Contains(number)) continue;
            drives.Add(new UsbDrive
            {
                Path = PathOf(number), Name = drive.Name, Serial = drive.Serial, Size = drive.Size, SectorSize = drive.SectorSize,
                Volumes = [.. volumes.Where(v => v.Drives.Contains(number)).Select(v => new DriveVolume(v.Name, v.MountPoints, LabelOf(v)))],
            });
        }
        return drives;
    }, token);

    public Task<IOpenDrive> OpenAsync(UsbDrive drive, Operation operation) => Task.Run<IOpenDrive>(async () =>
    {
        var locks = new List<SafeFileHandle>();
        try
        {
            foreach (var volume in drive.Volumes) locks.Add(await LockAsync(volume, operation).ConfigureAwait(false));
            var handle = Open(drive.Path, GenericRead | GenericWrite, NoBuffering | WriteThrough);
            if (handle.IsInvalid) throw Failure(T($"{drive.Name} could not be opened for writing."));
            return new OpenDrive(handle, locks, drive.SectorSize);
        }
        catch
        {
            foreach (var handle in locks) handle.Dispose();
            throw;
        }
    }, operation.Token);

    /// <summary>Opens a file the same way as a drive, for the tests.</summary>
    internal static IOpenDrive OpenFile(string path, int sectorSize)
    {
        var handle = Open(path, GenericRead | GenericWrite, NoBuffering | WriteThrough);
        return handle.IsInvalid ? throw Failure(T($"{path} could not be opened.")) : new OpenDrive(handle, [], sectorSize);
    }

    /// <summary>What Windows says about one drive. Also used by tests, because it only reads.</summary>
    internal sealed record DriveInfoRow(string Name, string Serial, long Size, int SectorSize, bool IsRemovable, int Bus);

    internal sealed record VolumeRow(string Name, IReadOnlyList<int> Drives, IReadOnlyList<string> MountPoints);

    internal static string PathOf(int number) => $@"\\.\PhysicalDrive{number}";

    internal static DriveInfoRow? Inspect(int number)
    {
        using var handle = Open(PathOf(number), 0, 0);
        if (handle.IsInvalid) return null;
        // Card readers without a card answer the first question, but have no size.
        byte[] geometry = Ask(handle, DiskGetDriveGeometryEx, [], 256);
        byte[] descriptor = Ask(handle, StorageQueryProperty, new byte[12], 1024);
        if (geometry.Length < 32 || descriptor.Length < 36) return null;

        // The texts are behind the fixed part. Their positions are at 12 (vendor), 16 (model) and 24 (serial number).
        string Text(int offset) => descriptor.Bytes.U32Le(offset) is > 0 and var at && at < descriptor.Length ? descriptor.Bytes.ZeroTerminated((int)at, 128, Encoding.ASCII).Trim() : "";
        string name = string.Join(' ', new[] { Text(12), Text(16) }.Where(t => t.Length > 0));
        return new DriveInfoRow(name.Length > 0 ? name : T("USB drive"), Text(24), (long)geometry.Bytes.U64Le(24), (int)geometry.Bytes.U32Le(20), descriptor[10] != 0, (int)descriptor.Bytes.U32Le(28));
    }

    /// <summary>All volumes with the numbers of the drives they are on.</summary>
    internal static List<VolumeRow> ReadVolumes()
    {
        var list = new List<VolumeRow>();
        var name = new char[260];
        nint search = FindFirstVolumeW(name, name.Length);
        if (search == -1) return list;
        try
        {
            do
            {
                string volume = TextOf(name);
                // The device is opened without the backslash at the end. With it, the root folder is meant.
                using var handle = Open(volume.TrimEnd('\\'), 0, 0);
                if (handle.IsInvalid) continue;
                byte[] extents = Ask(handle, VolumeGetVolumeDiskExtents, [], 8 + (24 * 32));
                if (extents.Length < 8) continue;
                var numbers = new List<int>();
                for (int i = 0; i < extents.Bytes.U32Le(0) && 8 + ((i + 1) * 24) <= extents.Length; i++) numbers.Add((int)extents.Bytes.U32Le(8 + (i * 24)));
                list.Add(new VolumeRow(volume.TrimEnd('\\'), numbers, MountPointsOf(volume)));
            }
            while (FindNextVolumeW(search, name, name.Length));
        }
        finally { FindVolumeClose(search); }
        return list;
    }

    /// <summary>Drives with Windows, the user folder or this program. They are never offered, whatever they say about themselves.</summary>
    internal static HashSet<int> SystemDrives(IReadOnlyList<VolumeRow> volumes)
    {
        string[] places = [Environment.SystemDirectory, Environment.GetFolderPath(Environment.SpecialFolder.Windows), Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), AppPaths.Base, Path.GetTempPath()];
        var roots = places.Where(p => p.Length > 0).Select(RootOf).ToHashSet(StringComparer.OrdinalIgnoreCase);
        return [.. volumes.Where(v => v.MountPoints.Any(roots.Contains)).SelectMany(v => v.Drives)];
    }

    /// <summary>The drive letter or folder where the volume of a path is mounted.</summary>
    private static string RootOf(string path)
    {
        var root = new char[260];
        return GetVolumePathNameW(path, root, root.Length) ? TextOf(root) : Path.GetPathRoot(path) ?? path;
    }

    private static List<string> MountPointsOf(string volume)
    {
        var buffer = new char[4096];
        return GetVolumePathNamesForVolumeNameW(volume, buffer, buffer.Length, out int length) ? [.. new string(buffer, 0, Math.Min(length, buffer.Length)).Split('\0', StringSplitOptions.RemoveEmptyEntries)] : [];
    }

    private static string LabelOf(VolumeRow volume)
    {
        if (volume.MountPoints.Count == 0) return "";
        try { return new DriveInfo(volume.MountPoints[0]).VolumeLabel; }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or ArgumentException) { return ""; }
    }

    /// <summary>
    /// Takes a volume away from all programs. Windows refuses writes to a mounted volume, and programs with open files would lose data.
    /// </summary>
    private static async Task<SafeFileHandle> LockAsync(DriveVolume volume, Operation operation)
    {
        string place = volume.MountPoints.Count > 0 ? volume.MountPoints[0].TrimEnd('\\') : T("A partition without a drive letter");
        var handle = Open(volume.Device, GenericRead | GenericWrite, 0);
        try
        {
            if (handle.IsInvalid) throw Failure(T($"{place} could not be opened."));
            for (int attempt = 0; !Tell(handle, FsctlLockVolume); attempt++)
            {
                if (attempt == 20) throw new UserException(T($"{place} is in use. Close the programs and Explorer windows that show its files and try again. Nothing was written."));
                await Task.Delay(250, operation.Token).ConfigureAwait(false);
            }
            if (!Tell(handle, FsctlDismountVolume)) throw Failure(T($"{place} could not be unmounted."));
            operation.Log(T($"{place} was unmounted."));
            return handle;
        }
        catch { handle.Dispose(); throw; }
    }

    private static UserException Failure(string text)
    {
        var error = new Win32Exception(Marshal.GetLastPInvokeError());
        return new UserException(Sentences(text, error.Message), error);
    }

    private static SafeFileHandle Open(string path, uint access, uint flags) => CreateFileW(path, access, FileShareRead | FileShareWrite, 0, OpenExisting, flags, 0);

    /// <summary>Asks a device. The answer is empty when it fails.</summary>
    private static unsafe byte[] Ask(SafeFileHandle device, uint code, byte[] question, int answerSize)
    {
        byte[] answer = new byte[answerSize];
        fixed (byte* input = question, output = answer)
            return DeviceIoControl(device, code, input, question.Length, output, answer.Length, out int length, 0) ? answer[..Math.Min(length, answer.Length)] : [];
    }

    private static unsafe bool Tell(SafeFileHandle device, uint code) => DeviceIoControl(device, code, null, 0, null, 0, out _, 0);

    private static string TextOf(char[] buffer) => new(buffer, 0, Array.IndexOf(buffer, '\0') is >= 0 and var end ? end : buffer.Length);

    /// <summary>An open drive with its locked volumes. The locks end with the handles.</summary>
    private sealed unsafe class OpenDrive(SafeFileHandle drive, List<SafeFileHandle> locks, int sectorSize) : IOpenDrive
    {
        private const int BufferSize = 1 << 20;

        // Without the cache of Windows the memory has to start at a multiple of the sector size.
        private readonly byte* buffer = (byte*)NativeMemory.AlignedAlloc(BufferSize, (nuint)Math.Max(4096, sectorSize));
        private bool closed;

        public void Write(long position, ReadOnlySpan<byte> data)
        {
            for (; data.Length > 0; position += BufferSize)
            {
                int count = Math.Min(BufferSize, data.Length);
                data[..count].CopyTo(new Span<byte>(buffer, count));
                RandomAccess.Write(drive, new ReadOnlySpan<byte>(buffer, count), position);
                data = data[count..];
            }
        }

        public void Read(long position, Span<byte> data)
        {
            for (; data.Length > 0; position += BufferSize)
            {
                int count = Math.Min(BufferSize, data.Length);
                if (RandomAccess.Read(drive, new Span<byte>(buffer, count), position) != count) throw new EndOfStreamException();
                new ReadOnlySpan<byte>(buffer, count).CopyTo(data);
                data = data[count..];
            }
        }

        public void Flush() => FlushFileBuffers(drive);

        public void Refresh() => Tell(drive, DiskUpdateProperties);

        public void Dispose()
        {
            if (closed) return;
            closed = true;
            drive.Dispose();
            foreach (var handle in locks) handle.Dispose();
            NativeMemory.AlignedFree(buffer);
        }
    }

    private const uint GenericRead = 0x80000000, GenericWrite = 0x40000000;
    private const uint FileShareRead = 1, FileShareWrite = 2, OpenExisting = 3;
    private const uint NoBuffering = 0x20000000, WriteThrough = 0x80000000;
    private const uint StorageQueryProperty = 0x002D1400, DiskGetDriveGeometryEx = 0x000700A0, DiskUpdateProperties = 0x00070140;
    private const uint VolumeGetVolumeDiskExtents = 0x00560000, FsctlLockVolume = 0x00090018, FsctlDismountVolume = 0x00090020;

    [LibraryImport("kernel32.dll", StringMarshalling = StringMarshalling.Utf16, SetLastError = true)]
    private static partial SafeFileHandle CreateFileW(string name, uint access, uint share, nint security, uint creation, uint flags, nint template);

    [LibraryImport("kernel32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static unsafe partial bool DeviceIoControl(SafeFileHandle device, uint code, byte* input, int inputSize, byte* output, int outputSize, out int returned, nint overlapped);

    [LibraryImport("kernel32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool FlushFileBuffers(SafeFileHandle file);

    [LibraryImport("kernel32.dll", StringMarshalling = StringMarshalling.Utf16, SetLastError = true)]
    private static partial nint FindFirstVolumeW([Out] char[] name, int length);

    [LibraryImport("kernel32.dll", StringMarshalling = StringMarshalling.Utf16, SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool FindNextVolumeW(nint search, [Out] char[] name, int length);

    [LibraryImport("kernel32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool FindVolumeClose(nint search);

    [LibraryImport("kernel32.dll", StringMarshalling = StringMarshalling.Utf16, SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool GetVolumePathNamesForVolumeNameW(string volume, [Out] char[] names, int length, out int returned);

    [LibraryImport("kernel32.dll", StringMarshalling = StringMarshalling.Utf16, SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool GetVolumePathNameW(string file, [Out] char[] root, int length);
}
