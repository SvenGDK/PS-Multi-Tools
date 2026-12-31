using System.Text;

namespace PSMultiTools.Core.Mobile;

/// <summary>A QR code for an address, after ISO/IEC 18004. It uses the versions 1 to 9 with the error correction M, which restores 15 percent of a damaged code.</summary>
public sealed class QrCode
{
    private const int MaxVersion = 9;
    private static readonly int[] CheckSizes = [0, 10, 16, 26, 18, 24, 16, 18, 22, 22], Blocks = [0, 1, 1, 1, 2, 2, 4, 4, 4, 5], Totals = [0, 26, 44, 70, 100, 134, 172, 196, 242, 292];
    private readonly bool[,] dark, isFixed;
    private readonly int version;

    /// <summary>Number of squares on each side.</summary>
    public int Size { get; }

    /// <summary>True for a black square.</summary>
    public bool this[int column, int row] => dark[column, row];

    public QrCode(string text)
    {
        byte[] data = Encoding.UTF8.GetBytes(text);
        version = Enumerable.Range(1, MaxVersion).FirstOrDefault(v => data.Length + 2 <= Capacity(v));
        if (version == 0) throw new ArgumentException("The text is too long.");
        Size = 17 + (4 * version);
        (dark, isFixed) = (new bool[Size, Size], new bool[Size, Size]);
        DrawPatterns();
        DrawData(AddChecks(Encode(data)));

        // The mask makes the pattern even. The best one has the fewest disturbing shapes.
        int best = Enumerable.Range(0, 8).MinBy(mask =>
        {
            Apply(mask);
            int penalty = Rate();
            Invert(mask);
            return penalty;
        });
        Apply(best);
    }

    private static int Capacity(int version) => Totals[version] - (CheckSizes[version] * Blocks[version]);

    /// <summary>Marks the text as bytes, adds its length and fills the rest.</summary>
    private byte[] Encode(byte[] data)
    {
        const int Bytes = 4;
        byte[] result = new byte[Capacity(version)];
        int at = 0;
        Write(Bytes, 4);
        Write(data.Length, 8);
        foreach (byte value in data) Write(value, 8);
        at = (at + Math.Min(4, (result.Length * 8) - at) + 7) / 8;
        for (int pad = 0xEC; at < result.Length; pad ^= 0xEC ^ 0x11) result[at++] = (byte)pad;
        return result;

        void Write(int value, int bits)
        {
            for (int bit = bits - 1; bit >= 0; bit--, at++) result[at >> 3] |= (byte)(((value >> bit) & 1) << (7 - (at & 7)));
        }
    }

    // ----- Error correction

    /// <summary>Divides the data into blocks, calculates the check values and mixes all of it.</summary>
    private byte[] AddChecks(byte[] data)
    {
        int count = Blocks[version], checkSize = CheckSizes[version], longBlocks = Totals[version] % count, shortSize = (Totals[version] / count) - checkSize;
        byte[] factors = Factors(checkSize);
        var parts = new List<byte[]>();
        for (int i = 0, at = 0; i < count; i++)
        {
            int size = shortSize + (i < count - longBlocks ? 0 : 1);
            parts.Add(data[at..(at + size)]);
            at += size;
        }
        var checks = parts.ConvertAll(p => Remainder(p, factors));
        var result = new List<byte>(Totals[version]);
        for (int i = 0; i <= shortSize; i++) result.AddRange(parts.Where(p => i < p.Length).Select(p => p[i]));
        for (int i = 0; i < checkSize; i++) result.AddRange(checks.Select(c => c[i]));
        return [.. result];
    }

    /// <summary>Multiplies in the field GF(256) with the polynomial of the standard.</summary>
    private static byte Multiply(int a, int b)
    {
        int result = 0;
        for (int bit = 7; bit >= 0; bit--)
        {
            result = (result << 1) ^ ((result >> 7) * 0x11D);
            result ^= ((b >> bit) & 1) * a;
        }
        return (byte)result;
    }

    private static byte[] Factors(int size)
    {
        byte[] result = new byte[size];
        result[^1] = 1;
        for (int i = 0, root = 1; i < size; i++, root = Multiply(root, 2))
            for (int j = 0; j < size; j++) result[j] = (byte)(Multiply(result[j], root) ^ (j + 1 < size ? result[j + 1] : 0));
        return result;
    }

    private static byte[] Remainder(byte[] data, byte[] factors)
    {
        byte[] result = new byte[factors.Length];
        foreach (byte value in data)
        {
            int first = value ^ result[0];
            for (int i = 0; i < result.Length; i++) result[i] = (byte)((i + 1 < result.Length ? result[i + 1] : 0) ^ Multiply(factors[i], first));
        }
        return result;
    }

    // ----- Drawing

    private void Set(int column, int row, bool value) => (dark[column, row], isFixed[column, row]) = (value, true);

