using System.Globalization;

namespace PSMultiTools.Core.Discs;

/// <summary>Positions on a CD as minutes, seconds and frames. One second has 75 frames (sectors).</summary>
public static class Msf
{
    public const int PerSecond = 75;
    public const int PerMinute = 60 * PerSecond;

    /// <summary>The two seconds before the first track. Sector 0 of an image is at 00:02:00 on the disc.</summary>
    public const int LeadIn = 2 * PerSecond;

    /// <summary>"MM:SS:FF" of a sector number.</summary>
    public static string Format(long sector) => string.Create(CultureInfo.InvariantCulture, $"{sector / PerMinute:00}:{sector / PerSecond % 60:00}:{sector % PerSecond:00}");

    /// <summary>Sector number of "MM:SS:FF", or null when the text has another form.</summary>
    public static int? Parse(string text)
    {
        string[] parts = text.Split(':');
        if (parts.Length != 3) return null;
        Span<int> numbers = stackalloc int[3];
        for (int i = 0; i < 3; i++) if (!int.TryParse(parts[i], NumberStyles.None, CultureInfo.InvariantCulture, out numbers[i]) || numbers[i] > 9999) return null;
        return (numbers[0] * PerMinute) + (numbers[1] * PerSecond) + numbers[2];
    }

    /// <summary>Two decimal digits in one byte, 59 becomes 0x59.</summary>
    public static byte ToBcd(long number) => (byte)((number / 10 % 10 * 16) + (number % 10));

    public static int FromBcd(byte number) => ((number >> 4) * 10) + (number & 15);

    /// <summary>Writes minute, second and frame as three BCD bytes.</summary>
    public static void WriteBcd(Span<byte> target, long sector)
        => (target[0], target[1], target[2]) = (ToBcd(sector / PerMinute), ToBcd(sector / PerSecond % 60), ToBcd(sector % PerSecond));

    /// <summary>Reads three BCD bytes. Null when they are no digits.</summary>
    public static int? ReadBcd(ReadOnlySpan<byte> source)
    {
        for (int i = 0; i < 3; i++) if ((source[i] & 15) > 9 || source[i] >> 4 > 9) return null;
        return (FromBcd(source[0]) * PerMinute) + (FromBcd(source[1]) * PerSecond) + FromBcd(source[2]);
    }
}
