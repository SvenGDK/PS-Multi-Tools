using System.Runtime.CompilerServices;
using System.Runtime.Intrinsics;

namespace PSMultiTools.Core.Imaging;

/// <summary>
/// Turns the coefficients of a plane into samples. First the 16 low frequencies of each macroblock become the DC values of its blocks, then each block of 4 x 4 is transformed.
/// Filters that overlap the borders follow both steps. A filter needs the lines on both sides of a border, so the functions get the macroblock lines above and below it.
/// Every step only touches its own samples, so several threads can work on different borders.
/// </summary>
internal sealed unsafe class JpegXrTransform
{
    private readonly JpegXrLayout layout;
    private readonly bool isFull, isScaledChroma, isOld;
    private readonly int columns;

    /// <summary>For each macroblock and one more: the filter stops at its left side.</summary>
    private readonly bool[] borders;

    /// <summary>Number of coefficients of a macroblock.</summary>
    public int Size { get; }

    /// <summary>Blocks side by side in a macroblock.</summary>
    public int Across { get; }

    /// <summary>Distance between two blocks that lie side by side.</summary>
    public int BlockStep { get; }

    /// <summary>Lines of blocks in a macroblock.</summary>
    public int BlockLines { get; }

    /// <summary>The first line of blocks that needs the filter at the lower side of its macroblock before it can be transformed.</summary>
    public int FirstLowerLine { get; }

    /// <param name="borders">For each macroblock of a line and one more: the filter stops at its left side.</param>
    public JpegXrTransform(JpegXrPlanes planes, int channel, bool[] borders, bool isOld)
    {
        (layout, this.borders, this.isOld, columns) = (planes.Layout, borders, isOld, borders.Length - 1);
        isFull = channel == 0 || !planes.HasSmallChroma;
        isScaledChroma = planes.IsScaled && channel > 0;
        bool is420 = !isFull && layout == JpegXrLayout.Yuv420;
        (Across, BlockLines, FirstLowerLine) = isFull ? (4, 4, 2) : is420 ? (2, 2, 1) : (2, 4, 3);
        BlockStep = BlockLines * 16;
        Size = Across * BlockStep;
    }

    /// <summary>First step for a line of macroblocks: the low frequencies become the DC values of the blocks.</summary>
    public void TransformLow(int* line)
    {
        for (int x = 0; x < columns; x++, line += Size)
        {
            if (isFull)
            {
                Odd(ref line[32], ref line[48], ref line[96], ref line[112]);
                Odd(ref line[128], ref line[192], ref line[144], ref line[208]);
                OddOdd(ref line[160], ref line[224], ref line[176], ref line[240]);
                Even(ref line[0], ref line[64], ref line[16], ref line[80], 1);
                Even(ref line[0], ref line[192], ref line[48], ref line[240]);
                Even(ref line[64], ref line[128], ref line[112], ref line[176]);
                Even(ref line[16], ref line[208], ref line[32], ref line[224]);
                Even(ref line[80], ref line[144], ref line[96], ref line[160]);
            }
            else if (layout == JpegXrLayout.Yuv420) Even(ref line[0], ref line[32], ref line[16], ref line[48]);
            else
            {
                line[0] -= (line[32] + 1) >> 1;
                line[32] += line[0];
                Even(ref line[0], ref line[64], ref line[16], ref line[80]);
                Even(ref line[32], ref line[96], ref line[48], ref line[112]);
            }
            if (isScaledChroma)
                for (int at = 0; at < Size; at += 16) line[at] *= 2;
        }
    }

