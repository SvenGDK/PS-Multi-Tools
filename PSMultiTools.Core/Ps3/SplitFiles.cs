using System.Globalization;
using System.Text.RegularExpressions;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Discs;

namespace PSMultiTools.Core.Ps3;

/// <summary>
/// Large files in parts for FAT32 drives: "game.iso.0", "game.iso.1" ... for disc images and "file.66600", "file.66601" ... for files of a game folder.
/// </summary>
public static partial class SplitFiles
{
    /// <summary>Size of the parts of a disc image: 4 GB less 64 KB, a multiple of the sector size.</summary>
    public const long IsoPartSize = 0xFFFF0000;

    /// <summary>Size of the parts of a file in a game folder.</summary>
    public const long GameFilePartSize = 0x40000000;

    /// <summary>Files from this size on do not fit on a FAT32 drive.</summary>
    public const long GameFileLimit = 0xFFFF0001;

    /// <summary>The numbers have two digits at most.</summary>
    internal const int MaxParts = 100;

    /// <summary>True for the first part and for all other parts.</summary>
    public static bool IsPart(string path) => PartName().IsMatch(Path.GetFileName(path));

    /// <summary>True for "game.iso.1" or "file.66601", but not for the first part.</summary>
    public static bool IsLaterPart(string path) => PartName().Match(Path.GetFileName(path)) is { Success: true } match && NumberOf(match) != 0;

    /// <summary>All parts of a split file in their order. A file that is not split is returned alone.</summary>
    /// <param name="path">Any part.</param>
    /// <param name="withoutGap">Stops when there are more parts behind a missing one. A disc image tells itself whether it is complete, other files do not.</param>
    public static IReadOnlyList<string> PartsOf(string path, bool withoutGap = false)
    {
        string name = Path.GetFileName(path);
        if (PartName().Match(name) is not { Success: true } match) return !File.Exists(path) && IsPart(path + ".0") && File.Exists(path + ".0") ? PartsOf(path + ".0", withoutGap) : [path];
        // "game.iso.00" is another name than "game.iso.0", so the parts of "game.iso" do not belong to it.
        if (Path.GetFileName(PathOf(path, match, NumberOf(match))) != name) return [path];
        var all = Enumerable.Range(0, MaxParts).Select(i => PathOf(path, match, i)).ToList();
        var parts = all.TakeWhile(File.Exists).ToList();
        if (parts.Count == 0) throw new UserException(T($"The first part of {name} is missing. All parts have to be in the same folder."));
        if (withoutGap && all.Skip(parts.Count + 1).Any(File.Exists)) throw new UserException(T($"Part {Path.GetFileName(all[parts.Count])} is missing."));
        return parts;
    }

    /// <summary>The path of the first part: "file.66605" becomes "file.66600". A file that is not split keeps its path.</summary>
    public static string FirstPartOf(string path) => PartName().Match(Path.GetFileName(path)) is { Success: true } match ? PathOf(path, match, 0) : path;

    /// <summary>The path of the complete file and the number of a part of a game file: "file.66601" belongs to "file" and has the number 1. Null for everything else, also for parts of disc images.</summary>
    internal static (string Whole, int Number)? GamePartOf(string path) => PartName().Match(Path.GetFileName(path)) is { Success: true } match && !match.Groups["iso"].Success
        ? (Path.Combine(Path.GetDirectoryName(path) ?? "", match.Groups["name"].Value), NumberOf(match)) : null;

    /// <summary>The name of the complete file: "game.iso.0" becomes "game.iso".</summary>
    public static string JoinedName(string path) => PartName().Match(Path.GetFileName(path)) is { Success: true } match ? match.Groups["name"].Value : Path.GetFileName(path);

