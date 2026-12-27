using System.Text;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Psx.Drives;

/// <summary>Texts of icon.sys, as the menu of the console shows them.</summary>
public sealed record IconText(string Title, string Subtitle);

/// <summary>One file of the header area.</summary>
public sealed record HeaderFile(string Name, byte[] Data);

/// <summary>
/// The area in front of the data of a partition ("PS2ICON3D"): start settings, texts, icons and an optional program. The console reads
/// it for its menu, and hdl_dump writes it with modify_header.
/// </summary>
public static class PartitionHeader
{
    public const int MaxTextSize = 0x200;
    public const int MaxIconSize = 0x3F800;
    public const int MaxDeleteIconSize = 0xC0000;
    public const int MaxProgramSize = 0x1F0000;

    private const int AreaSector = 0x1000 / RawDrive.SectorSize;
    private const int AreaSize = 0x3FF000;
    private const int TableOffset = 0x10;
    private const int MaxEntries = 62;
    private static readonly string[] Names = ["system.cnf", "icon.sys", "list.ico", "del.ico", "boot.kelf", "boot.kirx"];

    /// <summary>All files of the header, or an empty list when the partition has none.</summary>
    public static IReadOnlyList<HeaderFile> Read(IRawDrive drive, long partitionStart, Operation operation)
    {
        var table = drive.Read(partitionStart + AreaSector, 1).Bytes;
        if (!HasMagic(table)) return [];
        var files = new List<HeaderFile>();
        for (int i = 0; i < MaxEntries; i++)
        {
            operation.ThrowIfCancelled();
            if (Entry(table, i) is not { } entry) continue;
            files.Add(new HeaderFile(i < Names.Length ? Names[i] : $"HEADER_{i}", ReadEntry(drive, partitionStart, entry.Offset, entry.Size)));
        }
        return files;
    }

    /// <summary>Only the texts, for lists of partitions.</summary>
    internal static IconText? ReadIconText(IRawDrive drive, long partitionStart)
    {
        var area = drive.Read(partitionStart + AreaSector, 4).Bytes;
        if (!HasMagic(area) || Entry(area, 1) is not { Size: <= MaxTextSize } entry) return null;
        byte[] data = entry.Offset + entry.Size <= area.Length ? area.Slice(entry.Offset, entry.Size).ToArray() : ReadEntry(drive, partitionStart, entry.Offset, entry.Size);
        var icon = Projects.IconSys.Parse(data);
        return new IconText(icon.Title, icon.Subtitle);
    }

    private static bool HasMagic(ReadOnlySpan<byte> area) => area.StartsWith("PS2ICON3D"u8);

    /// <summary>Position and size of an entry. Offsets count from the start of the area.</summary>
    private static (int Offset, int Size)? Entry(ReadOnlySpan<byte> area, int index)
    {
        uint offset = area.U32Le(TableOffset + (index * 8)), size = area.U32Le(TableOffset + (index * 8) + 4);
        return size == 0 || offset + (ulong)size > AreaSize ? null : ((int)offset, (int)size);
    }

    private static byte[] ReadEntry(IRawDrive drive, long partitionStart, int offset, int size)
    {
        int skip = offset % RawDrive.SectorSize, sectors = (skip + size + RawDrive.SectorSize - 1) / RawDrive.SectorSize;
        return drive.Read(partitionStart + AreaSector + (offset / RawDrive.SectorSize), sectors).AsSpan(skip, size).ToArray();
    }
}

/// <summary>Description of a game at the start of its partition.</summary>
internal static class HdlGameHeader
{
    private const int Sector = 0x101000 / RawDrive.SectorSize;
    private const uint Magic = 0xDEADFEED;
    private const int TitleOffset = 8;
    private const int TitleField = 0xA0;

    /// <summary>Longest title of hdl_dump and Open PS2 Loader in bytes.</summary>
    public const int MaxTitle = 64;

    public static HdlGame? Read(IRawDrive drive, long partitionStart)
    {
        var data = drive.Read(partitionStart + Sector, ApaTable.HeaderSectors).Bytes;
        if (data.U32Le(0) != Magic) return null;
        long size = 0;
        for (int i = 0; i < Math.Min((int)data[0xF0], 65); i++) size += data.U32Le(0xF5 + (i * 12) + 8) * 256L;
        return new HdlGame
        {
            Title = data.ZeroTerminated(TitleOffset, TitleField, Encoding.UTF8),
            Startup = data.ZeroTerminated(0xAC, 16, Encoding.ASCII),
            Flags = data[0xA9],
            Dma = data.U16Le(0xAA),
            IsDvd = data[0xEC] == 0x14,
            ImageSize = size,
        };
    }

    public static void WriteTitle(IRawDrive drive, long partitionStart, string title)
    {
        byte[] text = Encoding.UTF8.GetBytes(title);
        if (text.Length > MaxTitle) throw new UserException(T($"The title is too long. At most {MaxTitle} characters are possible."));
        byte[] data = drive.Read(partitionStart + Sector, ApaTable.HeaderSectors);
        if (data.Bytes.U32Le(0) != Magic) throw new UserException(T("The partition contains no game."));
        data.AsSpan(TitleOffset, TitleField).Clear();
        text.CopyTo(data, TitleOffset);
        drive.Write(partitionStart + Sector, data);
        drive.Flush();
    }
}
