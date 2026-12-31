using System.Text;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Discs;

/// <summary>Reads UDF (ECMA-167), for images without ISO 9660. Knows normal partitions and the metadata partition of Blu-ray discs.</summary>
internal sealed class UdfFiles : IDiscFiles
{
    private const int SectorSize = DiscImage.SectorSize;
    private const int AnchorSector = 256;
    private const int MaxDescriptors = 256;
    private const int MaxFolderSize = 64 << 20;
    private const int MaxParts = 1 << 16;

    // Numbers of the structures on the disc.
    private const int AnchorTag = 2, PartitionTag = 5, VolumeTag = 6, EndTag = 8, FileSetTag = 256, MorePartsTag = 258, FileTag = 261, ExtendedFileTag = 266;
    private const int FolderType = 4;
    private const int DeletedMark = 4, ParentMark = 8;

    private readonly Stream data;
    private readonly List<Partition?> partitions = [];
    private readonly Dictionary<string, IReadOnlyList<DiscEntry>?> folders = new(StringComparer.OrdinalIgnoreCase);
    private readonly int blockSize = SectorSize;
    private readonly DiscEntry root;

    private UdfFiles(Stream data)
    {
        this.data = data;
        var anchor = data.ReadAt(AnchorSector * SectorSize, SectorSize).Bytes;
        if (anchor.U16Le(0) != AnchorTag) throw Damaged();
        long count = Math.Min(anchor.U32Le(16) / SectorSize, MaxDescriptors), first = anchor.U32Le(20);

        var starts = new Dictionary<int, long>();
        byte[]? volume = null;
        for (int i = 0; i < count; i++)
        {
            byte[] descriptor = data.ReadAt((first + i) * SectorSize, SectorSize);
            int tag = descriptor.Bytes.U16Le(0);
            if (tag == EndTag) break;
            if (tag == PartitionTag) starts[descriptor.Bytes.U16Le(22)] = (long)descriptor.Bytes.U32Le(188) * SectorSize;
            else if (tag == VolumeTag) volume = descriptor;
        }
        if (volume is null) throw Damaged();
        VolumeLabel = ReadShortText(volume.AsSpan(84, 128));
        blockSize = volume.Bytes.U32Le(212) is >= 512 and <= 65536 and var size && size % 512 == 0 ? (int)size : throw Damaged();
        ReadPartitionMaps(volume, starts);

        byte[] set = ReadBlock(ReadPlace(volume.AsSpan(248)));
        if (set.Bytes.U16Le(0) != FileSetTag) throw Damaged();
        root = ReadFile(ReadPlace(set.AsSpan(400)), "");
        if (!root.IsFolder) throw Damaged();
    }

    /// <summary>Where the blocks of a partition are. The metadata partition is a file with its own list of parts.</summary>
    private sealed record Partition(long Start, IReadOnlyList<(long Offset, long Length)>? Metadata = null);

    /// <summary>A place on the disc: partition and block in it.</summary>
    private readonly record struct Place(int Partition, uint Block);

    public string VolumeLabel { get; }

    /// <summary>Null when there is no UDF file system that can be read.</summary>
    public static UdfFiles? Read(Stream data)
    {
        try { return Detect(data) ? new UdfFiles(data) : null; }
        catch (Exception ex) when (ex is UserException or EndOfStreamException) { return null; }
    }

    public IReadOnlyList<DiscEntry>? List(string folder)
    {
        if (folders.TryGetValue(folder, out var known)) return known;
        var entry = folder.Length == 0 ? root : List(Parent(folder))?.FirstOrDefault(e => e.IsFolder && e.Path.Equals(folder, StringComparison.OrdinalIgnoreCase));
        return folders[folder] = entry is null ? null : ReadFolder(entry);
    }

    public Stream Open(DiscEntry file) => new PartStream(data, file.Parts);

    private static string Parent(string path) => path.LastIndexOf('/') is > 0 and var cut ? path[..cut] : "";