    /// <summary>Splits a disc image into parts. The original stays.</summary>
    /// <returns>The created files.</returns>
    public static IReadOnlyList<string> SplitIso(string iso, string targetFolder, Operation operation, long partSize = IsoPartSize)
    {
        using var source = new FileStream(iso, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 20, FileOptions.SequentialScan);
        if (source.Length <= partSize) throw new UserException(T($"{Path.GetFileName(iso)} is {ByteSize.Format(source.Length)}. Only images over 4 GB have to be split."));
        using var target = new SplitWriter(Path.Combine(targetFolder, Path.GetFileName(iso)), source.Length, split: true, partSize);
        source.CopyBytesTo(target, source.Length, operation, status: T($"Splitting {Path.GetFileName(iso)}"));
        return target.Commit();
    }

    /// <summary>Puts the parts of a split file together. The parts stay.</summary>
    public static string Join(string firstPart, string targetFile, Operation operation)
    {
        var parts = PartsToJoin(firstPart);
        if (parts.Count < 2) throw new UserException(T($"{Path.GetFileName(firstPart)} has no second part. All parts have to be in the same folder."));
        using var source = new SplitFileStream(parts);
        using var target = new OutputFile(targetFile, source.Length);
        source.CopyBytesTo(target.Stream, source.Length, operation, status: T(parts.Count, $"Joining {parts.Count} part", $"Joining {parts.Count} parts"));
        return target.Commit();
    }

    /// <summary>An older, larger image with the same name can have left parts behind a gap. A new image that is complete does not need them.</summary>
    private static IReadOnlyList<string> PartsToJoin(string firstPart)
    {
        var parts = PartsOf(firstPart);
        return IsCompleteImage(parts) ? parts : PartsOf(firstPart, withoutGap: true);
    }

    /// <summary>True when the file system of an image says that nothing is missing.</summary>
    private static bool IsCompleteImage(IReadOnlyList<string> parts)
    {
        if (!PartName().Match(Path.GetFileName(parts[0])).Groups["iso"].Success) return false;
        using var source = new SplitFileStream(parts);
        return Iso9660Files.Read(source) is { SectorCount: > 0 } files && files.SectorCount * Ps3Iso.SectorSize <= source.Length;
    }

    private static int NumberOf(Match match) => int.Parse(match.Groups["number"].Value, CultureInfo.InvariantCulture);

    /// <summary>The path of another part next to the one with this name.</summary>
    private static string PathOf(string path, Match match, int number)
        => Path.Combine(Path.GetDirectoryName(path) ?? "", match.Groups["name"].Value + (match.Groups["iso"].Success ? $".{number}" : $".666{number:00}"));

    [GeneratedRegex(@"^(?<name>.+\.iso)(?<iso>\.)(?<number>[0-9]{1,2})$|^(?<name>.+)\.666(?<number>[0-9]{2})$", RegexOptions.IgnoreCase)]
    private static partial Regex PartName();
}

/// <summary>Several files one after the other as one stream. Writing changes existing data only, the length stays.</summary>
public sealed class SplitFileStream : Stream
{
    private readonly FileStream[] files;
    private readonly long[] starts;
    private long position;

    public SplitFileStream(IReadOnlyList<string> paths, bool writable = false)
    {
        CanWrite = writable;
        files = new FileStream[paths.Count];
        starts = new long[paths.Count];
        try
        {
            for (int i = 0; i < files.Length; i++)
            {
                files[i] = new FileStream(paths[i], FileMode.Open, writable ? FileAccess.ReadWrite : FileAccess.Read, writable ? FileShare.Read : FileShare.ReadWrite, 1 << 16);
                starts[i] = Length;
                Length += files[i].Length;
            }
        }
        catch
        {
            foreach (var file in files) file?.Dispose();
            throw;
        }
    }

    public override bool CanRead => true;

    public override bool CanSeek => true;

    public override bool CanWrite { get; }

    public override long Length { get; }

    public override long Position
    {
        get => position;
        set
        {
            ArgumentOutOfRangeException.ThrowIfNegative(value);
            position = value;
        }
    }

    public override int Read(Span<byte> buffer)
    {
        if (buffer.IsEmpty || position >= Length) return 0;
        var (file, left) = Locate();
        int read = file.Read(buffer[..(int)Math.Min(buffer.Length, left)]);
        position += read;
        return read;
    }

    public override int Read(byte[] buffer, int offset, int count) => Read(buffer.AsSpan(offset, count));

