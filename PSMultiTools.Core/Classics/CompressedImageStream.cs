using System.Buffers.Binary;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Classics;

/// <summary>
/// Compresses the inner image of a PS4 package (format PFSC) while it is written from the start to the end. Blocks of 64 KB are compressed one by one;
/// blocks that do not get smaller stay as they are.
/// </summary>
internal sealed class CompressedImageStream : Stream
{
    private const int BlockSize = 0x10000, TableStart = 0x400, BlocksPerRound = 128;
    private readonly Stream target;
    private readonly Func<long, bool> mayCompress;
    private readonly long[] offsets;
    private readonly byte[] waiting = new byte[BlocksPerRound * BlockSize], packed = new byte[BlocksPerRound * BlockSize];
    private readonly int[] sizes = new int[BlocksPerRound];
    private readonly byte[] emptyBlock;
    private readonly Operation operation;
    private long firstWaiting;
    private long position;

    /// <param name="target">Empty, seekable stream for the result.</param>
    /// <param name="length">Size of the image, a multiple of 64 KB.</param>
    /// <param name="mayCompress">Tells for the number of a block whether it may be compressed.</param>
    /// <param name="operation">Stops the work when the user cancels.</param>
    public CompressedImageStream(Stream target, long length, Func<long, bool> mayCompress, Operation operation)
    {
        (this.target, this.mayCompress, this.operation, Length) = (target, mayCompress, operation, length);
        offsets = new long[(length / BlockSize) + 1];
        offsets[0] = HeaderSize(length);
        target.Position = offsets[0];
        byte[] buffer = new byte[BlockSize];
        emptyBlock = buffer[..new SmallWindowZlib().Compress(new byte[BlockSize], buffer)];
    }

    public override bool CanRead => false;
    public override bool CanSeek => true;
    public override bool CanWrite => true;
    public override long Length { get; }

    public override long Position
    {
        get => position;
        set
        {
            if (value < firstWaiting * BlockSize || value > Length) throw new NotSupportedException("The image can only be written from the start to the end.");
            while (value >= (firstWaiting + BlocksPerRound) * BlockSize) Flush(BlocksPerRound);
            position = value;
        }
    }

    public override void Write(ReadOnlySpan<byte> buffer)
    {
        while (buffer.Length > 0)
        {
            int start = (int)(position - (firstWaiting * BlockSize)), count = Math.Min(buffer.Length, waiting.Length - start);
            buffer[..count].CopyTo(waiting.AsSpan(start));
            buffer = buffer[count..];
            Position += count;
        }
    }

    public override void Write(byte[] buffer, int offset, int count) => Write(buffer.AsSpan(offset, count));

    /// <summary>Compresses the rest and writes the table with the positions of the blocks.</summary>
    /// <returns>Size of the compressed image.</returns>
    public long Finish()
    {
        long blocks = offsets.Length - 1;
        while (firstWaiting < blocks) Flush((int)Math.Min(BlocksPerRound, blocks - firstWaiting));

        byte[] header = new byte[TableStart];
        "PFSC"u8.CopyTo(header);
        BinaryPrimitives.WriteInt32LittleEndian(header.AsSpan(8), 6);
        BinaryPrimitives.WriteInt32LittleEndian(header.AsSpan(12), BlockSize);
        BinaryPrimitives.WriteInt64LittleEndian(header.AsSpan(16), BlockSize);
        BinaryPrimitives.WriteInt64LittleEndian(header.AsSpan(24), TableStart);
        BinaryPrimitives.WriteInt64LittleEndian(header.AsSpan(32), offsets[0]);
        BinaryPrimitives.WriteInt64LittleEndian(header.AsSpan(40), Length);
        target.Position = 0;
        target.Write(header);
        byte[] table = new byte[offsets.Length * sizeof(long)];
        for (int i = 0; i < offsets.Length; i++) BinaryPrimitives.WriteInt64LittleEndian(table.AsSpan(i * sizeof(long)), offsets[i]);
        target.Write(table);
        target.Flush();
        return offsets[^1];
    }

    public override long Seek(long offset, SeekOrigin origin) => Position = origin switch { SeekOrigin.Begin => offset, SeekOrigin.Current => position + offset, _ => Length + offset };
    public override void Flush() { }
    public override void SetLength(long value) => throw new NotSupportedException();
    public override int Read(byte[] buffer, int offset, int count) => throw new NotSupportedException();

    /// <summary>Space for the header and the table, in steps of 64 KB.</summary>
    private static long HeaderSize(long length) => Math.Max(1, (TableStart + (((length / BlockSize) + 1) * sizeof(long)) + BlockSize - 1) / BlockSize) * BlockSize;

    private void Flush(int count)
    {
        operation.ThrowIfCancelled();
        long first = firstWaiting;
        Parallel.For(0, count, static () => new SmallWindowZlib(), (i, _, zlib) =>
        {
            var source = waiting.AsSpan(i * BlockSize, BlockSize);
            var result = packed.AsSpan(i * BlockSize, BlockSize);
            if (!mayCompress(first + i)) sizes[i] = 0;
            else if (!source.ContainsAnyExcept((byte)0)) { emptyBlock.CopyTo(result); sizes[i] = emptyBlock.Length; }
            else sizes[i] = zlib.Compress(source, result);
            return zlib;
        }, static _ => { });

        for (int i = 0; i < count; i++)
        {
            int size = sizes[i] > 0 ? sizes[i] : BlockSize;
            target.Write((sizes[i] > 0 ? packed : waiting).AsSpan(i * BlockSize, size));
            offsets[first + i + 1] = offsets[first + i] + size;
        }
        Array.Clear(waiting);
        firstWaiting += count;
    }
}