    /// <summary>The filter between the DC values. A missing line above or below means that the picture or an independent tile ends there.</summary>
    public void FilterLow(int* above, int* below)
    {
        int* single = isFull || isOld || (above != null && below != null) ? null : below != null ? below : above + BlockStep - 16;
        if (single != null) CorrectCorners(single, isBefore: true);
        for (int x = 0; x <= columns; x++)
        {
            int* up = above == null ? null : above + (x * Size), down = below == null ? null : below + (x * Size);
            int* leftUp = up == null ? null : up - Size, leftDown = down == null ? null : down - Size;
            if (!isFull)
            {
                if (borders[x]) FilterLowChromaBorder(x > 0, leftUp, leftDown, x < columns, up, down);
                else FilterLowChroma(leftUp, up, leftDown, down);
            }
            else if (borders[x])
            {
                if (x > 0) FilterLowBorder(up == null ? null : leftUp + 128, down == null ? null : leftDown + 128);
                if (x < columns) FilterLowBorder(up, down);
            }
            else if (up == null) FilterLowEdge(leftDown + 128, down);
            else if (down == null) FilterLowEdge(leftUp + 160, up + 32);
            else FilterLowCorner(leftUp, up, leftDown, down);
        }
        if (single != null) CorrectCorners(single, isBefore: false);
    }

    /// <summary>Second step: transforms some lines of blocks.</summary>
    public void TransformBlocks(int* line, int first, int end)
    {
        for (int column = 0; column < columns * Across; column++, line += BlockStep)
            for (int block = first; block < end; block++) TransformBlock(line + (block * 16));
    }

    /// <summary>The filter between two lines of blocks. It gets the first block of both lines, a missing one means that the picture or an independent tile ends there.</summary>
    /// <param name="steps">Only for old files with more than 10 bits: size of a step of the high frequencies for each macroblock and one more.</param>
    public void FilterBlocks(int* above, int* below, int* steps)
    {
        for (int column = 0; column <= columns * Across; column++)
        {
            int* up = above == null ? null : above + (column * BlockStep), down = below == null ? null : below + (column * BlockStep);
            int* leftUp = up == null ? null : up - BlockStep, leftDown = down == null ? null : down - BlockStep;
            if (column % Across == 0 && borders[column / Across])
            {
                if (column > 0) FilterRight(leftUp, leftDown);
                if (column < columns * Across) FilterLeft(up, down);
            }
            else if (up == null)
            {
                FilterLine(ref leftDown[5], ref leftDown[4], ref down[0], ref down[1]);
                FilterLine(ref leftDown[7], ref leftDown[6], ref down[2], ref down[3]);
            }
            else if (down == null)
            {
                FilterLine(ref leftUp[15], ref leftUp[14], ref up[10], ref up[11]);
                FilterLine(ref leftUp[13], ref leftUp[12], ref up[8], ref up[9]);
            }
            else
            {
                FilterCorner(leftUp + 12, up + 8, leftDown + 4, down, isOld);
                if (steps != null) Compensate(leftUp + 12, up + 8, leftDown + 4, down, steps[(column + (Across / 2)) / Across]);
            }
        }
    }

    private void FilterLeft(int* up, int* down)
    {
        if (up != null && down != null)
        {
            FilterLine(ref up[10], ref up[8], ref down[0], ref down[2]);
            FilterLine(ref up[11], ref up[9], ref down[1], ref down[3]);
        }
        else if (isOld) return;
        else if (down != null) FilterLine(ref down[0], ref down[1], ref down[2], ref down[3]);
        else FilterLine(ref up[10], ref up[11], ref up[8], ref up[9]);
    }

    private void FilterRight(int* up, int* down)
    {
        if (up != null && down != null)
        {
            FilterLine(ref up[14], ref up[12], ref down[4], ref down[6]);
            FilterLine(ref up[15], ref up[13], ref down[5], ref down[7]);
        }
        else if (isOld) return;
        else if (down != null) FilterLine(ref down[5], ref down[4], ref down[7], ref down[6]);
        else FilterLine(ref up[15], ref up[14], ref up[13], ref up[12]);
    }

    private void FilterLowBorder(int* up, int* down)
    {
        if (up != null && down != null)
        {
            FilterLine(ref up[32], ref up[48], ref down[0], ref down[16]);
            FilterLine(ref up[96], ref up[112], ref down[64], ref down[80]);
        }
        else if (isOld) return;
        else if (down != null) FilterLine(ref down[0], ref down[64], ref down[16], ref down[80]);
        else FilterLine(ref up[32], ref up[96], ref up[48], ref up[112]);
    }

    private void FilterLowEdge(int* left, int* right)
    {
        FilterLine(ref left[0], ref left[64], ref right[0], ref right[64]);
        FilterLine(ref left[16], ref left[80], ref right[16], ref right[80]);
    }

