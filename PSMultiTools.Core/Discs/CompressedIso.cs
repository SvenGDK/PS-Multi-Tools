using System.Buffers.Binary;
using System.IO.Compression;
using System.Numerics;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Discs;

/// <summary>Writes and unpacks compressed disc images (CSO, ZSO, DAX).</summary>
public static class CompressedIso
{
    public const int DefaultBlockSize = 2048;
    private const int BatchBytes = 4 << 20;

    /// <summary>Compresses a disc image. A CSO or ZSO file as source is converted.</summary>
    /// <param name="source">ISO or another image. The content is not checked.</param>
    /// <param name="target">CSO or ZSO file. An existing file is replaced.</param>
    /// <param name="level">1 (fast) to 9 (small).</param>
    /// <param name="blockSize">2048 works everywhere. Larger blocks (a power of two up to 262144) save space, but not every reader knows them.</param>
    /// <param name="operation">Progress and cancellation.</param>
    /// <param name="format">CSO version 1 when nothing is given.</param>
    /// <returns>Size of the new file.</returns>
    public static long Compress(string source, string target, int level, int blockSize, Operation operation, CompressedIsoFormat format = CompressedIsoFormat.Cso)
    {
        ArgumentOutOfRangeException.ThrowIfLessThan(level, 1);
        ArgumentOutOfRangeException.ThrowIfGreaterThan(level, 9);
        if (format == CompressedIsoFormat.Dax) throw new NotSupportedException("DAX files can only be read.");
        if (!BitOperations.IsPow2(blockSize) || blockSize is < DefaultBlockSize or > CompressedIsoStream.MaxBlockSize)
            throw new UserException(T("The block size has to be a power of two from 2048 to 262144."));
        using var input = OpenPlain(source);
        long size = input.Length, blocks = (size + blockSize - 1) / blockSize;
        if (size == 0) throw new UserException(T($"{Path.GetFileName(source)} is empty."));
        if (blocks >= int.MaxValue / 4) throw new UserException(T($"{Path.GetFileName(source)} is too large for this block size."));

        // Positions are stored in 31 bits. Larger files are aligned to 2, 4, ... bytes.
        long first = CompressedIsoStream.HeaderSize + (4 * (blocks + 1));
        int shift = 0;
        while ((first + (1L << shift) + (blocks * blockSize)) >> shift > int.MaxValue) shift++;
        int align = 1 << shift;

        using var output = new OutputFile(target);
        var file = output.Stream;
        byte[] table = new byte[4 * (blocks + 1)];
        file.WriteZeros(Aligned(first, align));

        int batch = Math.Max(1, BatchBytes / blockSize);
        byte[] plain = new byte[batch * blockSize], packed = new byte[batch * blockSize];
        var results = new (int Length, bool IsLz4)[batch];
        var options = new ParallelOptions { CancellationToken = operation.Token };
        string name = Path.GetFileName(target);
        operation.Report(0, size, T($"Writing {name}"));
        for (long done = 0; done < blocks; done += batch)
        {
            int count = (int)Math.Min(batch, blocks - done);
            int wanted = (int)Math.Min((long)count * blockSize, size - (done * blockSize));
            input.ReadExactly(plain, 0, wanted);
            // The last block is filled up with zeros. The header keeps the real size.
            plain.AsSpan(wanted, (count * blockSize) - wanted).Clear();
            Parallel.For(0, count, options, () => new BlockPacker(blockSize, level, format), (i, _, packer) =>
            {
                results[i] = packer.Pack(plain.AsMemory(i * blockSize, blockSize), packed.AsSpan(i * blockSize, blockSize), align);
                return packer;
            }, packer => packer.Dispose());

            for (int i = 0; i < count; i++)
            {
                var (length, isLz4) = results[i];
                uint entry = checked((uint)(file.Position >> shift));
                bool flag = format == CompressedIsoFormat.Cso2 ? isLz4 : length == 0;
                BinaryPrimitives.WriteUInt32LittleEndian(table.AsSpan((int)(4 * (done + i))), flag ? entry | 0x80000000 : entry);
                file.Write(length == 0 ? plain : packed, i * blockSize, length == 0 ? blockSize : length);
                file.WriteZeros(Aligned(file.Position, align) - file.Position);
            }
            operation.Report((done + count) * blockSize, size);
        }
        BinaryPrimitives.WriteUInt32LittleEndian(table.AsSpan((int)(4 * blocks)), (uint)(file.Position >> shift));

        long total = file.Position;
        file.Position = 0;
        file.Write(Header(format, size, blockSize, shift));
        file.Write(table);
        output.Commit();
        return total;
    }

