using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Imaging;

/// <summary>How the color planes are stored. The numbers are those of the file.</summary>
internal enum JpegXrLayout { Gray = 0, Yuv420 = 1, Yuv422 = 2, Yuv444 = 3, Yuvk = 4, Separate = 6 }

/// <summary>The colors that the planes give. The numbers are those of the file.</summary>
internal enum JpegXrColors { Gray = 0, Yuv420 = 1, Yuv422 = 2, Yuv444 = 3, Cmyk = 4, Separate = 6, Rgb = 7, Rgbe = 8 }

/// <summary>Kind of the numbers in the picture. The numbers are those of the file.</summary>
internal enum JpegXrDepth { Bit1 = 0, Bit8 = 1, Bit16 = 2, Signed16 = 3, Half = 4, Bit32 = 5, Signed32 = 6, Float = 7, Bit5 = 8, Bit10 = 9, Bit565 = 10 }

/// <summary>Frequencies that a file has. The numbers are those of the file.</summary>
internal enum JpegXrBands { All = 0, NoPlainBits = 1, NoHigh = 2, OnlyDc = 3 }

/// <summary>The steps between two levels of a tile: one line for each set, one column for each channel.</summary>
internal sealed class JpegXrQuantizers(int channels)
{
    private const int MaxSets = 16;

    /// <summary>The steps, the set number * channels + the channel.</summary>
    public readonly int[] Steps = new int[MaxSets * channels];

    public int Sets = 1;

    /// <summary>Bits of the set number in each macroblock.</summary>
    public int IndexBits;

    /// <summary>Reads the number of sets and all of them.</summary>
    public void ReadSets(JpegXrBitReader reader, bool isScaled, bool isLow)
    {
        Sets = reader.Read(4) + 1;
        IndexBits = Sets switch { < 2 => 0, < 4 => 1, < 6 => 2, < 10 => 3, _ => 4 };
        for (int set = 0; set < Sets; set++) ReadSet(reader, set, isScaled, isLow);
    }

    public void ReadSet(JpegXrBitReader reader, int set, bool isScaled, bool isLow)
    {
        // 0: one step for all channels, 1: one for the first and one for the others, 2 and 3: one for each.
        int kind = channels > 1 ? reader.Read(2) : 0, index = 0;
        for (int channel = 0; channel < channels; channel++)
        {
            if (channel == 0 || kind > 1 || (kind == 1 && channel == 1)) index = reader.Read(8);
            Steps[(set * channels) + channel] = StepOf(index, isScaled, isLow && channel > 0 ? 0 : 1);
        }
    }

    public void CopyFrom(JpegXrQuantizers other)
    {
        Sets = other.Sets;
        IndexBits = 0;
        other.Steps.CopyTo(Steps, 0);
    }

    private static int StepOf(int index, bool isScaled, int shift)
    {
        if (index == 0) return 1;
        if (isScaled) return index < 16 ? index << shift : (16 + (index & 15)) << ((index >> 4) - 1 + shift);
        return index < 32 ? (index + 3) >> 2 : index < 48 ? (16 + (index & 15) + 1) >> 1 << ((index >> 4) - 2) : (16 + (index & 15)) << ((index >> 4) - 3);
    }
}

/// <summary>Description of one set of planes: the colors, or the transparency that is stored between them.</summary>
internal sealed class JpegXrPlanes
{
    public JpegXrLayout Layout { get; }
    public int Channels { get; }

    /// <summary>The numbers have three more bits than the picture.</summary>
    public bool IsScaled { get; }

    public JpegXrBands Bands { get; }

    /// <summary>Bits that were cut off, or the length of the mantissa of floating point numbers.</summary>
    public int Shift { get; }

    public int ExponentBias { get; }

    /// <summary>The steps for the whole picture, null when each tile has its own.</summary>
    public JpegXrQuantizers? Dc { get; }

    public JpegXrQuantizers? Low { get; }
    public JpegXrQuantizers? High { get; }

    public bool HasSmallChroma => Layout is JpegXrLayout.Yuv420 or JpegXrLayout.Yuv422;

