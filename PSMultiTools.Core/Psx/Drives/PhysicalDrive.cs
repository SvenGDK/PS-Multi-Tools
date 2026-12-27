using System.Globalization;
using System.Text.RegularExpressions;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Psx.Drives;

/// <summary>How a drive is connected.</summary>
public enum DriveConnection
{
    Unknown,
    Network,
    Usb,
    Sata,
    Scsi,
    Nvme,
    Card,
    Virtual,
    Image,
}

/// <summary>A drive as the operating system describes it. Nothing is read from the drive itself for this.</summary>
public sealed partial record PhysicalDrive
{
    /// <summary>Path for raw access, for example \\.\PhysicalDrive2 or /dev/sdb.</summary>
    public required string Path { get; init; }

    /// <summary>Short name of the system: "drive 2", "sdb".</summary>
    public required string Name { get; init; }

    public string Model { get; init; } = "";

    public string Serial { get; init; } = "";

    public long Size { get; init; }

    public DriveConnection Connection { get; init; }

    /// <summary>The running system starts from this drive or uses it as memory.</summary>
    public bool IsSystem { get; init; }

    /// <summary>The drive has partitions of a computer. A PS2 drive looks empty to Windows, Linux and macOS.</summary>
    public bool HasForeignPartitions { get; init; }

    /// <summary>Drive letters or folders of the running system that are on this drive.</summary>
    public IReadOnlyList<string> Volumes { get; init; } = [];

    /// <summary>Why the drive can never be chosen, or null.</summary>
    public string? BlockedReason => IsSystem ? T("The running system is on this drive.")
        : Volumes.Count > 0 ? T($"In use by the system: {ListOf(Volumes)}")
        : HasForeignPartitions ? T("The drive has partitions of a computer.")
        : Size <= 0 ? T("The drive is empty or not ready.")
        : null;

    /// <summary>Model, size and name in one line, as it appears in every question.</summary>
    public string Label => ListOf([Model.Length > 0 ? Model : T("Unknown model"), ByteSize.Format(Size), Name]);

    public string ConnectionText => Connection switch
    {
        DriveConnection.Network => T("Network"),
        DriveConnection.Usb => "USB",
        DriveConnection.Sata => "SATA",
        DriveConnection.Scsi => "SCSI",
        DriveConnection.Nvme => "NVMe",
        DriveConnection.Card => T("Memory card"),
        DriveConnection.Virtual => T("Virtual drive"),
        DriveConnection.Image => T("Image file"),
        _ => T("Unknown connection"),
    };

    /// <summary>Name for hdl_dump: "hdd2:" on Windows, the path on other systems.</summary>
    public string HdlDumpName => WindowsNumber() is { } match ? $"hdd{match}:" : Path;

    /// <summary>True when this is still the same device. Drive letters and other changing values do not count.</summary>
    public bool IsSameDevice(PhysicalDrive other) => Path == other.Path && Size == other.Size && Model == other.Model && Serial == other.Serial;

    private int? WindowsNumber()
    {
        var match = WindowsPath().Match(Path);
        return match.Success ? int.Parse(match.Groups[1].Value, CultureInfo.InvariantCulture) : null;
    }

    [GeneratedRegex(@"^\\\\\.\\PhysicalDrive(\d{1,2})$", RegexOptions.IgnoreCase)]
    private static partial Regex WindowsPath();
}

/// <summary>A drive with the partition table of the PlayStation 2, as the user chose it.</summary>
/// <param name="Device">Description by the system.</param>
/// <param name="Mark">Date and time of the formatting from the first sector. It tells two drives of the same model apart.</param>
public sealed record Ps2Drive(PhysicalDrive Device, string Mark)
{
    public string Label => Device.Label;
}

public enum DriveFormat
{
    /// <summary>Formatted by a PS2 or PSX.</summary>
    Ps2,

    /// <summary>A PS2 partition table with a wrong checksum or damaged partitions.</summary>
    DamagedPs2,

    /// <summary>Something else.</summary>
    Other,

    /// <summary>Not checked, because the drive belongs to the running system.</summary>
    Blocked,

    /// <summary>The drive could not be read.</summary>
    Unreadable,
}

/// <summary>Result of the search for drives.</summary>
public sealed record DriveCheck(PhysicalDrive Device, DriveFormat Format, string Text, Ps2Drive? Drive)
{
    public bool CanBeUsed => Drive is not null;
}
