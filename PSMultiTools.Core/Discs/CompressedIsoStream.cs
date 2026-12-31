using System.Buffers;
using System.IO.Compression;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Discs;

/// <summary>Formats of compressed disc images.</summary>
public enum CompressedIsoFormat
{
    /// <summary>CSO version 1, for the PSP and all emulators.</summary>
    Cso,

    /// <summary>CSO version 2: each block uses deflate or LZ4.</summary>
    Cso2,

    /// <summary>ZSO: LZ4, unpacks faster than CSO.</summary>
    Zso,

    /// <summary>DAX, an old PSP format. Only for reading.</summary>
    Dax,
}

/// <summary>CSO (version 1 and 2), ZSO or DAX file as stream of the original image. Read-only and seekable.</summary>
public sealed class CompressedIsoStream : ReadOnlyStream
{
    internal const int HeaderSize = 0x18;
    internal const int MaxBlockSize = 0x40000;
    private const uint Flag = 0x80000000;
    private const int DaxHeaderSize = 0x20;
    private const int DaxBlockSize = 0x2000;
    private readonly Stream source;
    private readonly bool leaveOpen;
    private readonly uint[] index;
    private readonly ushort[]? daxSizes;
    private readonly bool[]? daxPlain;
    private readonly int shift;
    private readonly byte[] block;
    private long current = -1;

    public CompressedIsoStream(Stream source, bool leaveOpen = false)
    {
        (this.source, this.leaveOpen) = (source, leaveOpen);
        var head = source.ReadUpTo(0, DaxHeaderSize).Bytes;
        if (!IsCompressed(head) || head.Length < HeaderSize) throw new UserException(T("This is not a CSO, ZSO or DAX file."));
        if (head[0] == 'D')
        {
            if (head.Length < DaxHeaderSize) throw new EndOfStreamException();
            Format = CompressedIsoFormat.Dax;
            Length = head.U32Le(4);
            BlockSize = DaxBlockSize;
            uint version = head.U32Le(8), areas = head.U32Le(12);
            if (version > 1) throw new UserException(T($"DAX version {version} is not supported."));
            if (Length == 0) throw new UserException(T("The header of the compressed image is damaged."));
            int frames = (int)((Length + DaxBlockSize - 1) / DaxBlockSize);
            index = ReadNumbers(DaxHeaderSize, frames);
            daxSizes = new ushort[frames];
            var sizes = source.ReadAt(DaxHeaderSize + (4L * frames), 2 * frames).Bytes;
            for (int i = 0; i < frames; i++) daxSizes[i] = sizes.U16Le(2 * i);
            daxPlain = new bool[frames];
            if (version == 1 && areas > 0)
            {
                if (areas > frames) throw Damaged(0);
                uint[] ranges = ReadNumbers(DaxHeaderSize + (6L * frames), (int)areas * 2);
                for (int i = 0; i < ranges.Length; i += 2)
                    for (long frame = ranges[i]; frame < Math.Min(frames, (long)ranges[i] + ranges[i + 1]); frame++) daxPlain[frame] = true;
            }
        }
        else
        {
            byte version = head[0x14];
            Format = head[0] == 'Z' ? CompressedIsoFormat.Zso : version == 2 ? CompressedIsoFormat.Cso2 : CompressedIsoFormat.Cso;
            Length = (long)head.U64Le(8);
            uint size = head.U32Le(0x10);
            shift = head[0x15];
            if (version > 2) throw new UserException(T($"CSO version {version} is not supported."));
            if (size is < 0x200 or > MaxBlockSize || Length <= 0 || shift > 20) throw new UserException(T("The header of the compressed image is damaged."));
            BlockSize = (int)size;
            long blocks = ((Length - 1) / size) + 1;
            // The size of the header is not reliable. Many programs write 0, the table always follows at 0x18.
            if (HeaderSize + (4 * (blocks + 1)) > source.Length) throw new UserException(T("The compressed image is incomplete."));
            index = ReadNumbers(HeaderSize, (int)blocks + 1);
        }
        block = new byte[BlockSize];
    }

    public CompressedIsoFormat Format { get; }

    /// <summary>Bytes of the original image in one compressed block.</summary>
    public int BlockSize { get; }

    /// <summary>Size of the original image.</summary>
    public override long Length { get; }

    internal long BlockCount => ((Length - 1) / BlockSize) + 1;

