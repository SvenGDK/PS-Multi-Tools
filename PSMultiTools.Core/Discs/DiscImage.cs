using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Discs;

/// <summary>
/// A disc image as 2048-byte sectors with its files. Opens ISO, BIN, IMG, MDF, CUE, CSO, ZSO, DAX and VCD (POPS).
/// The content decides, not the file extension.
/// </summary>
public sealed class DiscImage : IDisposable
{
    public const int SectorSize = 2048;

    /// <summary>Size of the header in front of the sectors of a VCD file for POPS.</summary>
    internal const int PopsHeaderSize = 0x100000;

    private readonly IDiscFiles files;

    private DiscImage(Stream data, string format, bool preferUdf)
    {
        (Data, Format) = (data, format);
        IDiscFiles? found = preferUdf ? UdfFiles.Read(data) : null;
        found ??= Iso9660Files.Read(data);
        // Some discs have an empty ISO 9660 part next to the real UDF file system.
        if (found?.List("") is not { Count: > 0 }) found = UdfFiles.Read(data) ?? found;
        files = found ?? throw new UserException(T("It has no file system that PS Multi Tools can read (ISO 9660 or UDF)."));
    }

    /// <summary>The data as 2048-byte sectors. Seekable and read-only.</summary>
    public Stream Data { get; }

    /// <summary>How the image is stored: ISO, BIN, CUE, VCD, CSO, ZSO or DAX.</summary>
    public string Format { get; }

    public string VolumeLabel => files.VolumeLabel;

    /// <param name="path">Image file or CUE sheet.</param>
    /// <param name="preferUdf">True for images whose long file names are only in the UDF part. ISO 9660 may cut names to 8.3 characters.</param>
    public static DiscImage Open(string path, bool preferUdf = false)
    {
        string name = Path.GetFileName(path);
        Stream? data = null;
        try
        {
            (data, string format) = OpenSectors(path);
            return new DiscImage(data, format, preferUdf);
        }
        catch (Exception ex)
        {
            data?.Dispose();
            throw ex switch
            {
                // Errors of the sheet already name the file.
                UserException when FileNames.HasExtension(path, ".cue") && ex.Message.Contains(name, StringComparison.Ordinal) => ex,
                UserException or InvalidDataException => new UserException(T($"{name} is not a readable disc image. {ex.Message}"), ex),
                EndOfStreamException => new UserException(T($"{name} is not a readable disc image. The file ends too early."), ex),
                _ => ex,
            };
        }
    }

    /// <summary>Uses a stream with 2048-byte sectors. The stream is closed with the image.</summary>
    public static DiscImage Open(Stream data) => new(data, "ISO", preferUdf: false);

    /// <summary>Opens the image, or returns null when the file is not a disc image or cannot be read.</summary>
    public static DiscImage? TryOpen(string path)
    {
        try { return Open(path); }
        catch (Exception ex) when (ex is UserException or IOException or UnauthorizedAccessException) { return null; }
    }

    /// <summary>The data track of an image as 2048-byte sectors, without looking for a file system.</summary>
    /// <returns>The stream and the format of the file.</returns>
    public static (Stream Data, string Format) OpenSectors(string path)
    {
        if (FileNames.HasExtension(path, ".cue"))
        {
            var sheet = CueSheet.Load(path);
            var track = sheet.DataTrack ?? throw new UserException(T($"{Path.GetFileName(path)} has no data track. It is an audio CD."));
            var bin = OpenStream(track.File);
            try { return (OpenTrack(bin, track.Offset, track.SectorCount, track.SectorSize, track.DataOffset), "CUE"); }
            catch { bin.Dispose(); throw; }
        }

        var file = OpenStream(path);
        try
        {
            var head = file.ReadUpTo(0, 0x404).Bytes;
            if (CompressedIsoStream.IsCompressed(head))
            {
                var packed = new CompressedIsoStream(file);
                return (packed, packed.Format switch { CompressedIsoFormat.Zso => "ZSO", CompressedIsoFormat.Dax => "DAX", _ => "CSO" });
            }
            if (IsPops(head)) return (OpenRaw(file, PopsHeaderSize) ?? throw new UserException(T("The VCD file has no data track.")), "VCD");
            if (OpenRaw(file, 0) is { } raw) return (raw, "BIN");
            // Mode 2 sectors without the first 16 bytes.
            if (HasVolumeAt(file, (16L * 2336) + 8) && !HasVolumeAt(file, 16L * SectorSize)) return (new SectorStream(file, 0, file.Length / 2336, 2336, 8), "BIN");
            return (file, "ISO");
        }
        catch { file.Dispose(); throw; }
    }