    public override void Write(ReadOnlySpan<byte> buffer)
    {
        if (position + buffer.Length > Length) throw new NotSupportedException("The size of the file cannot change.");
        while (buffer.Length > 0)
        {
            var (file, left) = Locate();
            int count = (int)Math.Min(buffer.Length, left);
            file.Write(buffer[..count]);
            position += count;
            buffer = buffer[count..];
        }
    }

    public override void Write(byte[] buffer, int offset, int count) => Write(buffer.AsSpan(offset, count));

    public override long Seek(long offset, SeekOrigin origin)
        => Position = origin switch { SeekOrigin.Begin => offset, SeekOrigin.Current => position + offset, _ => Length + offset };

    public override void Flush()
    {
        foreach (var file in files) file.Flush();
    }

    public override void SetLength(long value) => throw new NotSupportedException();

    protected override void Dispose(bool disposing)
    {
        if (disposing) foreach (var file in files) file.Dispose();
        base.Dispose(disposing);
    }

    /// <summary>The file at the present position and the number of bytes to its end.</summary>
    private (FileStream File, long Left) Locate()
    {
        int index = files.Length - 1;
        while (index > 0 && (starts[index] > position || files[index].Length == 0)) index--;
        var file = files[index];
        file.Position = position - starts[index];
        return (file, file.Length - file.Position);
    }
}

/// <summary>Writes one file, or several parts when it is too large. Nothing stays without <see cref="Commit"/>.</summary>
public sealed class SplitWriter : Stream
{
    private readonly List<OutputFile> parts = [];
    private readonly string path;
    private readonly long partSize;
    private readonly bool isSplit;
    private long written;

    /// <param name="path">Name of the complete file. The parts get ".0", ".1" ... behind it.</param>
    /// <param name="size">Final size, which decides whether parts are needed.</param>
    /// <param name="split">False writes one file in every case.</param>
    /// <param name="partSize">Size of a part.</param>
    public SplitWriter(string path, long size, bool split, long partSize = SplitFiles.IsoPartSize)
    {
        (this.path, this.partSize) = (Path.GetFullPath(path), partSize);
        isSplit = split && size > partSize;
        string folder = Path.GetDirectoryName(this.path)!;
        Folders.Create(folder);
        DiskSpace.Require(folder, size);
        parts.Add(new OutputFile(NameOf(0)));
    }

    public override bool CanRead => false;

    public override bool CanSeek => false;

    public override bool CanWrite => true;

    public override long Length => written;

    public override long Position { get => written; set => throw new NotSupportedException(); }

    public override void Write(ReadOnlySpan<byte> buffer)
    {
        while (buffer.Length > 0)
        {
            if (isSplit && written == parts.Count * partSize) parts.Add(new OutputFile(NameOf(parts.Count)));
            int count = isSplit ? (int)Math.Min(buffer.Length, (parts.Count * partSize) - written) : buffer.Length;
            parts[^1].Stream.Write(buffer[..count]);
            written += count;
            buffer = buffer[count..];
        }
    }

    public override void Write(byte[] buffer, int offset, int count) => Write(buffer.AsSpan(offset, count));

    /// <summary>Gives the files their names. Parts that are left over from a larger file with the same name are deleted, because they would be read with the new ones.</summary>
    public IReadOnlyList<string> Commit()
    {
        var names = parts.Select(p => p.Commit()).ToList();
        for (int i = parts.Count; isSplit && i < SplitFiles.MaxParts; i++) if (File.Exists($"{path}.{i}")) File.Delete($"{path}.{i}");
        return names;
    }

    public override void Flush() => parts[^1].Stream.Flush();

    public override int Read(byte[] buffer, int offset, int count) => throw new NotSupportedException();

    public override long Seek(long offset, SeekOrigin origin) => throw new NotSupportedException();

    public override void SetLength(long value) => throw new NotSupportedException();

    protected override void Dispose(bool disposing)
    {
        if (disposing) foreach (var part in parts) part.Dispose();
        base.Dispose(disposing);
    }

    private string NameOf(int index) => isSplit ? $"{path}.{index}" : path;
}