    /// <summary>The names of all file systems of a disc stand in the sectors from 16 on.</summary>
    private static bool Detect(Stream data)
    {
        bool isFound = false;
        for (int sector = 16; sector < AnchorSector; sector++)
        {
            string mark = Encoding.Latin1.GetString(data.ReadUpTo(((long)sector * SectorSize) + 1, 5));
            if (mark is "NSR02" or "NSR03") isFound = true;
            else if (mark is not ("BEA01" or "BOOT2" or "CD001" or "CDW02" or "TEA01")) break;
        }
        return isFound;
    }

    private void ReadPartitionMaps(byte[] volume, Dictionary<int, long> starts)
    {
        uint count = volume.Bytes.U32Le(268);
        for (int i = 0, position = 440; i < count; i++)
        {
            var map = volume.Bytes[position..];
            if (map.Length < 6 || map[1] < 6 || map[1] > map.Length) throw Damaged();
            int size = map[1];
            if (map[0] == 1)
            {
                partitions.Add(starts.TryGetValue(map.U16Le(4), out long start) ? new Partition(start) : null);
            }
            else if (map[0] == 2 && size >= 64 && map[5..].StartsWith("*UDF Metadata Partition"u8))
            {
                // The file with the metadata is described in a normal partition.
                partitions.Add(starts.TryGetValue(map.U16Le(38), out long start) ? new Partition(start) : throw Damaged());
                partitions[^1] = new Partition(0, ReadFile(new Place(partitions.Count - 1, map.U32Le(40)), "").Parts);
            }
            else
            {
                throw Damaged();
            }
            position += size;
        }
    }

    private List<DiscEntry> ReadFolder(DiscEntry folder)
    {
        using var source = Open(folder);
        byte[] content = source.ReadAt(0, (int)Math.Min(MaxFolderSize, source.Length));
        var entries = new List<DiscEntry>();
        for (int position = 0; position + 38 <= content.Length;)
        {
            var entry = content.Bytes[position..];
            int marks = entry[18], nameLength = entry[19], nameStart = 38 + entry.U16Le(36);
            // Leaving out the rest of the folder without a word would be worse than an error.
            if (nameStart + nameLength > entry.Length) throw Damaged();
            if ((marks & (DeletedMark | ParentMark)) == 0)
            {
                // Zeros behind the last entry.
                if (nameLength == 0) break;
                string name = ReadText(entry.Slice(nameStart, nameLength));
                entries.Add(ReadFile(ReadPlace(entry[20..]), folder.Path.Length == 0 ? name : $"{folder.Path}/{name}"));
            }
            position += (nameStart + nameLength + 3) & ~3;
        }
        return [.. entries.Where(e => e.IsFolder), .. entries.Where(e => !e.IsFolder)];
    }

    /// <summary>A file or folder from its file entry.</summary>
    private DiscEntry ReadFile(Place place, string path)
    {
        byte[] block = ReadBlock(place);
        var entry = block.Bytes;
        int tag = entry.U16Le(0);
        if (tag is not (FileTag or ExtendedFileTag)) throw Damaged();
        int fields = tag == FileTag ? 168 : 208;
        long size = (long)entry.U64Le(56), start = fields + 8L + entry.U32Le(fields), length = entry.U32Le(fields + 4);
        if (size < 0 || start + length > block.Length) throw Damaged();
        int kind = entry.U16Le(34) & 7;
        List<(long, long)> parts;
        // The content of a small file can be in the entry itself.
        try { parts = kind == 3 ? [(Find(place, blockSize)[0].Offset + start, length)] : ReadParts(block, (int)start, (int)length, kind, place.Partition, size); }
        // This file cannot be read, but the others of its folder can.
        catch (UserException) { parts = []; }
        bool isFolder = entry[27] == FolderType;
        return new DiscEntry(path, isFolder, isFolder ? 0 : size, -1) { Parts = Cut(parts, size) };
    }

