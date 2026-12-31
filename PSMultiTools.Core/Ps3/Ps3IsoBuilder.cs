using System.Buffers.Binary;
using System.Globalization;
using System.Security.Cryptography;
using System.Text;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Ps3;

/// <summary>
/// Builds a PS3 disc image from a game folder: ISO 9660 and Joliet with the disc header of the PS3. Order and position of all files are the same
/// as in images of makeps3iso, which are known to work with all backup managers. The firmware update in PS3_UPDATE is left out.
/// </summary>
public sealed class Ps3IsoBuilder
{
    private const int SectorSize = Ps3Iso.SectorSize;
    private const int MaxFolders = 4096;

    /// <summary>Largest part of a file in one directory entry. Larger files have several entries.</summary>
    private const long MaxExtent = 0xFFFFF800;
    private const int FirstPathTable = 20;
    private const int FirstFolderSector = 32;
    private readonly List<Folder> folders = [];
    private readonly List<SourceFile> files = [];
    private readonly string titleId;
    private int basicTableSize = 9;
    private int wideTableSize = 9;
    private uint firstFileSector;
    private uint sectorCount;

    private Ps3IsoBuilder(string gameFolder, string titleId, Operation operation)
    {
        this.titleId = titleId;
        ReadFolder(gameFolder, "", 1, operation);
        SortFolders(operation);
        PlaceEverything();
    }

    /// <summary>Creates the image.</summary>
    /// <param name="gameFolder">Folder that contains PS3_GAME.</param>
    /// <param name="isoPath">The new file. In parts it gets the endings .0, .1 ...</param>
    /// <param name="split">Splits images over 4 GB for FAT32 drives.</param>
    /// <param name="operation">Progress, log and cancellation.</param>
    /// <returns>The created files.</returns>
    public static IReadOnlyList<string> Create(string gameFolder, string isoPath, bool split, Operation operation)
    {
        operation.Begin(T("Reading the game folder"));
        gameFolder = Ps3GameFolder.Require(gameFolder);
        string id = Ps3GameFolder.ReadSfo(gameFolder).Text("TITLE_ID");
        if (id.Length < 5) throw new UserException(T("PARAM.SFO has no title ID. The game folder is damaged."));
        return new Ps3IsoBuilder(gameFolder, id, operation).Write(isoPath, split, operation);
    }

    private IReadOnlyList<string> Write(string isoPath, bool split, Operation operation)
    {
        long size = (long)sectorCount * SectorSize, done = 0;
        using var target = new SplitWriter(isoPath, size, split);
        byte[] head = CreateHead();
        target.Write(head);
        done += head.Length;
        foreach (var file in files)
        {
            operation.Log(T($"{file.Name}, sector {file.Sector}, {ByteSize.Format(file.Size)}"));
            using var source = new SplitFileStream(file.Parts);
            if (source.Length < file.Size) throw new UserException(T($"{file.Parts[0]} changed while the image was being created."));
            source.CopyBytesTo(target, file.Size, operation, done, size, T($"Adding {file.Name}"));
            long padding = -file.Size & (SectorSize - 1);
            target.WriteZeros(padding);
            done += file.Size + padding;
        }
        operation.Report(size, size);
        return target.Commit();
    }

    // --- Layout ---

