using PSMultiTools.Core.Discs;

namespace PSMultiTools.Core.Classics;

/// <summary>A piece of a <see cref="JoinedStream"/>: a part of a file, bytes in memory, or zeros.</summary>
public readonly record struct StreamPart(long Length)
{
    public string? File { get; private init; }
    public long Offset { get; private init; }
    public ReadOnlyMemory<byte> Data { get; private init; }

    public static StreamPart FromFile(string file, long offset, long length) => new(length) { File = file, Offset = offset };

    public static StreamPart FromBytes(ReadOnlyMemory<byte> data) => new(data.Length) { Data = data };

    public static StreamPart Zeros(long length) => new(length);
}

/// <summary>Reads parts of several files one after the other as if they were one file.</summary>
public sealed class JoinedStream : ReadOnlyStream
{
    private readonly (long Start, StreamPart Part)[] parts;
    private readonly Dictionary<string, Stream> files = [];
    private readonly Func<string, Stream> open;

    /// <param name="parts">The parts in the order in which they are read.</param>
    /// <param name="open">Opens a file. Default is the file itself, but it can also be the content of a compressed image.</param>
    public JoinedStream(IEnumerable<StreamPart> parts, Func<string, Stream>? open = null)
    {
        this.open = open ?? (static file => new FileStream(file, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 16, FileOptions.SequentialScan));
        var list = new List<(long, StreamPart)>();
        long position = 0;
        foreach (var part in parts.Where(p => p.Length > 0)) { list.Add((position, part)); position += part.Length; }
        this.parts = [.. list];
        Length = position;
    }

    public override long Length { get; }

    protected override int ReadCore(long position, Span<byte> buffer)
    {
        int index = Array.BinarySearch(parts, (position, default), Comparer<(long Start, StreamPart Part)>.Create((a, b) => a.Start.CompareTo(b.Start)));
        var (start, part) = parts[index >= 0 ? index : ~index - 1];
        long inside = position - start;
        buffer = buffer[..(int)Math.Min(buffer.Length, part.Length - inside)];
        if (part.File is { } file)
        {
            if (!files.TryGetValue(file, out var stream)) files[file] = stream = open(file);
            stream.Position = part.Offset + inside;
            stream.ReadExactly(buffer);
        }
        else if (part.Data.Length > 0) part.Data.Span.Slice((int)inside, buffer.Length).CopyTo(buffer);
        else buffer.Clear();
        return buffer.Length;
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing) foreach (var stream in files.Values) stream.Dispose();
        base.Dispose(disposing);
    }
}
