using System.Globalization;
using System.IO.Compression;
using System.Text;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Imaging;

namespace PSMultiTools.Core.Formats;

/// <summary>What a file in a resource container is.</summary>
public enum RcoKind
{
    Picture,
    Sound,
    Text,
    Other,
}

/// <summary>A file in a resource container.</summary>
/// <param name="Path">Table and name with extension, for example "texturetable/icon_ok.png".</param>
/// <param name="Offset">Position in the file area.</param>
/// <param name="StoredSize">Size in the container.</param>
public sealed record RcoEntry(string Path, RcoKind Kind, int Offset, int StoredSize, int Size, bool IsPacked)
{
    public string Name => Path[(Path.LastIndexOf('/') + 1)..];
    public string Folder => Path[..Math.Max(0, Path.LastIndexOf('/'))];
}

/// <summary>What is written besides the files themselves.</summary>
/// <param name="TexturesAsPng">DDS textures also as PNG.</param>
/// <param name="TextAsXml">String tables and the list of all entries also as XML.</param>
public sealed record RcoOptions(bool TexturesAsPng = false, bool TextAsXml = false);

/// <summary>Resource container (.rco) of PS Vita, PS4 and PS5 with pictures, sounds, string tables and layouts of system apps.</summary>
public sealed class RcoFile
{
    private readonly byte[] data;
    private readonly RcoDocument document;

    private RcoFile(string path, byte[] data, RcoDocument document) => (Path, this.data, this.document) = (path, data, document);

    public string Path { get; }
    public IReadOnlyList<RcoEntry> Entries { get; private set; } = [];

    public static RcoFile Open(string path)
    {
        string name = System.IO.Path.GetFileName(path);
        if (ByteSize.OfFile(path) > 1 << 30) throw new UserException(T($"{name} is too large for a resource file."));
        byte[] data = File.ReadAllBytes(path);
        if (data.AsSpan().StartsWith("\0PRF"u8)) throw new UserException(T($"{name} is a PSP or PS3 resource file. Open it with the tool \"PS3 and PSP resource files\"."));
        if (!data.AsSpan().StartsWith("RCOF"u8)) throw new UserException(T($"{name} is not a PS Vita, PS4 or PS5 resource file."));
        var file = new RcoFile(path, data, RcoDocument.Parse(data));
        file.Entries = file.ReadEntries();
        return file;
    }

    /// <summary>The unpacked content of a file.</summary>
    public byte[] Read(RcoEntry entry) => entry.IsPacked ? Unpack(entry.Offset, entry.StoredSize)! : Stored(entry.Offset, entry.StoredSize).ToArray();

    /// <summary>The list of all entries with their values as XML.</summary>
    public string ToXml()
    {
        var names = Entries.GroupBy(e => e.Offset).ToDictionary(g => g.Key, g => g.First().Path);
        return document.ToXml(a => names.GetValueOrDefault(a.Offset, ""));
    }

    /// <summary>Writes files into a folder and returns their number. Files that cannot be converted are named in the log.</summary>
    public int Extract(string folder, IReadOnlyCollection<RcoEntry> entries, RcoOptions options, Operation operation)
    {
        int done = 0;
        foreach (var entry in entries)
        {
            operation.ThrowIfCancelled();
            operation.Report(done++, entries.Count, T($"Extracting {entry.Name}"));
            string target = FileNames.CombineInside(folder, entry.Path);
            byte[] content = Read(entry);
            OutputFile.WriteAllBytes(target, content);
            if (options.TexturesAsPng && DdsImage.IsDds(content)) TryConvert(entry, operation, () => OutputFile.WriteAllBytes(target + ".png", DdsImage.ToPng(content)));
            if (options.TextAsXml && RcoDocument.IsDocument(content))
                TryConvert(entry, operation, () => OutputFile.WriteAllText(target + ".xml", RcoDocument.Parse(content).ToXml()));
        }
        if (options.TextAsXml) OutputFile.WriteAllText(System.IO.Path.Combine(folder, "entries.xml"), ToXml());
        return done;
    }

    private static void TryConvert(RcoEntry entry, Operation operation, Action convert)
    {
        try { convert(); }
        catch (UserException ex) { operation.Log(Titled(entry.Path, ex.Message)); }
    }

