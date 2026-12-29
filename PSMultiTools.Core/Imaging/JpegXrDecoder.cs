using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Imaging;

/// <summary>Receives a line of the picture: one line of numbers for each color channel and one for the transparency when it is stored between them. Several threads call it.</summary>
internal unsafe delegate void JpegXrLineHandler(int y, int*[] lines);

/// <summary>Decodes a JPEG XR stream. It works on a few lines of macroblocks at a time, only their coefficients are in memory.</summary>
internal sealed unsafe class JpegXrDecoder
{
    // Lines of macroblocks that are decoded together. Enough work for all threads, but not too much for the caches of the processor.
    private const int BatchLines = 8, SmallPicture = 64;
    private const int Bands = 4, BlockSize = 16;

    private readonly JpegXrHeader header;
    private readonly int columns, rows, tileColumns, detail, size, sets;

    /// <summary>The planes of the colors, after them the transparency when it is stored between them.</summary>
    private readonly JpegXrPlane[] planes;

    private readonly int[][] colorValues, alphaValues;
    private readonly JpegXrTile[] tiles;
    private readonly JpegXrBitReader[] readers;
    private readonly JpegXrLines[] lines;

    /// <summary>For each line of macroblocks and one more: the filter stops above it.</summary>
    private readonly bool[] splits;

    /// <summary>Only for old files with more than 10 bits: size of a step of the high frequencies for colors and transparency, line of macroblocks and macroblock.</summary>
    private readonly int[]? steps;

    /// <summary>Size of the picture after the reduction.</summary>
    public int Width { get; }

    public int Height { get; }

    /// <param name="reduction">1, 2, 4, 8 or 16: how much smaller the picture gets.</param>
    public JpegXrDecoder(byte* data, int length, JpegXrHeader header, int reduction)
    {
        (this.header, columns, rows, tileColumns) = (header, header.Columns, header.Rows, header.TileLeft.Length - 1);
        (detail, size) = (reduction < 4 ? BlockSize : reduction < 16 ? 4 : 1, BlockSize / reduction);
        (Width, Height) = ((header.Width + reduction - 1) / reduction, (header.Height + reduction - 1) / reduction);
        sets = header.Alpha is null ? 1 : 2;

        bool[] borders = new bool[columns + 1];
        splits = new bool[rows + 1];
        borders[0] = borders[columns] = splits[0] = splits[rows] = true;
        if (header.HasHardTiles)
        {
            foreach (int x in header.TileLeft) borders[x] = true;
            foreach (int y in header.TileTop) splits[y] = true;
        }

        int channels = header.Planes.Channels, lineCount = Math.Min(BatchLines, rows) + 1;
        planes = new JpegXrPlane[channels + sets - 1];
        for (int i = 0; i < planes.Length; i++)
            planes[i] = new JpegXrPlane(i < channels ? header.Planes : header.Alpha!, i < channels ? i : 0, borders, header.IsOldVersion, header.Overlap, detail, lineCount);
        colorValues = Array.ConvertAll(planes[..channels], plane => plane.Values);
        alphaValues = Array.ConvertAll(planes[channels..], plane => plane.Values);
        bool hasFewBits = header.Colors != JpegXrColors.Rgbe && header.Depth is JpegXrDepth.Bit1 or JpegXrDepth.Bit5 or JpegXrDepth.Bit565 or JpegXrDepth.Bit8 or JpegXrDepth.Bit10;
        if (header.IsOldVersion && !hasFewBits) steps = new int[sets * (lineCount + 1) * (columns + 1)];

        // Bands that are not needed for a small picture can only be left out when they have packets of their own.
        bool withLow = detail > 1 || !header.IsByFrequency, withHigh = detail > 4 || !header.IsByFrequency;
        tiles = new JpegXrTile[tileColumns * sets];
        for (int i = 0; i < tiles.Length; i++)
        {
            int column = i / sets;
            tiles[i] = new JpegXrTile(i % sets == 0 ? header.Planes : header.Alpha!, header.TileLeft[column + 1] - header.TileLeft[column], withLow, withHigh);
        }
        readers = new JpegXrBitReader[tileColumns * Bands];
        for (int i = 0; i < readers.Length; i++) readers[i] = new JpegXrBitReader(data, length);
        lines = new JpegXrLines[lineCount];
        for (int i = 0; i < lines.Length; i++) lines[i] = new JpegXrLines(planes, columns, size);
    }

