using System.Buffers.Binary;
using System.IO.Hashing;
using System.Text;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Formats;

/// <summary>A BPS patch (format BPS1): the difference between two files with checksums of both and of the patch itself.</summary>
public sealed class BpsPatch
{
    private const int FooterSize = 12;
    private const int MaxSize = 1 << 30;
    private readonly byte[] data;
    private readonly int actions;

    private BpsPatch(byte[] data, int sourceSize, int targetSize, string metadata, int actions)
    {
        (this.data, SourceSize, TargetSize, Metadata, this.actions) = (data, sourceSize, targetSize, metadata, actions);
        (SourceCrc, TargetCrc) = (data.Bytes.U32Le(data.Length - 12), data.Bytes.U32Le(data.Length - 8));
    }

    public int SourceSize { get; }
    public int TargetSize { get; }

    /// <summary>CRC-32 of the file the patch was made for.</summary>
    public uint SourceCrc { get; }
    public uint TargetCrc { get; }

    /// <summary>Free text of the creator, normally empty.</summary>
    public string Metadata { get; }

    /// <summary>Reads a patch and checks its own checksum.</summary>
    public static BpsPatch Parse(byte[] data)
    {
        if (data.Length < 4 + 3 + FooterSize || !data.AsSpan().StartsWith("BPS1"u8)) throw new UserException(T("This is not a BPS patch."));
        if (Checksums.Crc32(data.AsSpan(0, data.Length - 4)) != data.Bytes.U32Le(data.Length - 4)) throw new UserException(T("The patch file is damaged. Its checksum is wrong."));
        int position = 4, end = data.Length - FooterSize;
        long source = ReadNumber(data, ref position, end), target = ReadNumber(data, ref position, end), metadata = ReadNumber(data, ref position, end);
        if (metadata > end - position) throw new UserException(T("The patch file is damaged. Its header is invalid."));
        if (source > MaxSize || target > MaxSize) throw new UserException(T("The patch is made for files over 1 GB, which cannot be patched here."));
        return new BpsPatch(data, (int)source, (int)target, Encoding.UTF8.GetString(data, position, (int)metadata), position + (int)metadata);
    }

    /// <summary>Applies the patch. Stops when the file is not the one the patch was made for.</summary>
    public byte[] Apply(byte[] source, Operation operation)
    {
        uint crc = Checksums.Crc32(source);
        if (source.Length != SourceSize || crc != SourceCrc)
        {
            throw new UserException(Sentences(T("The patch is made for another file."), source.Length == TargetSize && crc == TargetCrc ? T("It is already patched.") : null,
                T($"Needed: {Counts.Bytes(SourceSize)} with CRC-32 {SourceCrc:X8}. Chosen: {Counts.Bytes(source.Length)} with CRC-32 {crc:X8}.")));
        }

        var target = new byte[TargetSize];
        int position = actions, end = data.Length - FooterSize, written = 0;
        long sourceOffset = 0, targetOffset = 0;
        while (position < end)
        {
            long action = ReadNumber(data, ref position, end), length = (action >> 2) + 1;
            if (length > TargetSize - written) throw Damaged();
            int count = (int)length;
            var place = target.AsSpan(written, count);
            switch (action & 3)
            {
                case 0:
                    if (written + count > source.Length) throw Damaged();
                    source.AsSpan(written, count).CopyTo(place);
                    break;
                case 1:
                    if (count > end - position) throw Damaged();
                    data.AsSpan(position, count).CopyTo(place);
                    position += count;
                    break;
                case 2:
                    sourceOffset += ReadSigned(data, ref position, end);
                    if (sourceOffset < 0 || sourceOffset + count > source.Length) throw Damaged();
                    source.AsSpan((int)sourceOffset, count).CopyTo(place);
                    sourceOffset += count;
                    break;
                default:
                    targetOffset += ReadSigned(data, ref position, end);
                    if (targetOffset < 0 || targetOffset >= written) throw Damaged();
                    // The areas can overlap: a short pattern repeats itself.
                    for (int i = 0; i < count; i++) target[written + i] = target[targetOffset++];
                    break;
            }
            written += count;
            operation.Report(written, TargetSize);
        }
        if (written != TargetSize || Checksums.Crc32(target) != TargetCrc) throw new UserException(T("The patched file has a wrong checksum. The patch is damaged."));
        return target;
    }

