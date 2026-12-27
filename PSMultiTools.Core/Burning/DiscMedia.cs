using System.Globalization;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Burning;

/// <summary>An optical drive.</summary>
/// <param name="Id">How the system names the drive, for example "/dev/sr0".</param>
/// <param name="Name">Name for the user: "E:  HL-DT-ST BD-RE WH16NS40".</param>
public sealed record DiscDrive(string Id, string Name);

/// <summary>A speed the drive offers for the inserted disc.</summary>
/// <param name="Label">For example "4x (17.1 MB/s)".</param>
/// <param name="Value">The value as the burning program expects it, "" when the drive decides.</param>
public sealed record WriteSpeed(string Label, string Value)
{
    public string Label { get => T(field); init; } = Label;

    /// <summary>The highest speed the drive and the disc allow.</summary>
    public static WriteSpeed Fastest { get; } = new(Mark("Fastest"), "");
}

/// <summary>The disc in a drive.</summary>
public sealed record DiscMedia
{
    public static DiscMedia None { get; } = new();

    public bool IsPresent { get; init; }

    /// <summary>For example "BD-RE", "" when it is not known.</summary>
    public string Type { get; init; } = "";

    public bool IsBlank { get; init; }

    /// <summary>The disc can be erased or overwritten.</summary>
    public bool IsRewritable { get; init; }

    /// <summary>Size of the disc in bytes, 0 when unknown.</summary>
    public long Capacity { get; init; }

    /// <summary>Free space in bytes.</summary>
    public long Free { get; init; }

    /// <summary>Highest speed first.</summary>
    public IReadOnlyList<WriteSpeed> Speeds { get; init; } = [];

    /// <summary>Why nothing can be written, or null.</summary>
    public string? Problem { get; init; }

    /// <summary>Space for an image: a disc with content is overwritten completely.</summary>
    public long Space => IsBlank ? Math.Max(Free, Capacity) : Capacity;

    /// <summary>One line for the user: "BD-RE, empty, 23.3 GB".</summary>
    public string Describe()
    {
        if (!IsPresent) return T("No disc in the drive");
        var parts = new List<string> { Type.Length > 0 ? T(Type) : T("Unknown disc") };
        if (Problem is null || IsBlank) parts.Add(IsBlank ? T("empty") : T("has content"));
        if (Space > 0) parts.Add(ByteSize.Format(Space));
        return ListOf(parts);
    }
}

/// <summary>What to burn and how.</summary>
/// <param name="Image">ISO image.</param>
/// <param name="Speed">A speed of the disc, or <see cref="WriteSpeed.Fastest"/>.</param>
/// <param name="Verify">Compares the disc with the image afterwards.</param>
/// <param name="Close">Nothing can be added to the disc later, which players and consoles expect.</param>
/// <param name="Eject">Opens the drive at the end.</param>
public sealed record BurnJob(string Image, WriteSpeed Speed, bool Verify = true, bool Close = true, bool Eject = true);

/// <summary>Names and speeds of the disc types.</summary>
public static class MediaTypes
{
    public const int SectorSize = 2048;

    /// <summary>Names of the types in the order of the Windows burning service (IMAPI2).</summary>
    private static readonly string[] Names =
    [
        Mark("Unknown disc"), "CD-ROM", "CD-R", "CD-RW", "DVD-ROM", "DVD-RAM", "DVD+R", "DVD+RW", "DVD+R DL", "DVD-R", "DVD-RW", "DVD-R DL",
        Mark("Disc with random access"), "DVD+RW DL", "HD DVD-ROM", "HD DVD-R", "HD DVD-RAM", "BD-ROM", "BD-R", "BD-RE",
    ];

    private const int RandomAccess = 12;

    /// <summary>Number of known types, without the unknown one.</summary>
    public static int Count => Names.Length - 1;

    public static string NameOf(int type) => type > 0 && type < Names.Length ? Names[type] : Names[0];

    public static bool IsRewritable(string name) => name.Contains("RW", StringComparison.Ordinal) || name.EndsWith("RAM", StringComparison.Ordinal) || name.StartsWith("BD-RE", StringComparison.Ordinal) || name == Names[RandomAccess];

    public static bool IsCd(string name) => name.StartsWith("CD", StringComparison.Ordinal);

    /// <summary>Sectors per second at single speed, 0 for unknown types.</summary>
    public static int SingleSpeed(string name) => name.StartsWith("BD", StringComparison.Ordinal) ? 2195 : name.StartsWith("HD DVD", StringComparison.Ordinal) ? 4568
        : name.StartsWith("DVD", StringComparison.Ordinal) ? 680 : IsCd(name) ? 75 : 0;

    /// <summary>A speed with a label such as "4x (17.1 MB/s)".</summary>
    /// <param name="factor">4 for "4x".</param>
    /// <param name="value">The value as the burning program expects it.</param>
    public static WriteSpeed Speed(string type, double factor, string value)
    {
        // Drives report slightly different values, so 3.97 means 4x, but 2.4x is a speed of its own.
        double whole = Math.Round(factor);
        string text = whole > 0 && Math.Abs(factor - whole) <= whole * 0.03 ? whole.ToString("0", CultureInfo.InvariantCulture) : factor.ToString("0.0", CultureInfo.InvariantCulture);
        return new WriteSpeed($"{text}x ({ByteSize.FormatSpeed(factor * SingleSpeed(type) * SectorSize)})", value);
    }
}