    private void FilterLowCorner(int* leftUp, int* up, int* leftDown, int* down)
    {
        // The same filter as for the samples. The values lie apart and the last step takes them in another order.
        int* values = stackalloc int[16]
        {
            leftUp[240], leftUp[176], leftUp[224], leftUp[160], up[48], up[112], up[32], up[96],
            leftDown[192], leftDown[128], leftDown[208], leftDown[144], down[0], down[64], down[16], down[80],
        };
        FilterCorner(values, values + 4, values + 8, values + 12, isOld, isLow: true);
        (leftUp[240], leftUp[176], leftUp[224], leftUp[160]) = (values[0], values[1], values[2], values[3]);
        (up[48], up[112], up[32], up[96]) = (values[4], values[5], values[6], values[7]);
        (leftDown[192], leftDown[128], leftDown[208], leftDown[144]) = (values[8], values[9], values[10], values[11]);
        (down[0], down[64], down[16], down[80]) = (values[12], values[13], values[14], values[15]);
    }

    /// <summary>The corners of the small chroma planes have no filter. Their difference to the value beside them stays the same when that one changes.</summary>
    private void CorrectCorners(int* line, bool isBefore)
    {
        for (int x = 0; x < columns; x++, line += Size)
        {
            if (!borders[x] && !borders[x + 1]) continue;
            if (borders[x] && borders[x + 1])
            {
                // The decoder of Windows doubles the value of a macroblock that has borders on both sides.
                if (!isBefore && layout == JpegXrLayout.Yuv420) line[0] *= 2;
            }
            else if (borders[x]) line[0] = isBefore ? line[0] - line[BlockStep] : line[0] + line[BlockStep];
            // The value beside a tile with only one macroblock stays the same, all writers and readers do it like this.
            else if (x + 2 > columns || !borders[x + 2]) line[BlockStep] = isBefore ? line[BlockStep] - line[0] : line[BlockStep] + line[0];
        }
    }

    /// <summary>Filters the small chroma planes between two columns of macroblocks, for 4:2:2 also between the blocks inside of the lower line.</summary>
    private void FilterLowChroma(int* leftUp, int* up, int* leftDown, int* down)
    {
        int last = BlockStep - 16;
        if (up == null) FilterPair(ref leftDown[BlockStep], ref down[0]);
        else if (down == null) FilterPair(ref leftUp[BlockStep + last], ref up[last]);
        else FilterSquare(ref leftUp[BlockStep + last], ref up[last], ref leftDown[BlockStep], ref down[0]);
        if (down != null && BlockLines == 4) FilterSquare(ref leftDown[80], ref down[16], ref leftDown[96], ref down[32]);
    }

    private void FilterLowChromaBorder(bool hasLeft, int* leftUp, int* leftDown, bool hasRight, int* up, int* down)
    {
        int last = BlockStep - 16;
        if (up != null && down != null)
        {
            if (hasLeft) FilterPair(ref leftUp[BlockStep + last], ref leftDown[BlockStep]);
            if (hasRight) FilterPair(ref up[last], ref down[0]);
        }
        if (down == null || BlockLines != 4) return;
        if (hasLeft) FilterPair(ref leftDown[80], ref leftDown[96]);
        if (hasRight) FilterPair(ref down[16], ref down[32]);
    }

    /// <summary>One transform: 16 coefficients become 4 x 4 samples in a special order, see <see cref="JpegXrLines"/>.</summary>
    private static void TransformBlock(int* p)
    {
        Even(ref p[0], ref p[1], ref p[2], ref p[3], 1);
        Odd(ref p[5], ref p[4], ref p[7], ref p[6]);
        Odd(ref p[10], ref p[8], ref p[11], ref p[9]);
        OddOdd(ref p[15], ref p[14], ref p[13], ref p[12]);
        Vector128<int> a = Vector128.Load(p), b = Vector128.Load(p + 4), c = Vector128.Load(p + 8), d = Vector128.Load(p + 12);
        Even(ref a, ref b, ref c, ref d);
        a.Store(p);
        b.Store(p + 4);
        c.Store(p + 8);
        d.Store(p + 12);
    }

