using System.Buffers.Binary;

namespace PSMultiTools.Core.Discs;

/// <summary>LZ4 blocks without frame, as used in ZSO files and in version 2 of CSO.</summary>
public static class Lz4Block
{
    /// <summary>Unpacks a block. Stops when the target is full, because padding may follow the block.</summary>
    /// <returns>Number of bytes written.</returns>
    public static int Decompress(ReadOnlySpan<byte> source, Span<byte> target)
    {
        int from = 0, to = 0;
        while (from < source.Length && to < target.Length)
        {
            int token = source[from++];
            int literals = ReadLength(source, ref from, token >> 4);
            if (literals > source.Length - from) throw Damaged();
            int copy = Math.Min(literals, target.Length - to);
            source.Slice(from, copy).CopyTo(target[to..]);
            from += literals;
            to += copy;
            if (from >= source.Length || to == target.Length) break;

            if (from + 2 > source.Length) throw Damaged();
            int distance = BinaryPrimitives.ReadUInt16LittleEndian(source[from..]);
            from += 2;
            if (distance == 0 || distance > to) throw Damaged();
            int length = Math.Min(ReadLength(source, ref from, token & 15) + Lz4Encoder.MinMatch, target.Length - to);
            // The copied part may overlap itself, that repeats a short pattern.
            for (int done = 0; done < length;)
            {
                int part = Math.Min(distance + done, length - done);
                target.Slice(to - distance, part).CopyTo(target[(to + done)..]);
                done += part;
            }
            to += length;
        }
        return to;
    }

    /// <summary>Packs a block.</summary>
    /// <param name="source">Data up to 256 KB.</param>
    /// <param name="target">Receives the packed block.</param>
    /// <param name="level">1 (fast) to 9 (small).</param>
    /// <returns>Size of the packed block, or 0 when it does not fit into the target.</returns>
    public static int Compress(ReadOnlySpan<byte> source, Span<byte> target, int level = 9) => new Lz4Encoder(source.Length, level).Compress(source, target);

    private static int ReadLength(ReadOnlySpan<byte> source, ref int position, int length)
    {
        if (length < 15) return length;
        while (true)
        {
            if (position >= source.Length) throw Damaged();
            byte more = source[position++];
            length += more;
            if (length < 0) throw Damaged();
            if (more != 255) return length;
        }
    }

    private static InvalidDataException Damaged() => new(T("The compressed block is damaged."));
}

/// <summary>Packs many blocks with the same tables. Not for use from several threads.</summary>
internal sealed class Lz4Encoder(int maxBlock, int level)
{
    public const int MinMatch = 4;
    private const int HashBits = 14;
    private const int MaxDistance = 65535;

    // Rules of the format: the last five bytes are literals and the last match starts at least twelve bytes before the end.
    private const int LastLiterals = 5;
    private const int LastMatch = 12;

    private readonly int[] heads = new int[1 << HashBits];
    private readonly int[] chain = new int[Math.Max(1, maxBlock)];
    private readonly int depth = 1 << Math.Clamp(level, 1, 12);
    private int inserted;

    public int Compress(ReadOnlySpan<byte> source, Span<byte> target)
    {
        ArgumentOutOfRangeException.ThrowIfGreaterThan(source.Length, chain.Length);
        Array.Fill(heads, -1);
        inserted = 0;
        int anchor = 0, to = 0;
        for (int position = 0; position < source.Length - LastMatch;)
        {
            int length = FindMatch(source, position, out int match);
            if (length < MinMatch) { position++; continue; }
            // A longer match one byte later is usually the better choice.
            while (position + 1 < source.Length - LastMatch)
            {
                int better = FindMatch(source, position + 1, out int next);
                if (better <= length) break;
                (position, length, match) = (position + 1, better, next);
            }
            if (!Write(target, ref to, source[anchor..position], position - match, length)) return 0;
            position += length;
            anchor = position;
        }
        return Write(target, ref to, source[anchor..], 0, 0) ? to : 0;
    }

    private int FindMatch(ReadOnlySpan<byte> source, int position, out int match)
    {
        while (inserted <= position)
        {
            int slot = Hash(source, inserted);
            chain[inserted] = heads[slot];
            heads[slot] = inserted++;
        }

        int best = 0, tries = depth, limit = source.Length - LastLiterals - position;
        match = -1;
        for (int candidate = chain[position]; candidate >= 0 && position - candidate <= MaxDistance && tries-- > 0; candidate = chain[candidate])
        {
            if (best > 0 && (best >= limit || source[candidate + best] != source[position + best])) continue;
            int length = source.Slice(candidate, limit).CommonPrefixLength(source.Slice(position, limit));
            if (length > best) (best, match) = (length, candidate);
        }
        return best;
    }

    private static int Hash(ReadOnlySpan<byte> source, int position) => (int)((BinaryPrimitives.ReadUInt32LittleEndian(source[position..]) * 2654435761u) >> (32 - HashBits));

    /// <summary>Writes literals and a match. A length of 0 writes the end of the block. False when the target is full.</summary>
    private static bool Write(Span<byte> target, ref int to, ReadOnlySpan<byte> literals, int distance, int length)
    {
        int extra = length - MinMatch;
        if (to + 1 + ExtraBytes(literals.Length) + literals.Length + (length > 0 ? 2 + ExtraBytes(extra) : 0) > target.Length) return false;
        ref byte token = ref target[to++];
        token = (byte)(Math.Min(literals.Length, 15) << 4);
        WriteLength(target, ref to, literals.Length);
        literals.CopyTo(target[to..]);
        to += literals.Length;
        if (length == 0) return true;
        BinaryPrimitives.WriteUInt16LittleEndian(target[to..], (ushort)distance);
        to += 2;
        token |= (byte)Math.Min(extra, 15);
        WriteLength(target, ref to, extra);
        return true;
    }

    private static int ExtraBytes(int length) => length < 15 ? 0 : ((length - 15) / 255) + 1;

    private static void WriteLength(Span<byte> target, ref int to, int length)
    {
        if (length < 15) return;
        for (length -= 15; length >= 255; length -= 255) target[to++] = 255;
        target[to++] = (byte)length;
    }
}
