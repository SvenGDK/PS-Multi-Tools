using System.Buffers.Binary;

namespace PSMultiTools.Core.Classics;

/// <summary>
/// Writes zlib data that never refers back more than 4 KB. Compressed PS4 images need this small window, and the zlib of .NET cannot be limited to it.
/// An instance is not thread-safe and is used again for many blocks.
/// </summary>
internal sealed class SmallWindowZlib
{
    /// <summary>Largest input of one call.</summary>
    public const int MaxInput = 0x10000;

    private const int MinMatch = 3, MaxMatch = 258, MaxDistance = 4096 - MaxMatch - MinMatch - 1, HashSize = 1 << 14, MaxChain = 48, GoodMatch = 64;
    private const int EndOfBlock = 256, LiteralCodes = 286, DistanceCodes = 30, LengthCodes = 19;
    private static readonly byte[] LengthCodeOrder = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15];
    private static readonly (ushort Base, byte Extra)[] Lengths = MakeRanges(3, 28, 4, 8), Distances = MakeRanges(1, 30, 2, 4);
    private static readonly byte[] CodeOfLength = MakeLengthLookup();

    private readonly int[] head = new int[HashSize], previous = new int[MaxInput], tokens = new int[MaxInput];
    private readonly int[] literalCounts = new int[LiteralCodes], distanceCounts = new int[DistanceCodes];
    private int tokenCount, position, bitCount;
    private ulong bits;

    /// <summary>Compresses a block. Returns the number of bytes, or 0 when the result does not fit into <paramref name="target"/>.</summary>
    public int Compress(ReadOnlySpan<byte> source, Span<byte> target)
    {
        ArgumentOutOfRangeException.ThrowIfGreaterThan(source.Length, MaxInput);
        FindMatches(source);
        var literals = HuffmanCode.Create(literalCounts, 15);
        var distances = HuffmanCode.Create(distanceCounts, 15);
        (position, bits, bitCount) = (2, 0, 0);
        // Method 8 with a window of 4 KB, usual compression level.
        (target[0], target[1]) = (0x48, 0x89);
        // Every token needs at most 6 bytes, so checking the space once per token is enough.
        int limit = target.Length - 8;
        WriteTrees(literals.Sizes, distances.Sizes, target);
        for (int i = 0; i < tokenCount; i++)
        {
            if (position > limit) return 0;
            int token = tokens[i], length = token & 0x1FF, distance = token >> 9;
            if (distance == 0) { Write(literals.Codes[length], literals.Sizes[length], target); continue; }
            int code = CodeOfLength[length];
            Write(literals.Codes[257 + code], literals.Sizes[257 + code], target);
            Write((uint)(length - Lengths[code].Base), Lengths[code].Extra, target);
            code = CodeOfDistance(distance);
            Write(distances.Codes[code], distances.Sizes[code], target);
            Write((uint)(distance - Distances[code].Base), Distances[code].Extra, target);
        }
        if (position > limit) return 0;
        Write(literals.Codes[EndOfBlock], literals.Sizes[EndOfBlock], target);
        if (bitCount > 0) Write(0, 8 - bitCount, target);
        BinaryPrimitives.WriteUInt32BigEndian(target[position..], Adler32(source));
        return position + 4;
    }

    /// <summary>Splits the input into single bytes and repetitions: token = length + (distance &lt;&lt; 9), or only the byte.</summary>
    private void FindMatches(ReadOnlySpan<byte> source)
    {
        Array.Fill(head, -1);
        Array.Clear(literalCounts);
        Array.Clear(distanceCounts);
        tokenCount = 0;
        int next = 0, held = 0, heldDistance = 0;
        for (int i = 0; i < source.Length;)
        {
            int length = 0, distance = 0;
            if (i + MinMatch <= source.Length) (length, distance) = LongestMatch(source, i, held);
            // A longer match one byte later is better than the present one.
            if (held >= MinMatch && length <= held)
            {
                AddMatch(held, heldDistance);
                int end = i - 1 + held;
                for (next = i + 1; next < end; next++) Remember(source, next);
                (i, held) = (end, 0);
                continue;
            }
            if (held > 0) AddLiteral(source[i - 1]);
            (held, heldDistance) = (Math.Max(1, length), distance);
            if (length >= GoodMatch)
            {
                AddMatch(length, distance);
                for (next = i + 1; next < i + length; next++) Remember(source, next);
                (i, held) = (i + length, 0);
                continue;
            }
            i++;
        }
        if (held > 0) AddLiteral(source[^1]);
        literalCounts[EndOfBlock] = 1;
    }

    private (int Length, int Distance) LongestMatch(ReadOnlySpan<byte> source, int at, int held)
    {
        int candidate = Remember(source, at), best = MinMatch - 1, distance = 0, limit = Math.Min(MaxMatch, source.Length - at);
        var here = source.Slice(at, limit);
        for (int tries = held >= 32 ? MaxChain / 4 : MaxChain; candidate >= 0 && at - candidate <= MaxDistance && tries > 0; candidate = previous[candidate], tries--)
        {
            if (source[candidate + best] != here[best]) continue;
            int length = here.CommonPrefixLength(source.Slice(candidate, limit));
            if (length <= best) continue;
            (best, distance) = (length, at - candidate);
            if (length == limit) break;
        }
        return distance > 0 ? (best, distance) : (0, 0);
    }

    /// <summary>Notes a position under its first three bytes and returns the last position with the same hash.</summary>
    private int Remember(ReadOnlySpan<byte> source, int at)
    {
        if (at + MinMatch > source.Length) return -1;
        uint hash = ((source[at] | ((uint)source[at + 1] << 8) | ((uint)source[at + 2] << 16)) * 0x9E3779B1) >> 18;
        int last = head[hash];
        previous[at] = last;
        head[hash] = at;
        return last;
    }

    private void AddLiteral(byte value)
    {
        tokens[tokenCount++] = value;
        literalCounts[value]++;
    }

    private void AddMatch(int length, int distance)
    {
        tokens[tokenCount++] = length | (distance << 9);
        literalCounts[257 + CodeOfLength[length]]++;
        distanceCounts[CodeOfDistance(distance)]++;
    }

    /// <summary>Header of a block with own codes: the code sizes, packed with a third code.</summary>
    private void WriteTrees(byte[] literalSizes, byte[] distanceSizes, Span<byte> target)
    {
        int literals = LiteralCodes, distances = DistanceCodes;
        while (literals > 257 && literalSizes[literals - 1] == 0) literals--;
        while (distances > 1 && distanceSizes[distances - 1] == 0) distances--;
        byte[] sizes = [.. literalSizes.AsSpan(0, literals), .. distanceSizes.AsSpan(0, distances)];

        var packed = new List<(int Code, int Extra, int Bits)>();
        for (int i = 0; i < sizes.Length;)
        {
            int run = 1;
            while (i + run < sizes.Length && sizes[i + run] == sizes[i]) run++;
            byte size = sizes[i];
            i += run;
            if (size == 0)
            {
                for (; run >= 11; run -= Math.Min(run, 138)) packed.Add((18, Math.Min(run, 138) - 11, 7));
                if (run >= 3) { packed.Add((17, run - 3, 3)); run = 0; }
            }
            else
            {
                packed.Add((size, 0, 0));
                for (run--; run >= 3; run -= Math.Min(run, 6)) packed.Add((16, Math.Min(run, 6) - 3, 2));
            }
            for (; run > 0; run--) packed.Add((size, 0, 0));
        }

        int[] counts = new int[LengthCodes];
        foreach (var (code, _, _) in packed) counts[code]++;
        var tree = HuffmanCode.Create(counts, 7);
        int used = LengthCodes;
        while (used > 4 && tree.Sizes[LengthCodeOrder[used - 1]] == 0) used--;
        // Last block, own codes.
        Write(0b101, 3, target);
        Write((uint)(literals - 257), 5, target);
        Write((uint)(distances - 1), 5, target);
        Write((uint)(used - 4), 4, target);
        for (int i = 0; i < used; i++) Write(tree.Sizes[LengthCodeOrder[i]], 3, target);
        foreach (var (code, extra, extraBits) in packed)
        {
            Write(tree.Codes[code], tree.Sizes[code], target);
            Write((uint)extra, extraBits, target);
        }
    }

    private void Write(uint value, int count, Span<byte> target)
    {
        bits |= (ulong)value << bitCount;
        for (bitCount += count; bitCount >= 8; bitCount -= 8)
        {
            target[position++] = (byte)bits;
            bits >>= 8;
        }
    }

    private static uint Adler32(ReadOnlySpan<byte> data)
    {
        uint a = 1, b = 0;
        while (data.Length > 0)
        {
            // 5552 additions are possible before 32 bits overflow.
            var part = data[..Math.Min(5552, data.Length)];
            foreach (byte value in part) b += a += value;
            (a, b) = (a % 65521, b % 65521);
            data = data[part.Length..];
        }
        return (b << 16) | a;
    }

    private static int CodeOfDistance(int distance)
    {
        if (distance <= 4) return distance - 1;
        int high = System.Numerics.BitOperations.Log2((uint)(distance - 1));
        return (high * 2) + (((distance - 1) >> (high - 1)) & 1);
    }

    /// <summary>Tables of the format: the first value of each code and the number of bits that follow it.</summary>
    private static (ushort, byte)[] MakeRanges(int first, int count, int perStep, int plain)
    {
        var ranges = new (ushort, byte)[count + (perStep == 4 ? 1 : 0)];
        for (int i = 0, value = first; i < count; i++)
        {
            int extra = i < plain ? 0 : (i / perStep) - 1;
            ranges[i] = ((ushort)value, (byte)extra);
            value += 1 << extra;
        }
        // Length 258 has a code of its own.
        if (perStep == 4) ranges[count] = (MaxMatch, 0);
        return ranges;
    }

    private static byte[] MakeLengthLookup()
    {
        byte[] lookup = new byte[MaxMatch + 1];
        for (int code = 0; code < Lengths.Length; code++)
            for (int length = Lengths[code].Base; length <= MaxMatch; length++) lookup[length] = (byte)code;
        return lookup;
    }

    /// <summary>Sizes and bits of the codes for a number of symbols. The bits are already in the order in which they are written.</summary>
    private readonly record struct HuffmanCode(byte[] Sizes, uint[] Codes)
    {
        public static HuffmanCode Create(ReadOnlySpan<int> counts, int maxSize)
        {
            int[] weights = counts.ToArray();
            byte[] sizes = Measure(weights);
            // Extreme differences lead to codes that are too long. Flatter weights cost almost nothing.
            while (sizes.Max() > maxSize)
            {
                for (int i = 0; i < weights.Length; i++) if (weights[i] > 0) weights[i] = (weights[i] >> 2) + 1;
                sizes = Measure(weights);
            }

            uint[] codes = new uint[sizes.Length];
            uint code = 0;
            for (int size = 1; size <= maxSize; size++, code <<= 1)
                for (int i = 0; i < sizes.Length; i++)
                    if (sizes[i] == size) codes[i] = Reverse(code++, size);
            return new HuffmanCode(sizes, codes);
        }

        private static byte[] Measure(int[] weights)
        {
            byte[] sizes = new byte[weights.Length];
            var queue = new PriorityQueue<int, (long Weight, int Order)>();
            for (int i = 0; i < weights.Length; i++) if (weights[i] > 0) queue.Enqueue(i, (weights[i], i));
            // Decoders expect at least two codes, also when only one symbol is used.
            for (int i = 0; queue.Count < 2; i++) if (weights[i] == 0) queue.Enqueue(i, (0, i));

            int next = weights.Length;
            int[] parents = new int[weights.Length * 2];
            while (queue.Count > 1)
            {
                queue.TryDequeue(out int a, out var first);
                queue.TryDequeue(out int b, out var second);
                parents[a] = parents[b] = next;
                queue.Enqueue(next, (first.Weight + second.Weight, next));
                next++;
            }
            int root = next - 1;
            for (int i = 0; i < weights.Length; i++)
                for (int node = i; parents[node] != 0 && node != root; node = parents[node]) sizes[i]++;
            return sizes;
        }

        private static uint Reverse(uint code, int size)
        {
            uint reversed = 0;
            for (int i = 0; i < size; i++, code >>= 1) reversed = (reversed << 1) | (code & 1);
            return reversed;
        }
    }
}