    /// <summary>Writes the original image of a CSO, ZSO or DAX file.</summary>
    public static void Decompress(string source, string target, Operation operation)
    {
        using var file = new FileStream(source, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 20);
        using var input = new CompressedIsoStream(file, leaveOpen: true);
        using var output = new OutputFile(target, input.Length);
        int blockSize = input.BlockSize, batch = Math.Max(1, BatchBytes / blockSize);
        byte[] plain = new byte[batch * blockSize];
        var places = new (long Offset, int Length, CompressedIsoStream.Packing Method)[batch];
        var options = new ParallelOptions { CancellationToken = operation.Token };
        operation.Report(0, input.Length, T($"Writing {Path.GetFileName(target)}"));
        for (long done = 0; done < input.BlockCount; done += batch)
        {
            int count = (int)Math.Min(batch, input.BlockCount - done);
            var packed = new byte[count][];
            for (int i = 0; i < count; i++)
            {
                places[i] = input.Locate(done + i);
                packed[i] = file.ReadAt(places[i].Offset, places[i].Length);
            }
            try { Parallel.For(0, count, options, i => input.Unpack(done + i, places[i].Method, packed[i], plain.AsSpan(i * blockSize, blockSize))); }
            catch (AggregateException ex) when (ex.InnerExceptions[0] is InvalidDataException damaged) { throw new UserException(Titled(Path.GetFileName(source), damaged.Message), ex); }
            int size = (int)Math.Min((long)count * blockSize, input.Length - (done * blockSize));
            output.Stream.Write(plain, 0, size);
            operation.Report((done * blockSize) + size, input.Length);
        }
        output.Commit();
    }

    private static Stream OpenPlain(string path)
    {
        var file = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 20, FileOptions.SequentialScan);
        try
        {
            if (!CompressedIsoStream.IsCompressed(file.ReadUpTo(0, 4))) { file.Position = 0; return file; }
            return new CompressedIsoStream(file);
        }
        catch { file.Dispose(); throw; }
    }

    private static long Aligned(long position, int align) => (position + align - 1) / align * align;

    private static byte[] Header(CompressedIsoFormat format, long size, int blockSize, int shift)
    {
        byte[] header = new byte[CompressedIsoStream.HeaderSize];
        (format == CompressedIsoFormat.Zso ? "ZISO"u8 : "CISO"u8).CopyTo(header);
        BinaryPrimitives.WriteInt32LittleEndian(header.AsSpan(4), CompressedIsoStream.HeaderSize);
        BinaryPrimitives.WriteInt64LittleEndian(header.AsSpan(8), size);
        BinaryPrimitives.WriteInt32LittleEndian(header.AsSpan(16), blockSize);
        header[20] = (byte)(format == CompressedIsoFormat.Cso2 ? 2 : 1);
        header[21] = (byte)shift;
        return header;
    }

    /// <summary>Packs blocks on one thread.</summary>
    private sealed class BlockPacker(int blockSize, int level, CompressedIsoFormat format) : IDisposable
    {
        private readonly ZLibCompressionOptions options = new() { CompressionLevel = level };
        private readonly MemoryStream memory = new(blockSize * 2);
        private readonly Lz4Encoder? lz4 = format == CompressedIsoFormat.Cso ? null : new Lz4Encoder(blockSize, level);
        private readonly byte[] second = new byte[blockSize];

        /// <summary>Length of the packed block, or 0 when packing does not save space.</summary>
        public (int Length, bool IsLz4) Pack(ReadOnlyMemory<byte> plain, Span<byte> target, int align)
        {
            int length = 0;
            bool isLz4 = false;
            if (format != CompressedIsoFormat.Zso)
            {
                memory.SetLength(0);
                using (var deflate = new DeflateStream(memory, options, leaveOpen: true)) deflate.Write(plain.Span);
                if (memory.Length < blockSize)
                {
                    length = (int)memory.Length;
                    memory.GetBuffer().AsSpan(0, length).CopyTo(target);
                }
            }
            if (lz4 is not null)
            {
                int other = lz4.Compress(plain.Span, second);
                // LZ4 unpacks faster, so it wins when both have the same size.
                if (other > 0 && (length == 0 || other <= length)) { second.AsSpan(0, other).CopyTo(target); length = other; isLz4 = true; }
            }
            // With the alignment the block may be as large as the original. Version 2 even relies on the size to find plain blocks.
            return length > 0 && Aligned(length, align) < blockSize ? (length, isLz4) : (0, false);
        }

        public void Dispose() => memory.Dispose();
    }
}
