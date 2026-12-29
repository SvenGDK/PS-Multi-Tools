namespace PSMultiTools.Core.Imaging;

/// <summary>The samples of one plane in a few lines of macroblocks. Line 0 is the last one of the lines before.</summary>
internal sealed unsafe class JpegXrPlane
{
    private const int Kept = 2;

    public readonly JpegXrTransform Transform;
    public readonly int[] Values;

    /// <summary>Place of the first value and number of values in a line of macroblocks.</summary>
    public readonly int* Start;

    public readonly int LineSize;

    /// <summary>Samples of a macroblock in both directions, in the chosen size.</summary>
    public readonly int Width, Height;

    /// <summary>Only for reduced pictures: what a DC value has to be multiplied with, 65536 is one.</summary>
    private readonly int gain;

    private readonly int columns, detail;

    /// <summary>The last lines of samples before line 0.</summary>
    private readonly int* kept;

    /// <param name="detail">Samples of a macroblock in each direction: 16, 4 (the DC values of the blocks) or 1 (the DC value of the macroblock).</param>
    public JpegXrPlane(JpegXrPlanes planes, int channel, bool[] borders, bool isOld, int overlap, int detail, int lines)
    {
        Transform = new JpegXrTransform(planes, channel, borders, isOld);
        (columns, this.detail) = (borders.Length - 1, detail);
        LineSize = columns * Transform.Size;
        Values = GC.AllocateUninitializedArray<int>((LineSize * lines) + (columns * detail * Kept), pinned: true);
        Start = (int*)System.Runtime.CompilerServices.Unsafe.AsPointer(ref Values[0]);
        kept = Line(lines);
        (Width, Height) = detail == 1 ? (1, 1) : (detail * Transform.Across / 4, detail * Transform.BlockLines / 4);

        // The transform and the filters change the size of the DC values. The numbers were measured with pictures of one color.
        bool isSmall = Transform.Across < 4;
        gain = detail == 4 ? overlap == 0 ? 16384 : 23946
            : (overlap switch { 0 => 4096, 1 => 5987, _ => isSmall ? 9978 : 8750 }) << ((isSmall ? 1 : 0) + (planes.IsScaled && channel > 0 ? 1 : 0));
    }

    public int* Line(int number) => Start + (number * LineSize);

    /// <summary>Moves the last line of macroblocks to line 0. The filter for small planes also needs two lines of samples before it.</summary>
    public void MoveToStart(int last)
    {
        for (int i = 0; i < Kept && Height >= Kept; i++) Collect(last - 1, Height - Kept + i, kept + (i * columns * Width));
        new ReadOnlySpan<int>(Line(last), LineSize).CopyTo(new Span<int>(Start, LineSize));
    }

    /// <summary>Collects one line of samples. It can also be one of the next lines before or after the line of macroblocks.</summary>
    public void Collect(int number, int y, int* target)
    {
        if (y < 0 && number == 0) new ReadOnlySpan<int>(kept + ((Kept + y) * columns * Width), columns * Width).CopyTo(new Span<int>(target, columns * Width));
        else if (y < 0) Collect(Line(number - 1), y + Height, target);
        else if (y >= Height) Collect(Line(number + 1), y - Height, target);
        else Collect(Line(number), y, target);
    }

    /// <summary>Collects one line of samples from the blocks of a line of macroblocks.</summary>
    private void Collect(int* line, int y, int* target)
    {
        int step = Transform.BlockStep, count = columns * Transform.Across;
        if (detail == 16)
        {
            // Order of the samples in a block: 0 1 5 4, 2 3 7 6, 10 11 15 14, 8 9 13 12.
            int* samples = line + ((y >> 2) * 16) + ((y & 3) switch { 0 => 0, 1 => 2, 2 => 10, _ => 8 });
            for (int i = 0; i < count; i++, samples += step, target += 4)
            {
                int a = samples[0], b = samples[1], c = samples[5], d = samples[4];
                target[0] = a;
                target[1] = b;
                target[2] = c;
                target[3] = d;
            }
            return;
        }
        if (detail == 1) (step, count) = (Transform.Size, columns);
        line += y * 16;
        for (int i = 0; i < count; i++) target[i] = (int)((((long)line[i * step] * gain) + 32768) >> 16);
    }
}

/// <summary>Collects lines of samples and brings all planes to the same size. Every thread needs its own object.</summary>
internal sealed unsafe class JpegXrLines
{
    /// <summary>Samples around a new one that the filter for small chroma planes looks at.</summary>
    private const int Taps = 4;

    private readonly JpegXrPlane[] planes;
    private readonly int columns, size, width;
    private readonly int[] values;
    private readonly int*[] targets;

    /// <summary>Four lines for each plane that is stored in another size than the result.</summary>
    private readonly int* spare;

