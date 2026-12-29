using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Imaging;

/// <summary>Finds out if an ICC profile belongs to an HDR picture whose numbers follow the PQ curve (SMPTE ST 2084).</summary>
internal static class JpegXrProfile
{
    private const int HeaderSize = 128, EntrySize = 12, MaxTags = 200, MaxText = 4096, TableOffset = 12;
    private const uint NameTag = 0x64657363, CodesTag = 0x63696370, RedCurveTag = 0x72545243, GrayCurveTag = 0x6B545243, CurveKind = 0x63757276;
    private const int CurveOfCodes = 9, PqCode = 16;

    public static bool IsPq(ReadOnlySpan<byte> profile)
    {
        if (profile.Length < HeaderSize + 4) return false;
        bool isNamed = false, hasCurve = false;
        long count = Math.Min(profile.U32Be(HeaderSize), MaxTags);
        for (int i = 0; i < count; i++)
        {
            int entry = HeaderSize + 4 + (i * EntrySize);
            if (entry + EntrySize > profile.Length) break;
            long start = profile.U32Be(entry + 4), length = profile.U32Be(entry + 8);
            if (start + length > profile.Length) continue;
            var data = profile.Slice((int)start, (int)length);
            switch (profile.U32Be(entry))
            {
                // Numbers for the kind of the colors, for the curve and for the matrix. They are more exact than everything else.
                case CodesTag when length > CurveOfCodes: return data[CurveOfCodes] == PqCode;
                case NameTag: isNamed = HasPqName(data[..Math.Min(data.Length, MaxText)]); break;
                case RedCurveTag or GrayCurveTag: hasCurve |= IsPqCurve(data); break;
            }
        }
        return isNamed || hasCurve;
    }

    /// <summary>The PS5 names its profile "ScreenCapturePQ". The text has one or two bytes for each letter.</summary>
    private static bool HasPqName(ReadOnlySpan<byte> text) => text.IndexOf("PQ"u8) >= 0 || text.IndexOf("P\0Q"u8) >= 0;

    /// <summary>The PQ curve is much darker in the middle than all other ones.</summary>
    private static bool IsPqCurve(ReadOnlySpan<byte> curve)
    {
        const double DarkMiddle = 0.05, DarkUpperPart = 0.45;
        if (curve.Length < TableOffset || curve.U32Be(0) != CurveKind) return false;
        long count = curve.U32Be(8);
        if (count < 16 || TableOffset + (count * 2) > curve.Length) return false;
        double middle = curve.U16Be(TableOffset + ((int)(count / 2) * 2)) / 65535.0, upper = curve.U16Be(TableOffset + ((int)(count * 3 / 4) * 2)) / 65535.0;
        return middle < DarkMiddle && upper < DarkUpperPart;
    }
}