    /// <summary>Reads a folder and then its subfolders, one after the other.</summary>
    private void ReadFolder(string path, string name, int parent, Operation operation)
    {
        operation.ThrowIfCancelled();
        if (folders.Count >= MaxFolders) throw new UserException(T($"The game has more than {MaxFolders} folders. This does not fit into a disc image."));
        var info = new DirectoryInfo(path);
        var folder = new Folder(name, parent, info.LastWriteTimeUtc);
        int number = folders.Count + 1;
        folders.Add(folder);

        bool isLeftOut = name.Equals("PS3_UPDATE", StringComparison.OrdinalIgnoreCase);
        var content = info.GetFileSystemInfos().OrderBy(e => e.Name, StringComparer.OrdinalIgnoreCase).ToList();
        var names = content.Select(e => e.Name).ToHashSet(StringComparer.OrdinalIgnoreCase);
        foreach (var file in content.OfType<FileInfo>())
        {
            string whole = SplitFiles.JoinedName(file.Name);
            // Parts of disc images stay files of their own, and so do parts next to the complete file, because a disc cannot have two entries with the same name.
            bool isPart = SplitFiles.IsPart(file.Name) && !whole.EndsWith(".iso", StringComparison.OrdinalIgnoreCase) && !names.Contains(whole);
            if (!isPart) { folder.Files.Add(new SourceFile(file.Name, [file.FullName], file.Size, file.LastWriteTimeUtc)); continue; }
            // "file.66600" and the following parts become one file on the disc. Without the first one the others would be missing there.
            if (SplitFiles.IsLaterPart(file.Name) && (isLeftOut || File.Exists(SplitFiles.FirstPartOf(file.FullName)))) continue;
            var parts = isLeftOut ? [file.FullName] : SplitFiles.PartsOf(file.FullName, withoutGap: true);
            folder.Files.Add(new SourceFile(whole, parts, parts.Sum(p => ByteSize.OfFile(p)), file.LastWriteTimeUtc));
        }
        var subfolders = content.OfType<DirectoryInfo>().Where(d => !FolderTree.LeadsBack(d)).ToList();
        // makeps3iso reserves the space for the update files although it leaves them out.
        folder.BasicSectors = SectorsOf(folder.Files.SelectMany(f => Enumerable.Repeat(RecordSize(f.BasicName.Length), f.ExtentCount))
            .Concat(subfolders.Select(d => RecordSize(BasicBytes(d.Name).Length))));
        folder.WideSectors = SectorsOf(folder.Files.SelectMany(f => Enumerable.Repeat(RecordSize(f.WideName.Length), f.ExtentCount))
            .Concat(subfolders.Select(d => RecordSize(WideBytes(d.Name).Length))));
        if (isLeftOut) folder.Files.Clear();

        basicTableSize += basicTableSize & 1;
        wideTableSize += wideTableSize & 1;
        foreach (var subfolder in subfolders)
        {
            basicTableSize += Even(8 + BasicBytes(subfolder.Name).Length);
            wideTableSize += Even(8 + WideBytes(subfolder.Name).Length);
        }
        foreach (var subfolder in subfolders) ReadFolder(subfolder.FullName, subfolder.Name, number, operation);
    }

    /// <summary>
    /// The path table has to be sorted by the number of the parent folder. The order of folders with the same parent, and with it the position
    /// of all files, comes from this exchange sort of makeps3iso.
    /// </summary>
    private void SortFolders(Operation operation)
    {
        for (int n = 1; n < folders.Count - 1; n++)
        {
            operation.ThrowIfCancelled();
            for (int m = n + 1; m < folders.Count; m++)
            {
                if (folders[n].Parent <= folders[m].Parent) continue;
                (folders[n], folders[m]) = (folders[m], folders[n]);
                for (int l = n; l < folders.Count; l++)
                {
                    if (folders[l].Parent == n + 1) folders[l].Parent = m + 1;
                    else if (folders[l].Parent == m + 1) folders[l].Parent = n + 1;
                }
            }
        }
        for (int i = 1; i < folders.Count; i++) folders[folders[i].Parent - 1].Children.Add(folders[i]);
    }

    private void PlaceEverything()
    {
        uint next = (uint)Math.Max(FirstFolderSector, FirstPathTable + (2 * Sectors(basicTableSize)) + (2 * Sectors(wideTableSize)));
        foreach (var folder in folders) { folder.BasicSector = next; next += (uint)folder.BasicSectors; }
        foreach (var folder in folders) { folder.WideSector = next; next += (uint)folder.WideSectors; }
        firstFileSector = next;
        long sector = next;
        PlaceFiles(folders[0]);
        if (sector > uint.MaxValue) throw new UserException(T("The folder is too large for a disc image."));
        sectorCount = (uint)sector;

        void PlaceFiles(Folder folder)
        {
            foreach (var file in folder.Files)
            {
                file.Sector = sector;
                sector += Sectors(file.Size);
                files.Add(file);
            }
            foreach (var child in folder.Children) PlaceFiles(child);
        }
    }

    private static int Even(int size) => size + (size & 1);

    private static long Sectors(long size) => (size + SectorSize - 1) / SectorSize;

    /// <summary>33 bytes, the name and 6 bytes for extensions, with an even length.</summary>
    private static int RecordSize(int nameLength) => Even(39 + nameLength);

    /// <summary>Size of a folder in sectors. Entries never cross the end of a sector.</summary>
    private static int SectorsOf(IEnumerable<int> records)
    {
        // "." and ".."
        int size = 80;
        foreach (int record in records) size = PlaceRecord(size, record) + record;
        return (int)Sectors(size);
    }

    private static int PlaceRecord(int position, int size) => (position & (SectorSize - 1)) + size > SectorSize ? (position | (SectorSize - 1)) + 1 : position;

    private static byte[] BasicBytes(string name)
    {
        byte[] bytes = Encoding.UTF8.GetBytes(name);
        for (int i = 0; i < bytes.Length; i++) if (bytes[i] is >= (byte)'a' and <= (byte)'z') bytes[i] -= 32;
        return CheckLength(bytes, name);
    }