    /// <summary>Decodes the whole picture.</summary>
    public void Decode(JpegXrLineHandler handler, Operation operation)
    {
        for (int first = 0; first < rows; first += BatchLines)
        {
            // Line 0 of the planes is the last one of the batch before, it waits for the filter at its lower side.
            int start = first - 1, count = Math.Min(BatchLines, rows - first), from = first == 0 ? 1 : 0;
            bool isLast = first + count == rows;
            Run(tileColumns, column => ReadTiles(column, start, count, operation));
            if (steps != null) CompleteSteps(count);

            if (detail > 1)
            {
                Run(planes.Length * count, i => planes[i / count].Transform.TransformLow(planes[i / count].Line((i % count) + 1)));
                int borders = isLast ? count + 1 : count;
                Run(planes.Length * borders, i => FinishLow(planes[i / borders], (i % borders) + 1, start + (i % borders) + 1));
                if (detail > 4 && header.Overlap > 0) Run(planes.Length * borders, i => FilterBlocks(i / borders, (i % borders) + 1, start + (i % borders) + 1));
            }

            Run((isLast ? count + 1 : count) - from, i => Write(from + i, start + from + i, handler));
            if (isLast) break;
            foreach (var plane in planes) plane.MoveToStart(count);
        }
        // All threads work with addresses that belong to arrays of this object.
        GC.KeepAlive(this);
    }

    private void Run(int count, Action<int> action)
    {
        if (count > 1 && columns * rows > SmallPicture) Parallel.For(0, count, action);
        else
            for (int i = 0; i < count; i++) action(i);
    }

    /// <summary>Reads the coefficients of some lines of macroblocks in one tile column.</summary>
    /// <param name="start">Number of the line in the picture that belongs to line 0 of the planes.</param>
    private void ReadTiles(int column, int start, int count, Operation operation)
    {
        int left = header.TileLeft[column], width = header.TileLeft[column + 1] - left, channels = header.Planes.Channels;
        var colors = tiles[column * sets];
        var alpha = sets > 1 ? tiles[(column * sets) + 1] : null;
        Span<int> places = stackalloc int[planes.Length];
        for (int number = 1; number <= count; number++)
        {
            operation.ThrowIfCancelled();
            int row = Array.IndexOf(header.TileTop, start + number);
            if (row >= 0) StartTile(column, row);

            for (int i = 0; i < planes.Length; i++)
            {
                int size = planes[i].Transform.Size;
                places[i] = (number * planes[i].LineSize) + (left * size);
                Array.Clear(planes[i].Values, places[i], width * size);
            }
            for (int x = 0; x < width; x++)
            {
                int set = colors.Read(x, colorValues, places[..channels]);
                if (steps != null) StepsOf(0, number)[left + x] = colors.HighStep(set);
                if (alpha != null)
                {
                    set = alpha.Read(x, alphaValues, places[channels..]);
                    if (steps != null) StepsOf(1, number)[left + x] = alpha.HighStep(set);
                }
                for (int i = 0; i < planes.Length; i++) places[i] += planes[i].Transform.Size;
            }
            colors.EndRow();
            alpha?.EndRow();
        }
    }

    /// <summary>Finds the packets of a tile and reads the sizes of the steps, which are at the start of each band.</summary>
    private void StartTile(int column, int row)
    {
        int first = ((row * tileColumns) + column) * header.PacketsPerTile, trimmed = 0;
        var dc = StartPacket(readers[column * Bands], header.Packets[first]) ?? throw new UserException(T("The picture is damaged."));
        if (!header.IsByFrequency && header.HasTrimmedBits) trimmed = dc.Read(4);

        JpegXrBitReader? low = dc, high = dc, plain = header.Planes.Bands == JpegXrBands.All ? dc : null;
        if (header.IsByFrequency)
        {
            low = header.PacketsPerTile > 1 && detail > 1 ? StartPacket(readers[(column * Bands) + 1], header.Packets[first + 1]) : null;
            high = header.PacketsPerTile > 2 && detail > 4 ? StartPacket(readers[(column * Bands) + 2], header.Packets[first + 2]) : null;
            plain = header.PacketsPerTile > 3 && detail > 4 ? StartPacket(readers[(column * Bands) + 3], header.Packets[first + 3]) : null;
            if ((low is null && header.PacketsPerTile > 1 && detail > 1) || (high is null && header.PacketsPerTile > 2 && detail > 4)) throw new UserException(T("The picture is damaged."));
            // Without the packet of the lowest bits the picture is only less exact.
            if (plain != null && header.HasTrimmedBits) trimmed = plain.Read(4);
        }

        var found = tiles.AsSpan(column * sets, sets);
        // The transparency always has all bits.
        for (int i = 0; i < found.Length; i++) found[i].Start(new JpegXrReaders(dc, low, high, plain), i == 0 ? trimmed : 0);
        foreach (var tile in found) tile.ReadDcSteps();
        foreach (var tile in found) tile.ReadLowSteps();
        foreach (var tile in found) tile.ReadHighSteps();
    }

