using PSMultiTools.Core.Common;
using PSMultiTools.Core.Discs;
using PSMultiTools.Core.Formats;

namespace PSMultiTools.Core.Ps3;

/// <summary>
/// A disc image with 2048-byte sectors and its files, as one file or in parts (game.iso.0, game.iso.1 ...). The names come from the Joliet part,
/// because PS3 discs have only there the complete names in upper and lower case.
/// </summary>
public sealed class Ps3Iso : IDisposable
{
    public const int SectorSize = 2048;
    private readonly Iso9660Files files;
    private bool? isEncrypted;
    private bool checkedEncryption;

    private Ps3Iso(string path, IReadOnlyList<string> parts, Stream data)
    {
        (FilePath, Parts, Data) = (path, parts, data);
        files = Iso9660Files.Read(data, preferJoliet: true) ?? throw new UserException(T($"{Path.GetFileName(path)} is not a readable disc image. It has no ISO 9660 file system."));
    }

    public string FilePath { get; }

    /// <summary>The files of the image, one or more.</summary>
    public IReadOnlyList<string> Parts { get; }

    public Stream Data { get; }

    /// <summary>Size the file system states. A smaller file is incomplete.</summary>
    public long ExpectedSize => files.SectorCount * SectorSize;

    public bool IsComplete => Data.Length >= ExpectedSize;

    public bool IsPs3 => FolderExists("PS3_GAME");

    public static Ps3Iso Open(string path, bool writable = false)
    {
        var parts = SplitFiles.PartsOf(path);
        return Open(path, parts, new SplitFileStream(parts, writable));
    }

    /// <summary>Uses a stream with 2048-byte sectors, for example a file on a server. The stream is closed with the image.</summary>
    public static Ps3Iso Open(string name, Stream data) => Open(name, [name], data);

    private static Ps3Iso Open(string path, IReadOnlyList<string> parts, Stream data)
    {
        try { return new Ps3Iso(path, parts, data); }
        catch (Exception ex)
        {
            data.Dispose();
            throw ex is InvalidDataException or EndOfStreamException
                ? new UserException(T($"{Path.GetFileName(path)} is not a readable disc image. The file is damaged or incomplete."), ex) : ex;
        }
    }

    public DiscEntry? Find(string path)
    {
        int cut = path.LastIndexOf('/');
        return files.List(cut < 0 ? "" : path[..cut])?.FirstOrDefault(e => e.Path.Equals(path, StringComparison.OrdinalIgnoreCase));
    }

    public bool FolderExists(string path) => Find(path) is { IsFolder: true };

    /// <summary>All files and folders of the image. A folder comes before its content.</summary>
    public IReadOnlyList<DiscEntry> AllEntries()
    {
        var found = new List<DiscEntry>();
        var seen = new HashSet<long>();
        Add("");
        return found;

        void Add(string folder)
        {
            foreach (var entry in files.List(folder) ?? [])
            {
                found.Add(entry);
                // A damaged image may contain a folder that is its own parent.
                if (entry.IsFolder && seen.Add(entry.FirstSector)) Add(entry.Path);
            }
        }
    }

    public Stream OpenFile(DiscEntry entry) => files.Open(entry);

    /// <summary>A file in memory, or null when it does not exist or is larger than <paramref name="maxSize"/>.</summary>
    public byte[]? ReadFile(string path, int maxSize = 16 << 20)
    {
        if (Find(path) is not { IsFolder: false } entry || entry.Size > maxSize) return null;
        byte[] content = new byte[entry.Size];
        using var stream = files.Open(entry);
        stream.ReadExactly(content);
        return content;
    }

    /// <summary>The parameters of the game, null for other discs and damaged files.</summary>
    public SfoFile? ReadSfo() => ReadSfo("PS3_GAME/PARAM.SFO");

    /// <summary>Title of the game, "" when the disc has none.</summary>
    public string ReadTitle() => Ps3GameFolder.TitleOf(ReadSfo(), () => ReadSfo(Ps3GameFolder.PackageFolder + "/PARAM.SFO"));

    /// <summary>The picture of the game, or null.</summary>
    public byte[]? ReadIcon(int maxSize = 8 << 20) => ReadFile("PS3_GAME/ICON0.PNG", maxSize) ?? ReadFile(Ps3GameFolder.PackageFolder + "/ICON0.PNG", maxSize);

    private SfoFile? ReadSfo(string path) => ReadFile(path) is { } data ? SfoFile.TryParse(data) : null;

    /// <summary>
    /// True when the game files are encrypted with the key of the disc, false when they can be read. Null when the disc has no program that shows it.
    /// </summary>
    public bool? IsEncrypted
    {
        get
        {
            if (checkedEncryption) return isEncrypted;
            checkedEncryption = true;
            // Discs that only install packages have no program.
            var program = Find("PS3_GAME/USRDIR/EBOOT.BIN") ?? files.List("PS3_GAME/USRDIR")?.FirstOrDefault(e => !e.IsFolder && FileNames.HasExtension(e.Name, ".self", ".sprx"))
                ?? files.List("PS3_GAME/PKGDIR")?.Where(e => e.IsFolder).SelectMany(e => files.List(e.Path) ?? [])
                    .FirstOrDefault(e => !e.IsFolder && FileNames.HasExtension(e.Name, ".pkg"));
            if (program is not { IsFolder: false, Size: >= 4 }) return null;
            byte[] head = new byte[4];
            try
            {
                using var stream = files.Open(program);
                stream.ReadExactly(head);
            }
            catch (EndOfStreamException) { return null; }
            // A signed program starts with "SCE", an unsigned one is an ELF file.
            return isEncrypted = !(head.AsSpan().SequenceEqual("SCE\0"u8) || head.AsSpan().SequenceEqual("\x7F"u8 + "ELF"u8) || head.AsSpan().SequenceEqual("\x7F"u8 + "PKG"u8));
        }
    }

    public void Dispose() => Data.Dispose();
}