    public bool FileExists(string path) => Find(path) is { IsFolder: false };

    public bool FolderExists(string path) => Normalize(path) is var folder && files.List(folder) is not null;

    /// <summary>A file or folder by its path, or null. Upper and lower case and ";1" do not matter.</summary>
    public DiscEntry? Find(string path)
    {
        path = Normalize(path);
        int cut = path.LastIndexOf('/');
        return files.List(cut < 0 ? "" : path[..cut])?.FirstOrDefault(e => e.Path.Equals(path, StringComparison.OrdinalIgnoreCase));
    }

    /// <summary>Content of a file, or null when it does not exist. Longer files are cut at the maximum size.</summary>
    public byte[]? ReadFile(string path, int maxSize = 16 << 20)
    {
        if (Find(path) is not { IsFolder: false } entry) return null;
        using var stream = files.Open(entry);
        byte[] content = new byte[(int)Math.Min(maxSize, entry.Size)];
        stream.ReadExactly(content);
        return content;
    }

    /// <summary>Opens a file for reading, or returns null when it does not exist.</summary>
    public Stream? OpenFile(string path) => Find(path) is { IsFolder: false } entry ? files.Open(entry) : null;

    /// <summary>Opens a file from <see cref="Files"/>.</summary>
    public Stream OpenFile(DiscEntry entry) => files.Open(entry);

    /// <summary>Files and folders below a folder. "" is the root.</summary>
    public IEnumerable<DiscEntry> Files(string folder = "", bool recursive = false)
    {
        var waiting = new Queue<string>([Normalize(folder)]);
        var seen = new HashSet<long>();
        while (waiting.TryDequeue(out string? current))
        {
            foreach (var entry in files.List(current) ?? [])
            {
                yield return entry;
                // A damaged image may contain a folder that is its own parent.
                if (recursive && entry.IsFolder && entry.Parts.Count > 0 && seen.Add(entry.Parts[0].Offset)) waiting.Enqueue(entry.Path);
            }
        }
    }

    public void Dispose() => Data.Dispose();

    /// <summary>True for a VCD file of POPS.</summary>
    internal static bool IsPops(ReadOnlySpan<byte> head) => head.Length >= 0x404 && head[0] == 0x41 && head.Slice(0x400, 4).SequenceEqual("kHn "u8);

    /// <summary>Raw sectors start with this pattern.</summary>
    internal static ReadOnlySpan<byte> Sync => [0, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0];

    private static FileStream OpenStream(string path) => new(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite, 1 << 16);

    private static string Normalize(string path) => string.Join('/', path.Split('/', '\\').Where(p => p.Length > 0).Select(p => p.LastIndexOf(';') is > 0 and var cut ? p[..cut] : p));

    /// <summary>Complete sectors of 2352 bytes, or 2448 with subchannels. Null when the file does not start with one.</summary>
    private static SectorStream? OpenRaw(Stream file, long start)
    {
        if (!HasSync(file, start)) return null;
        int size = HasSync(file, start + 2352) || !HasSync(file, start + 2448) ? 2352 : 2448;
        var head = file.ReadAt(start, 16).Bytes;
        int offset = head[15] == 1 ? 16 : 24;
        // Some images start with the two seconds before the first track. The sector header tells the position on the disc.
        if (Msf.ReadBcd(head[12..]) is { } position and < Msf.LeadIn)
        {
            long first = start + ((long)(Msf.LeadIn - position) * size);
            if (HasVolumeAt(file, first + (16L * size) + offset)) start = first;
        }
        return new SectorStream(file, start, (file.Length - start) / size, size, offset);
    }

    private static Stream OpenTrack(Stream file, long start, long sectors, int sectorSize, int offset)
    {
        if (sectorSize == SectorSize) return start == 0 && sectors * SectorSize == file.Length ? file : new PartStream(file, start, sectors * SectorSize, ownsSource: true);
        // The sheet is sometimes wrong about the mode, the sector itself is not.
        if (sectorSize == 2352 && HasSync(file, start)) offset = file.ReadAt(start + 15, 1)[0] == 1 ? 16 : 24;
        return new SectorStream(file, start, sectors, sectorSize, offset);
    }

    private static bool HasSync(Stream file, long position) => file.ReadUpTo(position, 12).AsSpan().SequenceEqual(Sync);

    private static bool HasVolumeAt(Stream file, long position) => file.ReadUpTo(position + 1, 5).AsSpan().SequenceEqual("CD001"u8);
}
