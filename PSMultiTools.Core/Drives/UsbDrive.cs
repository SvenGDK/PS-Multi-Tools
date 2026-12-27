using System.Globalization;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Drives;

/// <summary>A partition of a drive that the system uses at the moment.</summary>
/// <param name="Device">Name for the system: \\?\Volume{...}, /dev/sdb1, /dev/disk4s1.</param>
/// <param name="MountPoints">Drive letters or folders where its files are shown. Empty when it is not mounted.</param>
/// <param name="Label">Name given by the user.</param>
public sealed record DriveVolume(string Device, IReadOnlyList<string> MountPoints, string Label);

/// <summary>A removable drive at a USB port.</summary>
public sealed record UsbDrive
{
    /// <summary>The whole drive: \\.\PhysicalDrive3, /dev/sdb, /dev/disk4.</summary>
    public required string Path { get; init; }

    /// <summary>Vendor and model, for example "SanDisk Ultra".</summary>
    public required string Name { get; init; }

    public required long Size { get; init; }

    public int SectorSize { get; init; } = 512;

    public string Serial { get; init; } = "";

    public IReadOnlyList<DriveVolume> Volumes { get; init; } = [];

    /// <summary>
    /// Tells whether the same drive is still connected. System names such as PhysicalDrive3 are given to the next drive after unplugging one.
    /// </summary>
    public string Identity => string.Create(CultureInfo.InvariantCulture, $"{Path}|{Name}|{Serial}|{Size}");

    /// <summary>Drive letters or folders of all partitions.</summary>
    public IEnumerable<string> MountPoints => Volumes.SelectMany(v => v.MountPoints);

    /// <summary>For the list and the confirmation: "SanDisk Ultra, 28.7 GB (E: PHOTOS)".</summary>
    public string Description
    {
        get
        {
            var places = Volumes.Where(v => v.MountPoints.Count > 0 || v.Label.Length > 0)
                .Select(v => $"{string.Join(' ', v.MountPoints.Select(m => m.TrimEnd('\\')))} {v.Label}".Trim()).Where(t => t.Length > 0).ToList();
            return $"{ListOf([Name, ByteSize.Format(Size)])}{(places.Count > 0 ? $" ({ListOf(places)})" : "")}";
        }
    }

    public override string ToString() => Description;

    /// <summary>True when a file is on this drive.</summary>
    public bool Holds(string file)
    {
        string full = System.IO.Path.GetFullPath(file);
        var comparison = OperatingSystem.IsWindows() ? StringComparison.OrdinalIgnoreCase : StringComparison.Ordinal;
        return MountPoints.Any(m => full.StartsWith(System.IO.Path.EndsInDirectorySeparator(m) ? m : m + System.IO.Path.DirectorySeparatorChar, comparison));
    }
}