    public static CompressedIsoStream Open(string path)
    {
        var file = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite, 1 << 17);
        try { return new CompressedIsoStream(file); }
        catch { file.Dispose(); throw; }
    }

    /// <summary>True when the first bytes belong to a CSO, ZSO or DAX file.</summary>
    public static bool IsCompressed(ReadOnlySpan<byte> head) => head.StartsWith("CISO"u8) || head.StartsWith("ZISO"u8) || head.StartsWith("DAX\0"u8);

    protected override int ReadCore(long position, Span<byte> buffer)
    {
        var (number, inside) = Math.DivRem(position, BlockSize);
        if (number != current)
        {
            current = -1;
            var place = Locate(number);
            byte[] packed = ArrayPool<byte>.Shared.Rent(Math.Max(1, place.Length));
            try
            {
                source.Position = place.Offset;
                source.ReadExactly(packed, 0, place.Length);
                Unpack(number, place.Method, packed.AsMemory(0, place.Length), block);
            }
            finally { ArrayPool<byte>.Shared.Return(packed); }
            current = number;
        }
        int count = Math.Min(buffer.Length, BlockSize - (int)inside);
        block.AsSpan((int)inside, count).CopyTo(buffer);
        return count;
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing && !leaveOpen) source.Dispose();
        base.Dispose(disposing);
    }

    /// <summary>Bytes of the original image in a block. Only the last one can be shorter.</summary>
    internal int SizeOf(long number) => (int)Math.Min(BlockSize, Length - (number * BlockSize));

    /// <summary>Where a block is stored and how it is packed.</summary>
    internal (long Offset, int Length, Packing Method) Locate(long number)
    {
        if (daxSizes is not null) return (index[number], daxSizes[number], daxPlain![number] ? Packing.None : Packing.Zlib);
        long start = (long)(index[number] & ~Flag) << shift, end = (long)(index[number + 1] & ~Flag) << shift;
        bool flag = (index[number] & Flag) != 0;
        // Alignment can make a block longer than its data, never longer than twice the original.
        if (end < start || end - start > (BlockSize * 2L) + (1L << shift)) throw Damaged(number);
        int length = (int)(end - start);
        var method = Format switch
        {
            CompressedIsoFormat.Cso2 => length >= BlockSize ? Packing.None : flag ? Packing.Lz4 : Packing.Deflate,
            _ when flag => Packing.None,
            CompressedIsoFormat.Zso => Packing.Lz4,
            _ => Packing.Deflate,
        };
        // The last block may end at the end of the file, before the length that the table names.
        return (start, (int)Math.Min(method == Packing.None ? SizeOf(number) : length, Math.Max(0, source.Length - start)), method);
    }

    /// <summary>Unpacks one block into the target. Can be used from several threads.</summary>
    internal void Unpack(long number, Packing method, ReadOnlyMemory<byte> packed, Span<byte> target)
    {
        int wanted = SizeOf(number), written = 0;
        try
        {
            switch (method)
            {
                case Packing.None:
                    written = Math.Min(wanted, packed.Length);
                    packed.Span[..written].CopyTo(target);
                    break;
                case Packing.Lz4:
                    written = Lz4Block.Decompress(packed.Span, target[..wanted]);
                    break;
                default:
                    if (!System.Runtime.InteropServices.MemoryMarshal.TryGetArray(packed, out var array)) array = packed.ToArray();
                    using (var memory = new MemoryStream(array.Array!, array.Offset, array.Count, writable: false))
                    using (Stream unpacker = method == Packing.Zlib ? new ZLibStream(memory, CompressionMode.Decompress) : new DeflateStream(memory, CompressionMode.Decompress))
                    {
                        written = unpacker.ReadAtLeast(target[..wanted], wanted, throwOnEndOfStream: false);
                        // zlib data ends with a checksum, which is only compared at its end.
                        if (method == Packing.Zlib) unpacker.CopyTo(Stream.Null);
                    }
                    break;
            }
        }
        catch (InvalidDataException) { throw Damaged(number); }
        if (written < wanted) throw Damaged(number);
    }

    private uint[] ReadNumbers(long offset, int count)
    {
        var data = source.ReadAt(offset, checked(4 * count)).Bytes;
        uint[] numbers = new uint[count];
        for (int i = 0; i < count; i++) numbers[i] = data.U32Le(4 * i);
        return numbers;
    }

    private static InvalidDataException Damaged(long number) => new(T($"The compressed image is damaged in block {number}."));

    internal enum Packing
    {
        None,
        Deflate,
        Zlib,
        Lz4,
    }
}
