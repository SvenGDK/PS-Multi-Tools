using System.Text;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Discs;

/// <summary>Reads ISO 9660. The names come from the basic file system or, when asked for, from the Joliet part. Rock Ridge is ignored.</summary>
internal sealed class Iso9660Files : IDiscFiles
{
    private const int SectorSize = 2048;
    private const int MaxFolderSize = 64 << 20;
    private readonly Stream data;
    private readonly DiscEntry root;
    private readonly Encoding names;
    private readonly Dictionary<string, IReadOnlyList<DiscEntry>?> folders = new(StringComparer.OrdinalIgnoreCase);

    private Iso9660Files(Stream data, ReadOnlySpan<byte> descriptor)
    {
        this.data = data;
        names = descriptor[0] == 2 ? Encoding.BigEndianUnicode : Encoding.Latin1;
        VolumeLabel = names.GetString(descriptor.Slice(40, 32)).TrimEnd(' ', '\0');
        SectorCount = descriptor.U32Le(80);
        root = ReadRecord(descriptor[156..], "") ?? throw new InvalidDataException(T("The disc image has no root folder."));
    }

    public string VolumeLabel { get; }

    /// <summary>Size of the file system in sectors.</summary>
    public long SectorCount { get; }

    /// <summary>Null when there is no ISO 9660 file system.</summary>
    /// <param name="data">2048-byte sectors.</param>
    /// <param name="preferJoliet">Uses the complete names of the Joliet part when there is one, for example on PS3 discs.</param>
    public static Iso9660Files? Read(Stream data, bool preferJoliet = false)
    {
        byte[]? basic = null;
        for (int sector = 16; sector < 48 && (sector + 1L) * SectorSize <= data.Length; sector++)
        {
            byte[] block = data.ReadAt((long)sector * SectorSize, SectorSize);
            var descriptor = block.Bytes;
            if (!descriptor.Slice(1, 5).SequenceEqual("CD001"u8) || descriptor[0] == 255) break;
            if (preferJoliet && descriptor[0] == 2 && descriptor.Slice(88, 2).SequenceEqual("%/"u8)) return new Iso9660Files(data, descriptor);
            if (descriptor[0] != 1 || basic is not null) continue;
            basic = block;
            if (!preferJoliet) break;
        }
        return basic is null ? null : new Iso9660Files(data, basic);
    }

    public IReadOnlyList<DiscEntry>? List(string folder)
    {
        if (folders.TryGetValue(folder, out var known)) return known;
        var entry = folder.Length == 0 ? root : List(Parent(folder))?.FirstOrDefault(e => e.IsFolder && e.Path.Equals(folder, StringComparison.OrdinalIgnoreCase));
        return folders[folder] = entry is null ? null : ReadFolder(entry);
    }

    public Stream Open(DiscEntry file) => new PartStream(data, file.Parts);

    private static string Parent(string path) => path.LastIndexOf('/') is > 0 and var cut ? path[..cut] : "";

    private List<DiscEntry> ReadFolder(DiscEntry folder)
    {
        var entries = new List<DiscEntry>();
        List<(long, long)>? open = null;
        foreach (var (offset, length) in folder.Parts)
        {
            var content = data.ReadUpTo(offset, (int)Math.Min(MaxFolderSize, (length + SectorSize - 1) / SectorSize * SectorSize)).Bytes;
            for (int position = 0; position < content.Length;)
            {
                int size = content[position];
                // Entries never cross the end of a sector, the rest is filled with zeros.
                if (size < 34 || position + size > content.Length) { position = ((position / SectorSize) + 1) * SectorSize; continue; }
                var record = content.Slice(position, size);
                position += size;
                byte flags = record[25];
                bool isSelfOrParent = record[32] == 1 && record[33] is 0 or 1;
                if (isSelfOrParent || (flags & 4) != 0 || ReadRecord(record, folder.Path) is not { } entry) continue;
                if (open is not null) { open.AddRange(entry.Parts); entry = entry with { Parts = open, Size = open.Sum(p => p.Item2), FirstSector = open[0].Item1 / SectorSize }; }
                if ((flags & 0x80) != 0) { open = [.. entry.Parts]; continue; }
                open = null;
                entries.Add(entry);
            }
        }
        return entries;
    }

    private DiscEntry? ReadRecord(ReadOnlySpan<byte> record, string folder)
    {
        int nameLength = record[32];
        if (33 + nameLength > record.Length) return null;
        // Byte 1: number of sectors with extended attributes in front of the data.
        long sector = record.U32Le(2) + (long)record[1], size = record.U32Le(10);
        string name = nameLength == 1 && record[33] == 0 ? "" : CleanName(names.GetString(record.Slice(33, nameLength)));
        string path = folder.Length == 0 ? name : $"{folder}/{name}";
        bool isFolder = (record[25] & 2) != 0;
        return new DiscEntry(path, isFolder, isFolder ? 0 : size, sector) { Parts = [(sector * SectorSize, size)] };
    }

    /// <summary>"SYSTEM.CNF;1" becomes "SYSTEM.CNF" and "README.;1" becomes "README".</summary>
    private static string CleanName(string name)
    {
        int version = name.LastIndexOf(';');
        if (version > 0) name = name[..version];
        return name.Length > 1 && name[^1] == '.' ? name[..^1] : name;
    }
}
