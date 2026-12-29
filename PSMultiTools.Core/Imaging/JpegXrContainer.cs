using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Imaging;

/// <summary>The outer part of a JPEG XR file: a list of tags as in TIFF files, it tells where the picture, its transparency and its color profile are.</summary>
internal sealed class JpegXrContainer
{
    private const int HeaderSize = 8, EntrySize = 12, FormatSize = 16;
    private const int FormatTag = 0xBC01, OrientationTag = 0xBC02, WidthTag = 0xBC80, HeightTag = 0xBC81, ImageTag = 0xBCC0, AlphaTag = 0xBCC2, AlphaSizeTag = 0xBCC3, ProfileTag = 0x8773;

    private static ReadOnlySpan<byte> StreamSignature => "WMPHOTO\0"u8;

    /// <summary>Most pixel formats only differ in the last byte of their number.</summary>
    private static ReadOnlySpan<byte> CommonFormat => [0x24, 0xC3, 0xDD, 0x6F, 0x03, 0x4E, 0xFE, 0x4B, 0xB1, 0x85, 0x3D, 0x77, 0x76, 0x8D, 0xC9];

    /// <summary>Size that the tags tell, 0 when there is none. The one of the picture itself counts.</summary>
    public int Width { get; private init; }

    public int Height { get; private init; }

    /// <summary>How the picture has to be turned: 0 not at all, 1 to 3 mirrored (1: upside down, 2: left and right), 4 a quarter to the right, 5 to 7 the same and mirrored after it.</summary>
    public int Orientation { get; private init; }

    /// <summary>Place of the picture in the file.</summary>
    public int ImageOffset { get; private init; }

    /// <summary>Place of the transparency when it is stored as a picture of its own, otherwise 0.</summary>
    public int AlphaOffset { get; private init; }

    public int ProfileOffset { get; private init; }

    public int ProfileLength { get; private init; }

    /// <summary>The colors were multiplied with the transparency.</summary>
    public bool IsPremultiplied { get; private init; }

    public static bool IsJpegXr(ReadOnlySpan<byte> file) => file is [(byte)'I', (byte)'I', 0xBC, 0 or 1, ..] || file.StartsWith(StreamSignature);

    /// <summary>Reads the tags of a file, or gives null when it is something else.</summary>
    public static JpegXrContainer? Read(ReadOnlySpan<byte> file)
    {
        // Some programs only write the picture without the tags.
        if (file.StartsWith(StreamSignature)) return new JpegXrContainer();
        if (!IsJpegXr(file) || file.Length < HeaderSize) return null;

        long list = file.U32Le(4);
        if (list + 2 > file.Length) throw new UserException(T("The file ends too early. It is damaged or incomplete."));
        int count = file.U16Le((int)list);
        if (list + 2 + (count * EntrySize) > file.Length) throw new UserException(T("The file ends too early. It is damaged or incomplete."));

        long width = 0, height = 0, image = 0, alpha = 0, alphaSize = 0, profile = 0, profileLength = 0, orientation = 0, format = 0;
        for (int i = 0; i < count; i++)
        {
            var entry = file.Slice((int)list + 2 + (i * EntrySize), EntrySize);
            long value = entry.U16Le(2) switch { 1 => entry[8], 3 => entry.U16Le(8), _ => entry.U32Le(8) };
            switch (entry.U16Le(0))
            {
                // This value is the place of 16 bytes, the kind of the tag does not matter.
                case FormatTag: format = entry.U32Le(8); break;
                case OrientationTag: orientation = value; break;
                case WidthTag: width = value; break;
                case HeightTag: height = value; break;
                case ImageTag: image = value; break;
                case AlphaTag: alpha = value; break;
                case AlphaSizeTag: alphaSize = value; break;
                case ProfileTag: (profile, profileLength) = (entry.U32Le(8), entry.U32Le(4)); break;
            }
        }
        if (image == 0) throw new UserException(T("The picture is damaged."));

        var number = format + FormatSize <= file.Length ? file.Slice((int)format, FormatSize) : default;
        int kind = number.StartsWith(CommonFormat) ? number[^1] : 0;
        if (kind is >= 0x43 and <= 0x56)
        {
            string name = kind.ToString("X2");
            throw new UserException(T($"PS Multi Tools cannot read the JPEG XR format {name}."));
        }
        return new JpegXrContainer
        {
            Width = ToInt(width),
            Height = ToInt(height),
            Orientation = orientation is > 0 and < 8 ? (int)orientation : 0,
            ImageOffset = ToInt(image),
            AlphaOffset = alphaSize > 0 ? ToInt(alpha) : 0,
            ProfileOffset = profile + profileLength <= file.Length ? (int)profile : 0,
            ProfileLength = profile + profileLength <= file.Length ? (int)profileLength : 0,
            // The common formats are PBGRA with 32 bits, PRGBA with 64 bits and PRGBA with 128 bits.
            IsPremultiplied = kind is 0x10 or 0x17 or 0x1A || number.SequenceEqual(PremultipliedRgba) || number.SequenceEqual(PremultipliedHalf),
        };
    }

    /// <summary>Numbers that are too large are always outside of the file.</summary>
    private static int ToInt(long value) => (int)Math.Min(value, int.MaxValue);

    /// <summary>PRGBA with 32 bits: 3CC4A650-A527-4D37-A916-3142C7EBEDBA.</summary>
    private static ReadOnlySpan<byte> PremultipliedRgba => [0x50, 0xA6, 0xC4, 0x3C, 0x27, 0xA5, 0x37, 0x4D, 0xA9, 0x16, 0x31, 0x42, 0xC7, 0xEB, 0xED, 0xBA];

    /// <summary>PRGBA with half floating point numbers: 58AD26C2-C623-4D9D-B320-387E49F8C442.</summary>
    private static ReadOnlySpan<byte> PremultipliedHalf => [0xC2, 0x26, 0xAD, 0x58, 0x23, 0xC6, 0x9D, 0x4D, 0xB3, 0x20, 0x38, 0x7E, 0x49, 0xF8, 0xC4, 0x42];
}