    private void DrawPatterns()
    {
        for (int i = 0; i < Size; i++)
        {
            Set(6, i, i % 2 == 0);
            Set(i, 6, i % 2 == 0);
        }
        // The three large squares in the corners with their white border.
        foreach (var (x, y) in new[] { (3, 3), (Size - 4, 3), (3, Size - 4) })
            for (int dy = -4; dy <= 4; dy++)
                for (int dx = -4; dx <= 4; dx++)
                    if (x + dx is >= 0 and var column && y + dy is >= 0 and var row && column < Size && row < Size) Set(column, row, Math.Max(Math.Abs(dx), Math.Abs(dy)) is not (2 or 4));

        int[] places = version == 1 ? [] : version < 7 ? [6, Size - 7] : [6, Size / 2, Size - 7];
        foreach (int x in places)
            foreach (int y in places)
                if (!(x == 6 && y == 6) && !(x == 6 && y == Size - 7) && !(x == Size - 7 && y == 6))
                    for (int dy = -2; dy <= 2; dy++) for (int dx = -2; dx <= 2; dx++) Set(x + dx, y + dy, Math.Max(Math.Abs(dx), Math.Abs(dy)) != 1);

        DrawFormat(0);
        if (version < 7) return;
        int check = version;
        for (int i = 0; i < 12; i++) check = (check << 1) ^ ((check >> 11) * 0x1F25);
        int bits = (version << 12) | check;
        for (int i = 0; i < 18; i++)
        {
            int far = Size - 11 + (i % 3), near = i / 3;
            Set(far, near, ((bits >> i) & 1) != 0);
            Set(near, far, ((bits >> i) & 1) != 0);
        }
    }

    /// <summary>Writes the number of the mask into its two places. The value of the error correction M is 0.</summary>
    private void DrawFormat(int mask)
    {
        int check = mask;
        for (int i = 0; i < 10; i++) check = (check << 1) ^ ((check >> 9) * 0x537);
        int bits = ((mask << 10) | check) ^ 0x5412;
        bool Bit(int i) => ((bits >> i) & 1) != 0;
        for (int i = 0; i <= 5; i++) Set(8, i, Bit(i));
        Set(8, 7, Bit(6));
        Set(8, 8, Bit(7));
        Set(7, 8, Bit(8));
        for (int i = 9; i < 15; i++) Set(14 - i, 8, Bit(i));
        for (int i = 0; i < 8; i++) Set(Size - 1 - i, 8, Bit(i));
        for (int i = 8; i < 15; i++) Set(8, Size - 15 + i, Bit(i));
        Set(8, Size - 8, true);
    }

    /// <summary>Fills the free squares in columns of two, from the right to the left, up and down in turns.</summary>
    private void DrawData(byte[] data)
    {
        int at = 0;
        for (int right = Size - 1; right >= 1; right -= 2)
        {
            if (right == 6) right = 5;
            for (int step = 0; step < Size; step++)
                for (int side = 0; side < 2; side++)
                {
                    int column = right - side, row = ((right + 1) & 2) == 0 ? Size - 1 - step : step;
                    if (isFixed[column, row] || at >= data.Length * 8) continue;
                    dark[column, row] = ((data[at >> 3] >> (7 - (at & 7))) & 1) != 0;
                    at++;
                }
        }
    }

    private void Apply(int mask)
    {
        Invert(mask);
        DrawFormat(mask);
    }

    private void Invert(int mask)
    {
        for (int y = 0; y < Size; y++)
            for (int x = 0; x < Size; x++)
                if (!isFixed[x, y])
                    dark[x, y] ^= mask switch
                    {
                        0 => (x + y) % 2, 1 => y % 2, 2 => x % 3, 3 => (x + y) % 3, 4 => ((x / 3) + (y / 2)) % 2,
                        5 => (x * y % 2) + (x * y % 3), 6 => ((x * y % 2) + (x * y % 3)) % 2, _ => (((x + y) % 2) + (x * y % 3)) % 2,
                    } == 0;
    }

    /// <summary>Counts what makes a code hard to read: long lines, large areas, shapes like the corners and too much of one color.</summary>
    private int Rate()
    {
        int result = 0, all = 0;
        for (int turn = 0; turn < 2; turn++)
            for (int y = 0; y < Size; y++)
            {
                int length = 0, history = 0;
                for (int x = 0; x < Size; x++)
                {
                    bool isDark = turn == 0 ? dark[x, y] : dark[y, x];
                    length = x > 0 && isDark == (turn == 0 ? dark[x - 1, y] : dark[y, x - 1]) ? length + 1 : 1;
                    result += length == 5 ? 3 : length > 5 ? 1 : 0;
                    history = ((history << 1) | (isDark ? 1 : 0)) & 0x7FF;
                    if (x >= 10 && history is 0b10111010000 or 0b00001011101) result += 40;
                }
            }
        for (int y = 0; y < Size; y++)
            for (int x = 0; x < Size; x++)
            {
                if (dark[x, y]) all++;
                if (x > 0 && y > 0 && dark[x, y] == dark[x - 1, y] && dark[x, y] == dark[x, y - 1] && dark[x, y] == dark[x - 1, y - 1]) result += 3;
            }
        return result + (Math.Abs((all * 20) - (Size * Size * 10)) / (Size * Size) * 10);
    }
}