    private static byte[] WideBytes(string name) => CheckLength(Encoding.BigEndianUnicode.GetBytes(name), name);

    /// <summary>An entry with its name and ";1" has at most 255 bytes.</summary>
    private static byte[] CheckLength(byte[] bytes, string name)
        => RecordSize(bytes.Length + 4) <= 255 ? bytes : throw new UserException(T($"The name {name} is too long for a disc image. At most about 100 characters are possible."));

    // --- Everything in front of the first file ---

    private byte[] CreateHead()
    {
        byte[] head = new byte[(long)firstFileSector * SectorSize];
        WriteDiscHeader(head);
        int basicTable = FirstPathTable, basicTable2 = basicTable + (int)Sectors(basicTableSize);
        int wideTable = basicTable2 + (int)Sectors(basicTableSize), wideTable2 = wideTable + (int)Sectors(wideTableSize);
        WriteDescriptor(head.AsSpan(16 * SectorSize, SectorSize), isWide: false, basicTableSize, basicTable, basicTable2);
        WriteDescriptor(head.AsSpan(17 * SectorSize, SectorSize), isWide: true, wideTableSize, wideTable, wideTable2);
        head[18 * SectorSize] = 255;
        "CD001"u8.CopyTo(head.AsSpan((18 * SectorSize) + 1));

        WritePathTable(head.AsSpan(basicTable * SectorSize), isWide: false, bigEndian: false);
        WritePathTable(head.AsSpan(basicTable2 * SectorSize), isWide: false, bigEndian: true);
        WritePathTable(head.AsSpan(wideTable * SectorSize), isWide: true, bigEndian: false);
        WritePathTable(head.AsSpan(wideTable2 * SectorSize), isWide: true, bigEndian: true);
        foreach (var folder in folders)
        {
            WriteFolder(head.AsSpan((int)folder.BasicSector * SectorSize, folder.BasicSectors * SectorSize), folder, isWide: false);
            WriteFolder(head.AsSpan((int)folder.WideSector * SectorSize, folder.WideSectors * SectorSize), folder, isWide: true);
        }
        return head;
    }

    /// <summary>Sector 0: number of plain regions and their first and last sector. Sector 1: name and id of the disc.</summary>
    private void WriteDiscHeader(Span<byte> head)
    {
        head[3] = 1;
        BinaryPrimitives.WriteUInt32BigEndian(head[12..], sectorCount - 1);
        var second = head.Slice(SectorSize, SectorSize);
        "PlayStation3"u8.CopyTo(second);
        second.Slice(0x10, 0x20).Fill((byte)' ');
        string id = Ps3GameFolder.DashedId(titleId);
        Encoding.ASCII.GetBytes(id.AsSpan(0, Math.Min(10, id.Length)), second[0x10..]);
        // Real discs have their disc key data and a checksum here. Backup managers only expect that it is not empty.
        RandomNumberGenerator.Fill(second.Slice(0x40, 0x1C0));
    }

    private void WriteDescriptor(Span<byte> target, bool isWide, int tableSize, int table, int table2)
    {
        byte[] label = isWide ? Encoding.BigEndianUnicode.GetBytes("PS3VOLUME") : "PS3VOLUME"u8.ToArray();
        byte blank = isWide ? (byte)0 : (byte)' ';
        target[0] = isWide ? (byte)2 : (byte)1;
        "CD001"u8.CopyTo(target[1..]);
        target[6] = 1;
        target.Slice(8, 64).Fill(blank);
        label.CopyTo(target[40..]);
        WriteBoth(target[80..], sectorCount);
        if (isWide) "%/@"u8.CopyTo(target[88..]);
        WriteBoth16(target[120..], 1);
        WriteBoth16(target[124..], 1);
        WriteBoth16(target[128..], SectorSize);
        WriteBoth(target[132..], (uint)tableSize);
        BinaryPrimitives.WriteInt32LittleEndian(target[140..], table);
        BinaryPrimitives.WriteInt32BigEndian(target[148..], table2);
        WriteRecord(target[156..], folders[0], 34, [0], isWide);
        // Volume set, publisher, preparer, application, copyright, abstract and bibliographic file.
        target.Slice(190, 623).Fill(blank);
        label.CopyTo(target[190..]);
        Encoding.ASCII.GetBytes(DateTime.UtcNow.ToString("yyyyMMddHHmmss'00'", CultureInfo.InvariantCulture), target[813..]);
        for (int i = 830; i < 881; i += 17) target.Slice(i, 16).Fill((byte)'0');
        target[881] = 1;
    }

