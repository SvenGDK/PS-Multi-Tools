using System.Globalization;
using System.Text;
using LibOrbisPkg.PKG;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Formats;

namespace PSMultiTools.Core.Packages;

/// <summary>A metadata file of a PS4 package.</summary>
public sealed record Ps4Entry(string Name, uint Id, long Size, bool IsEncrypted)
{
    /// <summary>Position in the package.</summary>
    internal long Offset { get; init; }
}

/// <summary>
/// PS4 package (CNT). Reads the header and the metadata files. The encrypted image with the program files is not touched.
/// All methods can be used from several threads.
/// </summary>
public sealed class Ps4Package : IDisposable
{
    private const uint Magic = 0x7F434E54;
    private const int MaxEntries = 1 << 14;
    private const int DigestOffset = 0xFE0;
    private readonly Lock gate = new();
    private readonly Stream file;
    private readonly Header header;
    private readonly Dictionary<string, Ps4Entry> byName = new(StringComparer.OrdinalIgnoreCase);

    private Ps4Package(string path, Stream file)
    {
        (FilePath, this.file) = (path, file);
        try
        {
            Size = file.Length;
            if (Size < 0x1000 || file.ReadAt(0, 4).Bytes.U32Be(0) != Magic) throw new UserException(T($"{Path.GetFileName(path)} is not a PS4 package."));
            header = new PkgReader(file).ReadHeader();
            // The PS5 uses the same container for its metadata packages, with other content types.
            if ((uint)header.content_type >= 0x20) throw new UserException(T($"{Path.GetFileName(path)} is a PS5 package."));
            ContentId = header.content_id;
            Entries = ReadEntries();
            foreach (var entry in Entries) byName.TryAdd(entry.Name, entry);
        }
        catch (Exception ex)
        {
            file.Dispose();
            if (ex is UserException or IOException and not EndOfStreamException) throw;
            throw new UserException(T($"{Path.GetFileName(path)} is damaged or incomplete."), ex);
        }
    }

    public string FilePath { get; }

    public string ContentId { get; }

    public string TitleId => NpPackage.TitleIdOf(ContentId);

    /// <summary>Size of the file.</summary>
    public long Size { get; }

    /// <summary>Size the header states. A smaller file is incomplete.</summary>
    public long ExpectedSize => (long)header.package_size;

    public bool IsComplete => Size >= ExpectedSize;

    /// <summary>True for packages that were not finalized by Sony: fake packages and homebrew.</summary>
    public bool IsFake => !header.flags.HasFlag(PKGFlags.FINALIZED);

    /// <summary>"Game", "Update", "Add-on" or "Other".</summary>
    public string Kind => header.content_type switch
    {
        LibOrbisPkg.PKG.ContentType.GD => IsPatch ? Mark("Update") : Mark("Game"),
        LibOrbisPkg.PKG.ContentType.DP => Mark("Update"),
        LibOrbisPkg.PKG.ContentType.AC or LibOrbisPkg.PKG.ContentType.AL => Mark("Add-on"),
        _ => Mark("Other"),
    };

    /// <summary>True for themes of the system and of SHAREfactory, which are stored as add-ons.</summary>
    public bool IsTheme => header.iro_tag != IROTag.None;

    /// <summary>True for a patch that only contains the difference to an older one.</summary>
    public bool IsDeltaPatch => header.content_type == LibOrbisPkg.PKG.ContentType.DP;

    public uint ContentType => (uint)header.content_type;

    public uint DrmType => (uint)header.drm_type;

    public uint ContentFlags => (uint)header.content_flags;

    public uint Flags => (uint)header.flags;

    /// <summary>Date of the packaging tool, stored as decimal digits: 0x20190801.</summary>
    public DateOnly? ToolDate => DateOnly.TryParseExact(header.version_date.ToString("X8", CultureInfo.InvariantCulture), "yyyyMMdd", CultureInfo.InvariantCulture, DateTimeStyles.None, out var date) ? date : null;

    /// <summary>Size of the encrypted image with the program files.</summary>
    public long ImageSize => (long)header.pfs_image_size;

    public IReadOnlyList<Ps4Entry> Entries { get; }

    private bool IsPatch => (header.content_flags & (LibOrbisPkg.PKG.ContentFlags.FIRST_PATCH | LibOrbisPkg.PKG.ContentFlags.SUBSEQUENT_PATCH)) != 0;

    /// <summary>Checksum of the header as hex text. Consoles ask for it when a download is registered.</summary>
    public string Digest { get { lock (gate) return Convert.ToHexString(file.ReadAt(DigestOffset, 32)); } }

    public static Ps4Package Open(string path) => Open(new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete), path);

    /// <summary>Opens a package that is not a file, for example one on a web server. The stream has to support seeking and is closed with the package.</summary>
    /// <param name="name">File name for the messages.</param>
    public static Ps4Package Open(Stream file, string name) => new(name, file);

    /// <summary>The param.sfo of the package, or null when there is none.</summary>
    public SfoFile? ReadSfo() => ReadEntry("param.sfo") is { } data ? SfoFile.TryParse(data) : null;

    public Ps4Entry? Find(string name) => byName.GetValueOrDefault(name.Replace('\\', '/'));

    /// <summary>A metadata file, for example "icon0.png" or "changeinfo/changeinfo.xml". Null when it is missing or encrypted.</summary>
    public byte[]? ReadEntry(string name) => Find(name) is { IsEncrypted: false } entry ? ReadEntry(entry) : null;

    /// <summary>The bytes of a metadata file. Encrypted files are returned as they are stored.</summary>
    public byte[] ReadEntry(Ps4Entry entry)
    {
        lock (gate) return file.ReadAt(entry.Offset, checked((int)entry.Size));
    }

    public void Dispose() => file.Dispose();

    private List<Ps4Entry> ReadEntries()
    {
        if (header.entry_count > MaxEntries || header.entry_table_offset + (header.entry_count * 32L) > Size) throw new EndOfStreamException();
        file.Position = header.entry_table_offset;
        var metas = new List<MetaEntry>();
        for (uint i = 0; i < header.entry_count; i++) metas.Add(MetaEntry.Read(file));

        byte[] names = metas.Find(m => m.id == EntryId.ENTRY_NAMES) is { } table && table.DataOffset + (long)table.DataSize <= Size && table.DataSize < 1 << 20 ? file.ReadAt(table.DataOffset, (int)table.DataSize) : [];
        return [.. metas.Select(m => new Ps4Entry(NameOf(m, names), (uint)m.id, m.DataSize, m.Encrypted) { Offset = m.DataOffset })];
    }

    private static string NameOf(MetaEntry entry, byte[] names)
    {
        // Offset 0 is the first name of the table, but also the value of all entries without a name.
        string stored = entry.NameTableOffset > 0 || entry.id == EntryId.PARAM_SFO ? names.Bytes.ZeroTerminated((int)Math.Min(entry.NameTableOffset, int.MaxValue), 256, Encoding.ASCII) : "";
        if (stored.Length > 0 && !stored.Any(char.IsControl)) return stored;
        return EntryNames.IdToName.TryGetValue(entry.id, out string? known) ? known : $"entry_{(uint)entry.id:x4}.bin";
    }
}
