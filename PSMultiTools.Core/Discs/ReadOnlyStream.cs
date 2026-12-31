namespace PSMultiTools.Core.Discs;

/// <summary>Base of seekable streams that can only be read.</summary>
public abstract class ReadOnlyStream : Stream
{
    private long position;

    public sealed override bool CanRead => true;

    public sealed override bool CanSeek => true;

    public sealed override bool CanWrite => false;

    public sealed override long Position
    {
        get => position;
        set
        {
            ArgumentOutOfRangeException.ThrowIfNegative(value);
            position = value;
        }
    }

    public sealed override int Read(byte[] buffer, int offset, int count) => Read(buffer.AsSpan(offset, count));

    public sealed override int Read(Span<byte> buffer)
    {
        if (buffer.IsEmpty || position >= Length) return 0;
        int count = ReadCore(position, buffer[..(int)Math.Min(buffer.Length, Length - position)]);
        position += count;
        return count;
    }

    public sealed override long Seek(long offset, SeekOrigin origin) => Position = origin switch
    {
        SeekOrigin.Begin => offset,
        SeekOrigin.Current => position + offset,
        _ => Length + offset,
    };

    public sealed override void Flush() { }

    public sealed override void SetLength(long value) => throw new NotSupportedException();

    public sealed override void Write(byte[] buffer, int offset, int count) => throw new NotSupportedException();

    /// <summary>Reads at a position. The buffer is not empty and never reaches beyond the end.</summary>
    /// <returns>Number of bytes, at least one.</returns>
    protected abstract int ReadCore(long position, Span<byte> buffer);
}

/// <summary>One or several parts of another stream as one stream.</summary>
public sealed class PartStream : ReadOnlyStream
{
    /// <summary>The offset of a part that is not stored. It reads as zeros.</summary>
    internal const long Zeros = -1;

    private readonly Stream source;
    private readonly (long Offset, long Length)[] parts;
    private readonly bool ownsSource;

    public PartStream(Stream source, long offset, long length, bool ownsSource = false) : this(source, [(offset, length)], ownsSource) { }

    /// <param name="source">Seekable stream.</param>
    /// <param name="parts">The parts in the order in which they are read.</param>
    /// <param name="ownsSource">True to close the source with this stream.</param>
    public PartStream(Stream source, IReadOnlyList<(long Offset, long Length)> parts, bool ownsSource = false)
    {
        (this.source, this.parts, this.ownsSource) = (source, [.. parts], ownsSource);
        Length = this.parts.Sum(p => p.Length);
    }

    public override long Length { get; }

    protected override int ReadCore(long position, Span<byte> buffer)
    {
        foreach (var (offset, length) in parts)
        {
            if (position >= length) { position -= length; continue; }
            buffer = buffer[..(int)Math.Min(buffer.Length, length - position)];
            if (offset == Zeros) { buffer.Clear(); return buffer.Length; }
            // The table of a damaged disc can name places behind the end of the image.
            if (offset + position >= source.Length) throw new EndOfStreamException();
            source.Position = offset + position;
            int read = source.Read(buffer);
            return read > 0 ? read : throw new EndOfStreamException();
        }
        return 0;
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing && ownsSource) source.Dispose();
        base.Dispose(disposing);
    }
}

/// <summary>The user data of raw CD sectors as one stream, for example the 2048 bytes inside of each 2352-byte sector.</summary>
public sealed class SectorStream : ReadOnlyStream
{
    private const int BufferedSectors = 32;
    private readonly Stream source;
    private readonly long start;
    private readonly long sectors;
    private readonly int sectorSize;
    private readonly int dataOffset;
    private readonly int dataSize;
    private readonly bool leaveOpen;
    private readonly byte[] buffer;
    private long first = -1;
    private int count;

    /// <param name="source">Stream with the raw sectors.</param>
    /// <param name="start">Position of the first sector.</param>
    /// <param name="sectors">Number of sectors.</param>
    /// <param name="sectorSize">Size of a raw sector: 2352, 2448 or 2336.</param>
    /// <param name="dataOffset">Position of the user data in the sector: 16 for mode 1, 24 for mode 2.</param>
    /// <param name="dataSize">Number of bytes to take from each sector.</param>
    /// <param name="leaveOpen">True when the source is closed by somebody else.</param>
    public SectorStream(Stream source, long start, long sectors, int sectorSize, int dataOffset, int dataSize = 2048, bool leaveOpen = false)
    {
        ArgumentOutOfRangeException.ThrowIfGreaterThan(dataOffset + dataSize, sectorSize);
        (this.source, this.start, this.sectors, this.sectorSize, this.dataOffset, this.dataSize, this.leaveOpen) = (source, start, sectors, sectorSize, dataOffset, dataSize, leaveOpen);
        buffer = new byte[BufferedSectors * sectorSize];
    }

    public override long Length => sectors * dataSize;

    protected override int ReadCore(long position, Span<byte> target)
    {
        int done = 0;
        while (done < target.Length)
        {
            var (sector, inside) = Math.DivRem(position + done, dataSize);
            if (first < 0 || sector < first || sector >= first + count) Load(sector);
            int part = (int)Math.Min(target.Length - done, dataSize - inside);
            buffer.AsSpan((int)((sector - first) * sectorSize) + dataOffset + (int)inside, part).CopyTo(target[done..]);
            done += part;
        }
        return done;
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing && !leaveOpen) source.Dispose();
        base.Dispose(disposing);
    }

    private void Load(long sector)
    {
        int wanted = (int)Math.Min(BufferedSectors, sectors - sector);
        first = -1;
        source.Position = start + (sector * sectorSize);
        source.ReadExactly(buffer, 0, wanted * sectorSize);
        (first, count) = (sector, wanted);
    }
}