    /// <param name="size">Samples of a macroblock in each direction after it: the size of the first plane, or half of it.</param>
    public JpegXrLines(JpegXrPlane[] planes, int columns, int size)
    {
        (this.planes, this.columns, this.size, width) = (planes, columns, size, columns * 16);
        values = GC.AllocateUninitializedArray<int>(width * planes.Length * (Taps + 1), pinned: true);
        targets = new int*[planes.Length];
        int* start = (int*)System.Runtime.CompilerServices.Unsafe.AsPointer(ref values[0]);
        for (int i = 0; i < targets.Length; i++) targets[i] = start + (i * width);
        spare = start + (planes.Length * width);
    }

    /// <summary>The finished line of a plane.</summary>
    public int* this[int plane] => targets[plane];

    private int* Spare(int plane, int number) => spare + (((plane * Taps) + (number & (Taps - 1))) * width);

    /// <summary>Collects a line of all planes. The lines of a macroblock have to be read one after the other.</summary>
    /// <param name="number">Number of the line of macroblocks in the planes.</param>
    /// <param name="isFirst">There is no line of macroblocks before it, <paramref name="isLast"/> is the same for the end.</param>
    public void Read(int number, int y, bool isFirst, bool isLast)
    {
        for (int i = 0; i < planes.Length; i++)
        {
            var plane = planes[i];
            if (plane.Height < size) Enlarge(plane, i, number, y, isFirst, isLast);
            else if (plane.Height > size) Reduce(plane, i, number, y);
            else ReadLine(plane, number, y, targets[i]);
        }
    }

    /// <summary>Reads a line of a plane and doubles its samples when it is a small chroma plane.</summary>
    private void ReadLine(JpegXrPlane plane, int number, int y, int* target)
    {
        int count = columns * plane.Width;
        if (plane.Width == size)
        {
            plane.Collect(number, y, target);
            return;
        }

        // The source is the second half of the target, it is always read before a new sample gets there.
        int* samples = target + count;
        plane.Collect(number, y, samples);
        int shift = plane.Height < size ? 0 : 5, rounding = shift == 0 ? 0 : 16;
        int a = samples[0], b = a, c = a, d = samples[Math.Min(1, count - 1)];
        for (int x = 0; x < count; x++)
        {
            int e = samples[Math.Min(x + 2, count - 1)];
            target[2 * x] = ((-2 * a) + (9 * b) + (28 * c) - (3 * d) + rounding) >> shift;
            target[(2 * x) + 1] = ((-3 * b) + (28 * c) + (9 * d) - (2 * e) + rounding) >> shift;
            (a, b, c, d) = (b, c, d, e);
        }
    }

    /// <summary>
    /// Makes a line between the lines of a small chroma plane. For even lines the filter needs two lines before and one after the line in the middle, for odd ones it is the other way round.
    /// </summary>
    private void Enlarge(JpegXrPlane plane, int i, int number, int y, bool isFirst, bool isLast)
    {
        bool isOdd = (y & 1) != 0;
        int next = (y >> 1) + (isOdd ? 2 : 1), top = isFirst ? 0 : -2, bottom = isLast ? plane.Height - 1 : next;
        for (int line = y == 0 ? -2 : isOdd ? next : next + 1; line <= next; line++) ReadLine(plane, number, Math.Clamp(line, top, bottom), Spare(i, line));
        int* a = Spare(i, next - 3), b = Spare(i, next - 2), c = Spare(i, next - 1), d = Spare(i, next), target = targets[i];
        int count = columns * size;
        if (isOdd) for (int x = 0; x < count; x++) target[x] = ((-3 * a[x]) + (28 * b[x]) + (9 * c[x]) - (2 * d[x]) + 512) >> 10;
        else for (int x = 0; x < count; x++) target[x] = ((-2 * a[x]) + (9 * b[x]) + (28 * c[x]) - (3 * d[x]) + 512) >> 10;
    }

    /// <summary>Makes one line of two, for pictures in half of the size. The average cannot overflow, it is rounded down first and up afterwards.</summary>
    private void Reduce(JpegXrPlane plane, int i, int number, int y)
    {
        int* first = Spare(i, 0), second = Spare(i, 1), target = targets[i];
        plane.Collect(number, y * 2, first);
        plane.Collect(number, (y * 2) + 1, second);
        for (int x = 0; x < columns * plane.Width; x++) first[x] = (first[x] & second[x]) + ((first[x] ^ second[x]) >> 1);
        for (int x = 0; x < columns * size; x++)
        {
            int a = plane.Width > size ? first[2 * x] : first[x], b = plane.Width > size ? first[(2 * x) + 1] : a;
            target[x] = (a | b) - ((a ^ b) >> 1);
        }
    }
}