    private List<RcoEntry> ReadEntries()
    {
        var entries = new List<RcoEntry>();
        var used = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var counters = new Dictionary<string, int>();
        Walk(document.Root, "");
        return entries;

        void Walk(RcoNode node, string folder)
        {
            foreach (var file in node.Attributes.Where(a => a.Type == RcoValue.File && a.Size > 0))
            {
                // "origsize" is the unpacked size. When it is the stored size, the file is not packed.
                bool isPlain = file.Name == "src" && int.TryParse(node["origsize"], CultureInfo.InvariantCulture, out int original) && original == file.Size;
                byte[]? unpacked = isPlain ? null : Unpack(file.Offset, file.Size);
                var (kind, extension) = Recognize(unpacked ?? Stored(file.Offset, file.Size));
                string name = node["id"];
                if (name.Length == 0) name = node.Name + (counters[node.Name] = counters.GetValueOrDefault(node.Name) + 1).ToString(CultureInfo.InvariantCulture);
                // More sizes of the same picture: src_4k, src_lv1 ...
                if (file.Name.StartsWith("src_", StringComparison.Ordinal)) name += file.Name[3..];
                string stem = folder + FileNames.Clean(name), path = stem + extension;
                for (int i = 2; !used.Add(path); i++) path = $"{stem} ({i}){extension}";
                entries.Add(new RcoEntry(path, kind, file.Offset, file.Size, unpacked?.Length ?? file.Size, unpacked is not null));
            }
            foreach (var child in node.Children) Walk(child, child.Children.Count > 0 ? folder + FileNames.Clean(child.Name) + "/" : folder);
        }
    }

    private ReadOnlySpan<byte> Stored(int offset, int size) => data.AsSpan(document.FilesStart + offset, size);

    /// <summary>PS Vita packs files with zlib. Null when the content is not packed.</summary>
    private byte[]? Unpack(int offset, int size)
    {
        var content = Stored(offset, size);
        if (size < 7 || (content[0] & 0x0F) != 8 || content.U16Be(0) % 31 != 0) return null;
        try
        {
            using var zlib = new ZLibStream(new MemoryStream(data, document.FilesStart + offset, size), CompressionMode.Decompress);
            var unpacked = new MemoryStream();
            byte[] buffer = new byte[1 << 16];
            for (int read; (read = zlib.Read(buffer)) > 0;)
            {
                unpacked.Write(buffer, 0, read);
                if (unpacked.Length > 1 << 29) throw new UserException(T("The resource file is damaged. An entry is larger than allowed."));
            }
            return unpacked.Length > 0 ? unpacked.ToArray() : null;
        }
        catch (InvalidDataException) { return null; }
    }

    private static (RcoKind Kind, string Extension) Recognize(ReadOnlySpan<byte> data)
    {
        if (Pictures.IsPng(data)) return (RcoKind.Picture, ".png");
        if (DdsImage.IsDds(data)) return (RcoKind.Picture, ".dds");
        if (data.StartsWith("GXT\0"u8)) return (RcoKind.Picture, ".gxt");
        if (data.StartsWith("MIG.00.1PSP"u8)) return (RcoKind.Picture, ".gim");
        if (data.StartsWith((ReadOnlySpan<byte>)[0xFF, 0xD8, 0xFF])) return (RcoKind.Picture, ".jpg");
        if (data.StartsWith((ReadOnlySpan<byte>)[0x02, 0x02, 0x00, 0xFF])) return (RcoKind.Picture, ".gtf");
        if (data.StartsWith("VAGp"u8)) return (RcoKind.Sound, ".vag");
        if (data.StartsWith("RIFF"u8)) return (RcoKind.Sound, data.Length > 0x30 && data.U16Le(0x14) == 0xFFFE && data.U32Le(0x2C) == 0x47E142D2 ? ".at9" : ".wav");
        if (RcoDocument.IsDocument(data)) return (RcoKind.Text, ".cxml");
        if (data.StartsWith("UIBL"u8)) return (RcoKind.Other, ".uibl");
        if (data.Length > 12 && data[4..].StartsWith("ftyp"u8)) return (RcoKind.Other, ".mp4");

        string start = Encoding.UTF8.GetString(data[..Math.Min(data.Length, 2048)]).TrimStart('\uFEFF', ' ', '\t', '\r', '\n');
        if (start.StartsWith('<')) return start.Contains("<svg", StringComparison.OrdinalIgnoreCase) ? (RcoKind.Picture, ".svg") : (RcoKind.Text, ".xml");
        return start.StartsWith('{') || start.StartsWith('[') ? (RcoKind.Text, ".json") : (RcoKind.Other, ".bin");
    }
}
