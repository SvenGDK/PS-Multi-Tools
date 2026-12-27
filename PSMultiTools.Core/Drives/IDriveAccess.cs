using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Drives;

/// <summary>
/// The drives of the operating system. Everything that touches a real drive is behind this interface, so the tests can use files.
/// </summary>
public interface IDriveAccess
{
    /// <summary>
    /// Removable drives at USB ports. Internal drives, USB hard disks and every drive with files of the running system are never in this list.
    /// </summary>
    Task<IReadOnlyList<UsbDrive>> ListAsync(CancellationToken token);

    /// <summary>True when the program has the rights to write to drives.</summary>
    bool HasRights { get; }

    /// <summary>Unmounts all volumes of the drive and opens it for writing. Fails when another program uses it.</summary>
    Task<IOpenDrive> OpenAsync(UsbDrive drive, Operation operation);
}

/// <summary>A drive that is open for writing. Positions and lengths have to be multiples of the sector size.</summary>
public interface IOpenDrive : IDisposable
{
    void Write(long position, ReadOnlySpan<byte> data);

    void Read(long position, Span<byte> data);

    /// <summary>Waits until everything is on the drive and empties the caches, so the next read comes from the drive itself.</summary>
    void Flush();

    /// <summary>Tells the system to read the partitions again.</summary>
    void Refresh();
}

/// <summary>The access of the running system.</summary>
public static class DriveAccess
{
    /// <summary>Null on systems without support.</summary>
    public static IDriveAccess? Current { get; } = OperatingSystem.IsWindows() ? new WindowsDriveAccess() : OperatingSystem.IsMacOS() ? new MacDriveAccess()
        : FreeBsd.IsHost ? new FreeBsdDriveAccess() : OperatingSystem.IsLinux() ? new LinuxDriveAccess() : null;
}