    /// <summary>Moves the reader behind the header of a packet. Null: there is no packet.</summary>
    private static JpegXrBitReader? StartPacket(JpegXrBitReader reader, int place)
    {
        if (place < 0 || !reader.TryStart(place) || reader.Read(24) != 1) return null;
        reader.Read(8); // The lowest bits of the number of the tile and the kind of the packet.
        return reader;
    }

    private Span<int> StepsOf(int set, int number) => steps.AsSpan(((set * (lines.Length + 1)) + number) * (columns + 1), columns + 1);

    /// <summary>The filter at the right and at the lower side of the picture uses the steps of the last macroblock.</summary>
    private void CompleteSteps(int count)
    {
        for (int i = 0; i < sets; i++)
        {
            for (int number = 1; number <= count; number++) StepsOf(i, number)[columns] = StepsOf(i, number)[columns - 1];
            StepsOf(i, count + 1).Fill(StepsOf(i, count)[columns]);
        }
    }

    /// <summary>Completes the DC values at the upper side of a line of macroblocks and transforms the blocks that only waited for them.</summary>
    /// <param name="number">Number of the line in the planes, <paramref name="y"/> is its number in the picture.</param>
    private void FinishLow(JpegXrPlane plane, int number, int y)
    {
        var transform = plane.Transform;
        int* above = y > 0 ? plane.Line(number - 1) : null, below = y < rows ? plane.Line(number) : null;
        if (header.Overlap > 1)
        {
            if (!splits[y]) transform.FilterLow(above, below);
            else
            {
                if (above != null) transform.FilterLow(above, null);
                if (below != null) transform.FilterLow(null, below);
            }
        }
        if (detail <= 4) return;
        if (above != null) transform.TransformBlocks(above, transform.FirstLowerLine, transform.BlockLines);
        if (below != null) transform.TransformBlocks(below, 0, transform.FirstLowerLine);
    }

    /// <summary>Filters the borders between the blocks around the upper side of a line of macroblocks.</summary>
    private void FilterBlocks(int index, int number, int y)
    {
        var plane = planes[index];
        var transform = plane.Transform;
        int* above = y > 0 ? plane.Line(number - 1) : null, below = y < rows ? plane.Line(number) : null;
        int last = transform.BlockLines - 1;
        fixed (int* step = steps == null ? default : StepsOf(index < header.Planes.Channels ? 0 : 1, number))
        {
            for (int block = transform.FirstLowerLine; block <= last && above != null; block++)
                transform.FilterBlocks(above + ((block - 1) * BlockSize), above + (block * BlockSize), step);
            if (!splits[y]) transform.FilterBlocks(above + (last * BlockSize), below, step);
            else
            {
                if (above != null) transform.FilterBlocks(above + (last * BlockSize), null, step);
                if (below != null) transform.FilterBlocks(null, below, step);
            }
            for (int block = 1; block < transform.FirstLowerLine && below != null; block++)
                transform.FilterBlocks(below + ((block - 1) * BlockSize), below + (block * BlockSize), step);
        }
    }

    /// <summary>Hands over the finished pixels of a line of macroblocks.</summary>
    private void Write(int number, int y, JpegXrLineHandler handler)
    {
        // Whole lines of macroblocks can be outside of the visible part.
        if (y < header.Top / BlockSize || y > (header.Top + header.Height - 1) / BlockSize) return;
        var source = lines[number];
        int reduction = BlockSize / size, left = header.Left / reduction, top = header.Top / reduction, channels = header.Planes.Channels;
        var visible = new int*[planes.Length];
        for (int i = 0; i < visible.Length; i++) visible[i] = source[i] + left;
        for (int inner = 0; inner < size; inner++)
        {
            source.Read(number, inner, y == 0, y == rows - 1);
            int line = (y * size) + inner - top;
            if (line < 0 || line >= Height) continue;
            JpegXrNumbers.Convert(header, visible, Width);
            if (sets > 1) JpegXrNumbers.ConvertAlpha(header, visible[channels], Width);
            handler(line, visible);
        }
    }
}