    /// <summary>The filter for the corner of four blocks: four values of the left upper, the right upper, the left lower and the right lower one.</summary>
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static void FilterCorner(int* leftUp, int* up, int* leftDown, int* down, bool isOld, bool isLow = false)
    {
        Vector128<int> a = Vector128.Load(leftUp), b = Vector128.Load(up), c = Vector128.Load(leftDown), d = Vector128.Load(down);
        Even(ref a, ref b, ref c, ref d);

        int d0 = d[0], d1 = d[1], d2 = d[2], d3 = d[3];
        d3 += d0;
        d2 -= d1;
        int half3 = d3 >> 1, half2 = d2 >> 1;
        d0 -= half3;
        d1 += half2;
        d0 -= ((d1 * 3) + 6) >> 3;
        d1 += ((d0 * 3) + 2) >> 2;
        d0 -= ((d1 * 3) + 4) >> 3;
        d1 -= half2;
        d0 += half3;
        d2 += d1;
        d3 -= d0;
        d = Vector128.Create(d0, d1, d2, d3);

        int c0 = c[0], c1 = c[1], c2 = c[2], c3 = c[3], b0 = b[0], b1 = b[1], b2 = b[2], b3 = b[3];
        Rotate(ref c2, ref c3);
        Rotate(ref c0, ref c1);
        Rotate(ref b1, ref b3);
        Rotate(ref b0, ref b2);
        (b, c) = (Vector128.Create(b0, b1, b2, b3), Vector128.Create(c0, c1, c2, c3));

        a += d;
        d = (a >> 1) - d;
        a += (d + d + d) >> 3;
        d += (a + a + a) >> 4;
        if (!isOld)
        {
            d += a >> 7;
            d -= a >> 10;
        }

        if (isLow) (b, c) = (c, b);
        b -= c;
        a += (d + d + d + Vector128.Create(4)) >> 3;
        d -= b >> 1;
        c = ((a - b) >> 1) - c;
        (a, b, c, d) = (a - c, b + d, d, c);
        if (isLow) (b, c) = (c, b);
        a.Store(leftUp);
        b.Store(up);
        c.Store(leftDown);
        d.Store(down);
    }

    /// <summary>
    /// The old filter changes the brightness of the corner a bit, this takes it back unless a real coefficient can be the reason. The decoder of Windows does not do it for small steps.
    /// </summary>
    private static void Compensate(int* leftUp, int* up, int* leftDown, int* down, int step)
    {
        const int SmallStep = 96;
        if (step <= SmallStep) return;
        for (int i = 0; i < 4; i++)
        {
            int excess = ((((leftUp[i] + up[i] + leftDown[i] + down[i]) >> 1) * 595) + 65536) >> 17;
            if (Math.Abs(excess) >= step) continue;
            int other = (leftUp[i] - leftDown[i] - up[i] + down[i]) >> 1;
            int change = (excess > 0 && other > 0 ? Math.Min(excess, other) : excess < 0 && other < 0 ? Math.Max(excess, other) : 0) >> 1;
            leftUp[i] -= change;
            up[i] += change;
            leftDown[i] += change;
            down[i] -= change;
        }
    }

    /// <summary>The filter for four values in a line across a border, at the corners of the picture for a square.</summary>
    private void FilterLine(ref int first, ref int second, ref int third, ref int fourth)
    {
        int a = first, b = second, c = third, d = fourth;
        a += d;
        b += c;
        d -= (a + 1) >> 1;
        c -= (b + 1) >> 1;
        if (isOld)
        {
            Rotate(ref c, ref d);
            d += (a + 1) >> 1;
            c += (b + 1) >> 1;
            a -= d - (((d * 3) + 16) >> 5);
            b -= c - (((c * 3) + 16) >> 5);
            d += ((a * 3) + 8) >> 4;
            c += ((b * 3) + 8) >> 4;
            a += ((d * 3) + 16) >> 5;
            b += ((c * 3) + 16) >> 5;
        }
        else
        {
            Stretch(ref a, ref d);
            Stretch(ref b, ref c);
            Rotate(ref c, ref d);
            d += (a + 1) >> 1;
            c += (b + 1) >> 1;
            a -= d;
            b -= c;
        }
        (first, second, third, fourth) = (a, b, c, d);
    }