    private void WritePathTable(Span<byte> target, bool isWide, bool bigEndian)
    {
        int position = 0;
        foreach (var folder in folders)
        {
            byte[] name = ReferenceEquals(folder, folders[0]) ? [0] : isWide ? folder.WideName : folder.BasicName;
            var record = target[position..];
            record[0] = (byte)name.Length;
            uint sector = isWide ? folder.WideSector : folder.BasicSector;
            if (bigEndian)
            {
                BinaryPrimitives.WriteUInt32BigEndian(record[2..], sector);
                BinaryPrimitives.WriteUInt16BigEndian(record[6..], (ushort)folder.Parent);
            }
            else
            {
                BinaryPrimitives.WriteUInt32LittleEndian(record[2..], sector);
                BinaryPrimitives.WriteUInt16LittleEndian(record[6..], (ushort)folder.Parent);
            }
            name.CopyTo(record[8..]);
            position += Even(8 + name.Length);
        }
    }

    private void WriteFolder(Span<byte> target, Folder folder, bool isWide)
    {
        WriteRecord(target, folder, 40, [0], isWide);
        WriteRecord(target[40..], folders[folder.Parent - 1], 40, [1], isWide);
        int position = 80;
        foreach (var file in folder.Files)
        {
            byte[] name = isWide ? file.WideName : file.BasicName;
            int size = RecordSize(name.Length);
            long sector = file.Sector, left = file.Size;
            for (int i = file.ExtentCount; i > 0; i--)
            {
                position = PlaceRecord(position, size);
                uint length = (uint)Math.Min(left, MaxExtent);
                WriteRecord(target[position..], size, (uint)sector, length, file.Time, i > 1 ? (byte)0x80 : (byte)0, name);
                position += size;
                sector += Sectors(length);
                left -= length;
            }
        }
        foreach (var child in folder.Children)
        {
            byte[] name = isWide ? child.WideName : child.BasicName;
            int size = RecordSize(name.Length);
            position = PlaceRecord(position, size);
            WriteRecord(target[position..], child, size, name, isWide);
            position += size;
        }
    }

    private static void WriteRecord(Span<byte> target, Folder folder, int size, ReadOnlySpan<byte> name, bool isWide)
        => WriteRecord(target, size, isWide ? folder.WideSector : folder.BasicSector, (uint)((isWide ? folder.WideSectors : folder.BasicSectors) * SectorSize), folder.Time, 2, name);

    private static void WriteRecord(Span<byte> target, int size, uint sector, uint length, DateTime time, byte flags, ReadOnlySpan<byte> name)
    {
        target[0] = (byte)size;
        WriteBoth(target[2..], sector);
        WriteBoth(target[10..], length);
        ReadOnlySpan<byte> date = [(byte)Math.Clamp(time.Year - 1900, 0, 255), (byte)time.Month, (byte)time.Day, (byte)time.Hour, (byte)time.Minute, (byte)time.Second, 0];
        date.CopyTo(target[18..]);
        target[25] = flags;
        WriteBoth16(target[28..], 1);
        target[32] = (byte)name.Length;
        name.CopyTo(target[33..]);
    }

    private static void WriteBoth(Span<byte> target, uint value)
    {
        BinaryPrimitives.WriteUInt32LittleEndian(target, value);
        BinaryPrimitives.WriteUInt32BigEndian(target[4..], value);
    }

    private static void WriteBoth16(Span<byte> target, ushort value)
    {
        BinaryPrimitives.WriteUInt16LittleEndian(target, value);
        BinaryPrimitives.WriteUInt16BigEndian(target[2..], value);
    }

    private sealed class Folder(string name, int parent, DateTime time)
    {
        public byte[] BasicName { get; } = BasicBytes(name);
        public byte[] WideName { get; } = WideBytes(name);

        /// <summary>Number of the parent folder in the path table, from 1.</summary>
        public int Parent { get; set; } = parent;

        public DateTime Time => time;
        public List<SourceFile> Files { get; } = [];
        public List<Folder> Children { get; } = [];
        public int BasicSectors { get; set; }
        public int WideSectors { get; set; }
        public uint BasicSector { get; set; }
        public uint WideSector { get; set; }
    }

    private sealed class SourceFile(string name, IReadOnlyList<string> parts, long size, DateTime time)
    {
        public string Name => name;
        public IReadOnlyList<string> Parts => parts;
        public long Size => size;
        public DateTime Time => time;
        public byte[] BasicName { get; } = [.. BasicBytes(name), .. ";1"u8];
        public byte[] WideName { get; } = [.. WideBytes(name), 0, (byte)';', 0, (byte)'1'];
        public int ExtentCount { get; } = size == 0 ? 1 : checked((int)((size + MaxExtent - 1) / MaxExtent));
        public long Sector { get; set; }
    }
}