    /// <summary>Creates a patch that turns one file into another.</summary>
    public static byte[] Create(ReadOnlySpan<byte> source, ReadOnlySpan<byte> target, string metadata = "")
    {
        const int MinMatch = 8;
        var output = new MemoryStream();
        output.Write("BPS1"u8);
        WriteNumber(output, source.Length);
        WriteNumber(output, target.Length);
        byte[] text = Encoding.UTF8.GetBytes(metadata);
        WriteNumber(output, text.Length);
        output.Write(text);

        // The last place of every sequence of eight bytes, found by a hash.
        int[] inSource = Fill(new int[1 << 18]), inTarget = Fill(new int[1 << 18]);
        for (int i = 0; i + MinMatch <= source.Length; i++) inSource[Hash(source[i..])] = i;

        int position = 0, literal = 0, hashed = 0;
        long sourceOffset = 0, targetOffset = 0;
        while (position < target.Length)
        {
            // Unchanged data at the same position needs no address, so it is taken first.
            int length = position < source.Length ? target[position..].CommonPrefixLength(source[position..]) : 0, kind = 0, from = 0;
            if (length < 32 && position + MinMatch <= target.Length)
            {
                for (; hashed < position; hashed++) if (hashed + MinMatch <= target.Length) inTarget[Hash(target[hashed..])] = hashed;
                int key = Hash(target[position..]);
                if (inSource[key] is >= 0 and var s && target[position..].CommonPrefixLength(source[s..]) is var a && a > length + 4) (length, kind, from) = (a, 2, s);
                if (inTarget[key] is >= 0 and var t && target[position..].CommonPrefixLength(target[t..]) is var b && b > length + 4) (length, kind, from) = (b, 3, t);
            }
            if (length < (kind == 0 ? 4 : MinMatch) && !(kind == 0 && length > 0 && position + length == target.Length)) { position++; literal++; continue; }

            Flush(target);
            WriteNumber(output, ((long)(length - 1) << 2) | (uint)kind);
            if (kind == 2) { WriteSigned(output, from - sourceOffset); sourceOffset = from + length; }
            if (kind == 3) { WriteSigned(output, from - targetOffset); targetOffset = from + length; }
            position += length;
        }
        Flush(target);

        Span<byte> number = stackalloc byte[4];
        foreach (uint crc in new[] { Checksums.Crc32(source), Checksums.Crc32(target) })
        {
            BinaryPrimitives.WriteUInt32LittleEndian(number, crc);
            output.Write(number);
        }
        BinaryPrimitives.WriteUInt32LittleEndian(number, Crc32.HashToUInt32(output.GetBuffer().AsSpan(0, (int)output.Length)));
        output.Write(number);
        return output.ToArray();

        void Flush(ReadOnlySpan<byte> all)
        {
            if (literal == 0) return;
            WriteNumber(output, ((long)(literal - 1) << 2) | 1);
            output.Write(all.Slice(position - literal, literal));
            literal = 0;
        }

        static int[] Fill(int[] table) { Array.Fill(table, -1); return table; }

        static int Hash(ReadOnlySpan<byte> at) => (int)((BinaryPrimitives.ReadUInt64LittleEndian(at) * 0x9E3779B97F4A7C15) >> 46);
    }

    private static UserException Damaged() => new(T("The patch file is damaged. It points outside of the files."));

    private static long ReadNumber(byte[] data, ref int position, int end)
    {
        long value = 0, shift = 1;
        while (true)
        {
            if (position >= end || shift > 1L << 42) throw Damaged();
            byte next = data[position++];
            value += (next & 0x7F) * shift;
            if ((next & 0x80) != 0) return value;
            shift <<= 7;
            value += shift;
        }
    }

    private static long ReadSigned(byte[] data, ref int position, int end)
    {
        long value = ReadNumber(data, ref position, end);
        return (value & 1) != 0 ? -(value >> 1) : value >> 1;
    }

    private static void WriteNumber(Stream output, long value)
    {
        while (true)
        {
            byte part = (byte)(value & 0x7F);
            value >>= 7;
            if (value == 0) { output.WriteByte((byte)(part | 0x80)); return; }
            output.WriteByte(part);
            value--;
        }
    }

    private static void WriteSigned(Stream output, long value) => WriteNumber(output, (Math.Abs(value) << 1) | (value < 0 ? 1L : 0));
}
