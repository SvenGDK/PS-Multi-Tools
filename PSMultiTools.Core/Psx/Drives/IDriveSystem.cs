using Microsoft.Win32.SafeHandles;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Psx.Drives;

/// <summary>The drives of the running system. Tests use image files instead.</summary>
public interface IDriveSystem
{
    /// <summary>All drives with their model, size and use. Needs no special rights and reads nothing from the drives.</summary>
    IReadOnlyList<PhysicalDrive> List();

    /// <summary>Opens a drive for raw access, which needs administrator rights.</summary>
    IRawDrive Open(PhysicalDrive drive, bool writable);

    /// <summary>The drive with this path as it is now, or null when it is gone.</summary>
    PhysicalDrive? Find(string path) => List().FirstOrDefault(d => d.Path == path);
}

/// <summary>Raw access in sectors of 512 bytes.</summary>
public interface IRawDrive : IDisposable
{
    byte[] Read(long sector, int count);

    void Write(long sector, ReadOnlySpan<byte> data);

    /// <summary>Waits until everything is on the drive.</summary>
    void Flush();
}

/// <summary>Raw access to an image file, or to a device of Linux and macOS, where devices behave like files.</summary>
public sealed class RawDrive : IRawDrive
{
    public const int SectorSize = 512;
    private readonly SafeFileHandle handle;

    public RawDrive(string path, bool writable)
        => handle = File.OpenHandle(path, FileMode.Open, writable ? FileAccess.ReadWrite : FileAccess.Read, FileShare.ReadWrite);

    public byte[] Read(long sector, int count)
    {
        ArgumentOutOfRangeException.ThrowIfNegative(sector);
        byte[] data = new byte[checked(count * SectorSize)];
        for (int done = 0; done < data.Length;)
        {
            int read = RandomAccess.Read(handle, data.AsSpan(done), (sector * SectorSize) + done);
            if (read == 0) throw new EndOfStreamException();
            done += read;
        }
        return data;
    }

    public void Write(long sector, ReadOnlySpan<byte> data)
    {
        ArgumentOutOfRangeException.ThrowIfNegative(sector);
        if (data.Length % SectorSize != 0) throw new ArgumentException("Drives are written in whole sectors.", nameof(data));
        RandomAccess.Write(handle, data, sector * SectorSize);
    }

    public void Flush() => RandomAccess.FlushToDisk(handle);

    public void Dispose() => handle.Dispose();
}

/// <summary>Chooses the implementation for the running system.</summary>
public static class DriveSystem
{
    /// <summary>Why this system cannot use drives of the PSX, or null. Asked before the user has to enter a password.</summary>
    public static string? Problem => FreeBsd.IsHost ? T("The programs for the drive of the PSX do not run on FreeBSD. Use a computer with Windows, Linux or macOS.") : null;

    public static IDriveSystem Create() => OperatingSystem.IsWindows() ? new WindowsDriveSystem()
        : OperatingSystem.IsMacOS() ? new MacDriveSystem()
        : Problem is { } problem ? throw new UserException(problem)
        : OperatingSystem.IsLinux() ? new LinuxDriveSystem()
        : throw new UserException(T("Drives of the PSX can be used on Windows, Linux and macOS."));
}