    /// <summary>The filter for two chroma values at a side of the picture.</summary>
    private void FilterPair(ref int first, ref int second)
    {
        int a = first, b = second;
        if (isOld)
        {
            b += (a + 4) >> 3;
            a += (b + 2) >> 2;
            b += (a + 4) >> 3;
        }
        else Turn(ref a, ref b);
        (first, second) = (a, b);
    }

    /// <summary>The filter for one chroma value of each of four macroblocks.</summary>
    private void FilterSquare(ref int first, ref int second, ref int third, ref int fourth)
    {
        int a = first, b = second, c = third, d = fourth;
        a += d;
        b += c;
        d -= (a + 1) >> 1;
        c -= (b + 1) >> 1;
        if (isOld)
        {
            b += (a + 2) >> 2;
            a += (b + 1) >> 1;
            b += (a + 2) >> 2;
        }
        else Turn(ref a, ref b);
        d += (a + 1) >> 1;
        c += (b + 1) >> 1;
        a -= d;
        b -= c;
        (first, second, third, fourth) = (a, b, c, d);
    }

    private static void Turn(ref int a, ref int b)
    {
        b += (a + 2) >> 2;
        a += (b + 1) >> 1;
        a += b >> 5;
        a += b >> 9;
        a += b >> 13;
        b += (a + 2) >> 2;
    }

    private static void Stretch(ref int a, ref int d)
    {
        a += d;
        d = (a >> 1) - d;
        a += (d * 3) >> 3;
        d += (a * 3) >> 4;
        d += a >> 7;
        d -= a >> 10;
        a += ((d * 3) + 4) >> 3;
        d -= a >> 1;
        a += d;
        d = -d;
    }

    /// <summary>Rotation by an eighth of pi.</summary>
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static void Rotate(ref int a, ref int b)
    {
        a -= (b + 1) >> 1;
        b += (a + 1) >> 1;
    }

    /// <summary>The transform of 2 x 2 values.</summary>
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static void Even(ref int first, ref int second, ref int third, ref int fourth, int rounding = 0)
    {
        int a = first + fourth, b = second - third, half = (a - b + rounding) >> 1, c = half - fourth, d = half - third;
        (first, second, third, fourth) = (a - d, b + c, c, d);
    }

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static void Even(ref Vector128<int> first, ref Vector128<int> second, ref Vector128<int> third, ref Vector128<int> fourth)
    {
        Vector128<int> a = first + fourth, b = second - third, half = (a - b) >> 1, c = half - fourth, d = half - third;
        (first, second, third, fourth) = (a - d, b + c, c, d);
    }

    /// <summary>The transform of 2 x 2 values that are rotated in one direction.</summary>
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static void Odd(ref int first, ref int second, ref int third, ref int fourth)
    {
        int a = first, b = second, c = third, d = fourth;
        b += d;
        a -= c;
        d -= b >> 1;
        c += (a + 1) >> 1;
        a -= ((b * 3) + 4) >> 3;
        b += ((a * 3) + 4) >> 3;
        c -= ((d * 3) + 4) >> 3;
        d += ((c * 3) + 4) >> 3;
        c -= (b + 1) >> 1;
        d = ((a + 1) >> 1) - d;
        b += c;
        a -= d;
        (first, second, third, fourth) = (a, b, c, d);
    }

    /// <summary>The transform of 2 x 2 values that are rotated in both directions.</summary>
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static void OddOdd(ref int first, ref int second, ref int third, ref int fourth)
    {
        int a = first, b = second, c = third, d = fourth;
        d += a;
        c -= b;
        int halfD = d >> 1, halfC = c >> 1;
        a -= halfD;
        b += halfC;
        a -= ((b * 3) + 3) >> 3;
        b += ((a * 3) + 3) >> 2;
        a -= ((b * 3) + 4) >> 3;
        b -= halfC;
        a += halfD;
        c += b;
        d -= a;
        (first, second, third, fourth) = (a, -b, -c, d);
    }
}