    public JpegXrPlanes(JpegXrBitReader reader, JpegXrDepth depth)
    {
        Layout = (JpegXrLayout)reader.Read(3);
        IsScaled = reader.ReadFlag();
        Bands = (JpegXrBands)reader.Read(4);
        if (!Enum.IsDefined(Layout) || !Enum.IsDefined(Bands)) throw new UserException(T("The picture is damaged."));
        Channels = Layout switch { JpegXrLayout.Gray => 1, JpegXrLayout.Yuvk => 4, JpegXrLayout.Separate => reader.Read(4) + 1, _ => 3 };
        // The place of the small chroma samples and unused bits: no program uses other values than the usual ones.
        reader.Read(Layout switch { JpegXrLayout.Gray or JpegXrLayout.Yuvk => 0, JpegXrLayout.Separate => 4, _ => 8 });

        if (depth is JpegXrDepth.Bit16 or JpegXrDepth.Signed16 or JpegXrDepth.Bit32 or JpegXrDepth.Signed32 or JpegXrDepth.Float) Shift = reader.Read(8);
        if (depth == JpegXrDepth.Float) ExponentBias = (sbyte)reader.Read(8);
        if (Shift >= 32 || (depth == JpegXrDepth.Float && Shift > 23)) throw new UserException(T("The picture is damaged."));

        if (reader.ReadFlag()) Dc = ReadQuantizers(reader, isLow: true);
        if (Bands != JpegXrBands.OnlyDc)
        {
            bool usesDc = reader.ReadFlag();
            Low = usesDc ? Dc : reader.ReadFlag() ? ReadQuantizers(reader, isLow: true) : null;
            if (Bands != JpegXrBands.NoHigh)
            {
                bool usesLow = reader.ReadFlag();
                High = usesLow ? Low : reader.ReadFlag() ? ReadQuantizers(reader, isLow: false) : null;
            }
        }
        reader.Align();
    }

    private JpegXrQuantizers ReadQuantizers(JpegXrBitReader reader, bool isLow)
    {
        var quantizers = new JpegXrQuantizers(Channels);
        quantizers.ReadSet(reader, 0, IsScaled, isLow);
        return quantizers;
    }
}

/// <summary>The start of a JPEG XR stream: size, tiles, kind of the numbers and the place of every packet.</summary>
internal sealed class JpegXrHeader
{
    private const int MacroblockSize = 16;

    /// <summary>Size of the picture without the cut off borders.</summary>
    public int Width { get; }

    public int Height { get; }

    /// <summary>Pixels that are cut off at the left and at the top.</summary>
    public int Left { get; }

    public int Top { get; }

    /// <summary>Number of macroblocks of 16 x 16 pixels.</summary>
    public int Columns { get; }

    public int Rows { get; }

    /// <summary>First macroblock of each tile column and tile row, at the end the number of all macroblocks.</summary>
    public int[] TileLeft { get; }

    public int[] TileTop { get; }

    /// <summary>Each frequency band of a tile has its own packet.</summary>
    public bool IsByFrequency { get; }

    /// <summary>The filter between the blocks: 0 none, 1 between small blocks, 2 between macroblocks, too.</summary>
    public int Overlap { get; }

    /// <summary>The filter stops at the borders of the tiles.</summary>
    public bool HasHardTiles { get; }

    /// <summary>Files of the time before the standard, they use a different filter.</summary>
    public bool IsOldVersion { get; }

    /// <summary>The number of the cut off lowest bits is stored in each tile.</summary>
    public bool HasTrimmedBits { get; }

    public bool IsRedBlueSwapped { get; }

    /// <summary>Black and white pictures: 1 is black.</summary>
    public bool IsInverted { get; }

    public JpegXrColors Colors { get; }
    public JpegXrDepth Depth { get; }
    public JpegXrPlanes Planes { get; }

    /// <summary>The transparency when it is stored together with the colors.</summary>
    public JpegXrPlanes? Alpha { get; }

    /// <summary>Number of packets of a tile.</summary>
    public int PacketsPerTile { get; }

    /// <summary>Place of every packet in the file, -1 for a missing one.</summary>
    public int[] Packets { get; private set; } = [];

