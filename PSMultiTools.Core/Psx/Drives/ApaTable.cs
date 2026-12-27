using System.Text;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Psx.Drives;

/// <summary>A connected range of sectors.</summary>
public sealed record ApaRange(long Start, long Length);

/// <summary>A game of Open PS2 Loader and HD Loader inside of its own partition.</summary>
public sealed record HdlGame
{
    public required string Title { get; init; }

    /// <summary>Name of the start file, for example SLUS_209.46.</summary>
    public required string Startup { get; init; }

    /// <summary>Compatibility modes 1 to 8, one bit for each.</summary>
    public int Flags { get; init; }

    /// <summary>Raw value: 0x0440 is UDMA 4.</summary>
    public int Dma { get; init; }

    public bool IsDvd { get; init; }

    /// <summary>Size of the disc image in bytes.</summary>
    public long ImageSize { get; init; }

    public string FlagsText => HdlOptions.FlagsText(Flags);

    public string DmaText => HdlOptions.DmaText(Dma);
}

/// <summary>A main partition with its additional parts.</summary>
public sealed record ApaPartition
{
    public required string Name { get; init; }

    public int Type { get; init; }

    /// <summary>First sector of the partition, counted from the start of the drive.</summary>
    public long Start { get; init; }

    /// <summary>Size of all parts together in bytes.</summary>
    public long Size { get; init; }

    /// <summary>Number of parts, including the main one.</summary>
    public int Parts { get; init; } = 1;

    /// <summary>First sectors of the additional parts, counted from the start of the drive.</summary>
    public IReadOnlyList<long> SubStarts { get; init; } = [];

    public DateTime? Created { get; init; }

    /// <summary>Title from the header that the menu of the PSX shows, or empty.</summary>
    public string HeaderTitle { get; init; } = "";

    /// <summary>Second line of the header, usually the title ID.</summary>
    public string HeaderId { get; init; } = "";

    /// <summary>The game inside, for partitions of the type HDL.</summary>
    public HdlGame? Game { get; init; }

    public string TypeName => Type switch
    {
        0x0001 => T("MBR"),
        0x0082 => T("Linux swap"),
        0x0083 => "Linux",
        0x0088 => T("ReiserFS"),
        0x0100 => T("PFS"),
        0x0101 => T("CFS"),
        0x1337 => T("Game"),
        _ => $"0x{Type:X4}",
    };

    public bool IsPfs => Type == 0x0100;

    /// <summary>Partitions of the console itself. They are never deleted, renamed or hidden.</summary>
    public bool IsSystem => PartitionNames.IsSystem(Name);

    public bool IsHidden => Name.StartsWith(PartitionNames.HiddenPrefix, StringComparison.Ordinal);

    /// <summary>Shown in the menu of the console.</summary>
    public bool IsVisible => Name.StartsWith(PartitionNames.VisiblePrefix, StringComparison.Ordinal);

    /// <summary>Best text for people: title of the game or program, else nothing.</summary>
    public string Title => Game?.Title ?? HeaderTitle;
}

/// <summary>
/// The partition table of a PS2 drive (APA). It is a list of headers that point to each other. This class only reads.
/// </summary>
public sealed record ApaTable
{
    /// <summary>Every partition starts and ends at a multiple of 128 MB.</summary>
    public const long Chunk = 128L << 20;

    internal const int HeaderSectors = 2;
    internal const int HeaderSize = HeaderSectors * RawDrive.SectorSize;
    internal const int TypeHdl = 0x1337;

    /// <summary>Drives above 128 GB of some old tools have a second table that starts here.</summary>
    internal const long SecondSlice = 0x10000000;

    private const int MaxPartitions = 10_000;
    private const int JournalSector = 8;

    /// <summary>Main partitions in the order of their place on the drive. Free areas are not listed.</summary>
    public required IReadOnlyList<ApaPartition> Partitions { get; init; }

    public required long TotalSize { get; init; }

    public required long UsedSize { get; init; }

    public long FreeSize => TotalSize - UsedSize;

    /// <summary>
    /// A change of the table was interrupted. pfsshell and the console finish it when they open the drive the next time.
    /// </summary>
    public bool HasUnfinishedChange { get; init; }

    public ApaPartition? Find(string name) => Partitions.FirstOrDefault(p => p.Name.Equals(name, StringComparison.OrdinalIgnoreCase));

    public IEnumerable<ApaPartition> Games => Partitions.Where(p => p.Type == TypeHdl);

    /// <param name="withTitles">Also reads the titles inside of the partitions, which takes two more accesses for each.</param>
    public static ApaTable Read(IRawDrive drive, long driveSize, Operation operation, bool withTitles = true)
    {
        var first = ApaHeader.Read(drive, 0);
        first.Require(0);
        if (!first.IsMaster) throw new UserException(T("The first sector of the drive has no signature of a PlayStation 2 drive."));

        long sectors = driveSize / RawDrive.SectorSize;
        bool hasSecond = first.HasSecondSlice && sectors > SecondSlice;
        var partitions = new List<ApaPartition>();
        long total = 0, used = 0;
        for (int slice = 0; slice <= (hasSecond ? 1 : 0); slice++)
        {
            long start = slice * SecondSlice, length = hasSecond && slice == 0 ? SecondSlice : sectors - start;
            total += length * RawDrive.SectorSize / Chunk * Chunk;
            used += ReadSlice(drive, start, length, partitions, withTitles, operation);
        }
        var journal = drive.Read(JournalSector, 1).Bytes;
        return new ApaTable { Partitions = partitions, TotalSize = total, UsedSize = used, HasUnfinishedChange = journal.StartsWith("LAPA"u8) && journal.U32Le(4) > 0 };
    }