    /// <summary>The first bytes of the parts. The last block of a file is not used completely. Bytes that are in no part cannot be read.</summary>
    private List<(long Offset, long Length)> Cut(List<(long Offset, long Length)> parts, long size)
    {
        var result = new List<(long, long)>(parts.Count);
        foreach (var (offset, length) in parts)
        {
            if (size <= 0) break;
            result.Add((offset, Math.Min(length, size)));
            size -= length;
        }
        if (size > 0) result.Add((data.Length, size));
        return result;
    }

    /// <summary>The list of parts of a file. It continues in other blocks when it is long.</summary>
    /// <param name="fileSize">Size of the whole file.</param>
    private List<(long Offset, long Length)> ReadParts(byte[] block, int position, int length, int kind, int partition, long fileSize)
    {
        int size = kind switch { 0 => 8, 1 => 16, _ => throw Damaged() }, end = position + length;
        var parts = new List<(long, long)>();
        for (int steps = 0; position + size <= end; steps++)
        {
            // A list that continues in itself has no end.
            if (steps == MaxParts) throw Damaged();
            var part = block.Bytes[position..];
            uint value = part.U32Le(0), count = value & 0x3FFFFFFF;
            var place = kind == 0 ? new Place(partition, part.U32Le(4)) : ReadPlace(part);
            // PS2 discs have files over 1 GB in one part. The upper two bits, which tell the kind of a part, belong to the size there.
            if (value > count && value == fileSize) return Find(place, fileSize);
            if (count == 0) break;
            position += size;
            switch (value >> 30)
            {
                case 0: parts.AddRange(Find(place, count)); break;
                // Space that was reserved or left out reads as zeros.
                case 1 or 2: parts.Add((PartStream.Zeros, count)); break;
                default:
                    block = ReadBlock(place);
                    if (block.Bytes.U16Le(0) != MorePartsTag) throw Damaged();
                    (position, end) = (24, (int)Math.Min(24L + block.Bytes.U32Le(20), block.Length));
                    break;
            }
        }
        return parts;
    }

    /// <summary>The place of a number of bytes in the image.</summary>
    private List<(long Offset, long Length)> Find(Place place, long length)
    {
        var partition = (place.Partition < partitions.Count ? partitions[place.Partition] : null) ?? throw Damaged();
        long position = (long)place.Block * blockSize;
        if (partition.Metadata is null) return [(partition.Start + position, length)];
        var found = new List<(long, long)>();
        foreach (var (offset, size) in partition.Metadata)
        {
            if (length == 0) break;
            if (position >= size) { position -= size; continue; }
            long count = Math.Min(length, size - position);
            found.Add((offset < 0 ? PartStream.Zeros : offset + position, count));
            (position, length) = (0, length - count);
        }
        return length == 0 ? found : throw Damaged();
    }

    private byte[] ReadBlock(Place place)
    {
        using var source = new PartStream(data, Find(place, blockSize));
        return source.ReadAt(0, blockSize);
    }

    /// <summary>The number of bytes comes first. It is not needed for structures that fill one block.</summary>
    private static Place ReadPlace(ReadOnlySpan<byte> data) => new(data.U16Le(8), data.U32Le(4));

    /// <summary>A text in a field of fixed size. The last byte tells the used length.</summary>
    private static string ReadShortText(ReadOnlySpan<byte> field) => ReadText(field[..Math.Min(field[^1], field.Length - 1)]);

    /// <summary>The first byte tells how the letters are stored: 8 or 16 bits for each.</summary>
    private static string ReadText(ReadOnlySpan<byte> text) => text.Length < 2 ? "" : (text[0] == 16 ? Encoding.BigEndianUnicode : Encoding.Latin1).GetString(text[1..]).TrimEnd('\0');

    private static UserException Damaged() => new(T("The disc is damaged."));
}