    /// <summary>Reads the header at the given place. The list of the packets is left out when only the description is needed.</summary>
    public JpegXrHeader(JpegXrBitReader reader, int offset, bool withPackets)
    {
        if (!reader.TryStart(offset)) throw new UserException(T("The file ends too early. It is damaged or incomplete."));
        ReadOnlySpan<byte> signature = "WMPHOTO\0"u8;
        foreach (byte expected in signature)
            if (reader.Read(8) != expected) throw new UserException(T("The picture is damaged."));
        int version = reader.Read(4), subversion = reader.Read(4);
        if (version != 1 || subversion is not (0 or 1 or 9))
        {
            string format = $"{version}.{subversion}";
            throw new UserException(T($"PS Multi Tools cannot read the JPEG XR format {format}."));
        }
        (IsOldVersion, HasHardTiles) = (subversion == 0, subversion == 9);

        bool hasTiles = reader.ReadFlag();
        IsByFrequency = reader.ReadFlag();
        reader.Read(3); // The direction of the picture: only the one of the container counts.
        bool hasIndex = reader.ReadFlag();
        Overlap = reader.Read(2);
        bool isShort = reader.ReadFlag();
        reader.Read(1); // More than 16 bits are needed: this decoder always has 32.
        bool isCropped = reader.ReadFlag();
        HasTrimmedBits = reader.ReadFlag();
        bool hasStretching = reader.ReadFlag();
        IsRedBlueSwapped = reader.ReadFlag();
        reader.Read(1); // Premultiplied alpha: the pixel format of the container tells it, too.
        bool hasAlpha = reader.ReadFlag();
        Colors = (JpegXrColors)reader.Read(4);
        int depth = reader.Read(4);
        const int InvertedBit1 = 15;
        (Depth, IsInverted) = depth == InvertedBit1 ? (JpegXrDepth.Bit1, true) : ((JpegXrDepth)depth, false);
        if (Overlap > 2 || !Enum.IsDefined(Colors) || !Enum.IsDefined(Depth)) throw new UserException(T("The picture is damaged."));

        long width = (uint)reader.Read(isShort ? 16 : 32) + 1L, height = (uint)reader.Read(isShort ? 16 : 32) + 1L;
        Pictures.CheckSize(width, height);
        int tileColumns = hasTiles ? reader.Read(12) + 1 : 1, tileRows = hasTiles ? reader.Read(12) + 1 : 1;
        if (!hasIndex && (IsByFrequency || tileColumns + tileRows > 2)) throw new UserException(T("The picture is damaged."));
        TileLeft = ReadTiles(reader, tileColumns, isShort);
        TileTop = ReadTiles(reader, tileRows, isShort);
        if (hasStretching)
            for (int i = tileColumns * tileRows; i > 0 && !reader.IsPastEnd; i--) reader.Read(8);

        int right = (int)(-width & (MacroblockSize - 1)), bottom = (int)(-height & (MacroblockSize - 1));
        if (isCropped)
        {
            (Top, Left, bottom, right) = (reader.Read(6), reader.Read(6), reader.Read(6), reader.Read(6));
            if (((width + Left + right) & (MacroblockSize - 1)) + ((height + Top + bottom) & (MacroblockSize - 1)) != 0)
            {
                // Some programs count the cut off pixels as part of the size.
                if ((width & (MacroblockSize - 1)) + (height & (MacroblockSize - 1)) + Left + Top != 0 || width <= right || height <= bottom)
                    throw new UserException(T("The picture is damaged."));
                width -= right;
                height -= bottom;
            }
        }
        (Width, Height) = ((int)width, (int)height);
        (Columns, Rows) = ((Width + Left + right) / MacroblockSize, (Height + Top + bottom) / MacroblockSize);
        SetEnd(TileLeft, Columns);
        SetEnd(TileTop, Rows);
        reader.Align();

        Planes = new JpegXrPlanes(reader, Depth);
        if (hasAlpha) Alpha = new JpegXrPlanes(reader, Depth);
        if (reader.IsPastEnd) throw new UserException(T("The file ends too early. It is damaged or incomplete."));
        if (Alpha is { Layout: not JpegXrLayout.Gray } || (Alpha is { } alpha && alpha.Bands != Planes.Bands)) throw new UserException(T("The picture is damaged."));
        if (Depth == JpegXrDepth.Bit1 && Planes.Channels > 1) throw new UserException(T("The picture is damaged.")); // Black and white has only one plane.

        PacketsPerTile = !IsByFrequency ? 1 : Planes.Bands switch { JpegXrBands.OnlyDc => 1, JpegXrBands.NoHigh => 2, JpegXrBands.NoPlainBits => 3, _ => 4 };
        if (withPackets) ReadPackets(reader, tileColumns * tileRows * PacketsPerTile, hasIndex);
    }

    private static int[] ReadTiles(JpegXrBitReader reader, int count, bool isShort)
    {
        var starts = new int[count + 1];
        for (int i = 1; i < count; i++) starts[i] = starts[i - 1] + reader.Read(isShort ? 8 : 16);
        return starts;
    }

    /// <summary>Every tile needs at least one macroblock.</summary>
    private static void SetEnd(int[] starts, int end)
    {
        starts[^1] = end;
        for (int i = 1; i < starts.Length; i++)
            if (starts[i] <= starts[i - 1]) throw new UserException(T("The picture is damaged."));
    }

    private void ReadPackets(JpegXrBitReader reader, int count, bool hasIndex)
    {
        // Every packet has at least one byte in the list.
        if (hasIndex && (reader.Read(16) != 1 || count > reader.Remaining)) throw new UserException(T("The picture is damaged."));
        var places = new long[count];
        for (int i = 0; i < count && hasIndex; i++) places[i] = ReadOffset(reader);
        // The packets start after one more number, the size of information that nobody needs.
        long start = Math.Max(0, ReadOffset(reader));
        reader.Align();
        start += reader.Position;
        Packets = Array.ConvertAll(places, place => place >= 0 && start + place is >= 0 and <= int.MaxValue ? (int)(start + place) : -1);
    }

    /// <summary>Reads a number with 2, 5 or 9 bytes. -1: there is none.</summary>
    private static long ReadOffset(JpegXrBitReader reader)
    {
        const int FourBytes = 0xFB, EightBytes = 0xFC;
        int first = reader.Read(8);
        if (first < FourBytes) return (first << 8) | reader.Read(8);
        if (first > EightBytes) return -1;
        long high = first == EightBytes ? (long)reader.Read(32) << 32 : 0;
        return high | (uint)reader.Read(32);
    }
}