    /// <returns>Bytes that are in use.</returns>
    private static long ReadSlice(IRawDrive drive, long sliceStart, long sliceLength, List<ApaPartition> partitions, bool withTitles, Operation operation)
    {
        var known = new HashSet<long>();
        long used = 0, sector = 0;
        do
        {
            operation.ThrowIfCancelled();
            if (!known.Add(sector) || known.Count > MaxPartitions) throw new UserException(T("The partition table of the drive is damaged: the list of partitions has no end."));
            var header = ApaHeader.Read(drive, sliceStart + sector);
            header.Require(sector);
            if (sector + header.Length > sliceLength) throw new UserException(T($"The partition table of the drive is damaged: {header.Name} ends beyond the end of the drive."));
            if (header.Type != 0) used += header.Length * RawDrive.SectorSize;
            if (header is { IsSub: false } && header.Type != 0) partitions.Add(ReadPartition(drive, header, sliceStart, withTitles));
            sector = header.Next;
        } while (sector != 0);
        return used;
    }

    private static ApaPartition ReadPartition(IRawDrive drive, ApaHeader header, long sliceStart, bool withTitles)
    {
        long start = sliceStart + header.Start;
        var partition = new ApaPartition
        {
            Name = header.Name,
            Type = header.Type,
            Start = start,
            Size = (header.Length + header.Subs.Sum(s => s.Length)) * RawDrive.SectorSize,
            Parts = 1 + header.Subs.Count,
            SubStarts = [.. header.Subs.Select(s => sliceStart + s.Start)],
            Created = header.Created,
        };
        if (partition.IsSystem || !withTitles) return partition;
        var icon = PartitionHeader.ReadIconText(drive, start);
        partition = partition with { HeaderTitle = icon?.Title ?? "", HeaderId = icon?.Subtitle ?? "" };
        return header.Type == TypeHdl ? partition with { Game = HdlGameHeader.Read(drive, start) } : partition;
    }
}

/// <summary>The 1024 bytes at the start of every part of the drive.</summary>
internal sealed class ApaHeader
{
    private const int NameOffset = 0x10;
    private const int MaxSubs = 64;
    private readonly byte[] data;

    private ApaHeader(byte[] data) => this.data = data;

    public static ApaHeader Read(IRawDrive drive, long sector) => new(drive.Read(sector, ApaTable.HeaderSectors));

    public static ApaHeader Parse(byte[] data) => new(data);

    public bool HasMagic => data.Bytes.Slice(4, 4).SequenceEqual("APA\0"u8);

    public bool IsChecksumRight => data.Bytes.U32Le(0) == CalculateChecksum();

    /// <summary>The text that only the first header of a drive has.</summary>
    public bool IsMaster => data.Bytes.Slice(0x100, 32).SequenceEqual("Sony Computer Entertainment Inc."u8);

    /// <summary>Extension of old tools for drives above 128 GB.</summary>
    public bool HasSecondSlice => data.Bytes.Slice(0x1F4, 8).SequenceEqual("APAEXT\0\0"u8) && (data.Bytes.U32Le(0x1FC) & 1) != 0;

    /// <summary>Date and time of the formatting, as text.</summary>
    public string Mark => Convert.ToHexString(data, 0x128, 8) + Convert.ToHexString(data, 0x50, 8);

    public long Next => data.Bytes.U32Le(8);

    public string Name => data.Bytes.ZeroTerminated(NameOffset, PartitionNames.FieldSize, Encoding.Latin1).TrimEnd(' ');

    public long Start => data.Bytes.U32Le(0x40);

    public long Length => data.Bytes.U32Le(0x44);

    public int Type => data.Bytes.U16Le(0x48);

    public bool IsSub => (data.Bytes.U16Le(0x4A) & 1) != 0 || data.Bytes.U32Le(0x58) != 0;

    public DateTime? Created => ReadDate(0x50);

    public IReadOnlyList<ApaRange> Subs
    {
        get
        {
            int count = (int)Math.Min(data.Bytes.U32Le(0x4C), MaxSubs);
            var subs = new ApaRange[count];
            for (int i = 0; i < count; i++) subs[i] = new ApaRange(data.Bytes.U32Le(0x200 + (i * 8)), data.Bytes.U32Le(0x204 + (i * 8)));
            return subs;
        }
    }

    /// <summary>Stops when this is not a correct header for this place.</summary>
    public void Require(long sector)
    {
        if (!HasMagic) throw new UserException(sector == 0 ? T("This is not a PlayStation 2 drive.") : T($"The partition table of the drive is damaged at sector {sector}: no header."));
        if (!IsChecksumRight) throw new UserException(T($"The partition table of the drive is damaged at sector {sector}: wrong checksum."));
        if (Start != sector) throw new UserException(T($"The partition table of the drive is damaged at sector {sector}: the header belongs to sector {Start}."));
    }

    public void SetName(string name)
    {
        var field = data.AsSpan(NameOffset, PartitionNames.FieldSize);
        field.Clear();
        Encoding.Latin1.GetBytes(name, field);
        System.Buffers.Binary.BinaryPrimitives.WriteUInt32LittleEndian(data, CalculateChecksum());
    }

    public ReadOnlySpan<byte> Bytes => data;

    private uint CalculateChecksum()
    {
        uint sum = 0;
        for (int i = 4; i < ApaTable.HeaderSize; i += 4) unchecked { sum += data.Bytes.U32Le(i); }
        return sum;
    }

    private DateTime? ReadDate(int offset)
    {
        var date = data.Bytes.Slice(offset, 8);
        try { return date.U16Le(6) < 1990 ? null : new DateTime(date.U16Le(6), date[5], date[4], date[3], date[2], date[1], DateTimeKind.Unspecified); }
        catch (ArgumentOutOfRangeException) { return null; }
    }
}
