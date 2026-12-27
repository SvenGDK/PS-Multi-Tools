using System.Text;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Ps3;

/// <summary>One part of the program in a SELF file.</summary>
public sealed record SelfSegment(ulong Offset, ulong Size, uint Compression, uint Encryption, uint Unknown1, uint Unknown2)
{
    public bool IsCompressed => Compression == 2;

    public bool IsEncrypted => Encryption == 1;
}

/// <summary>A block of additional data: 1 = control flags, 2 = digests and required firmware, 3 = NP-DRM data.</summary>
public sealed record SelfControlInfo(uint Type, long Position, byte[] Data);

public sealed record ElfProgramHeader(uint Type, uint Flags, ulong Offset, ulong VirtualAddress, ulong PhysicalAddress, ulong FileSize, ulong MemorySize, ulong Alignment);

public sealed record ElfSectionHeader(uint Name, uint Type, ulong Flags, ulong Address, ulong Offset, ulong Size, uint Link, uint Info, ulong Alignment, ulong EntrySize);

/// <summary>Header of an ELF file.</summary>
public sealed record ElfHeader(bool Is64Bit, ushort Type, ushort Machine, uint Version, ulong Entry, ulong ProgramHeaders, ulong SectionHeaders, uint Flags,
    ushort HeaderSize, ushort ProgramHeaderSize, ushort ProgramHeaderCount, ushort SectionHeaderSize, ushort SectionHeaderCount, ushort NameSection);

/// <summary>
/// The readable header of a signed PS3 program (SELF, SPRX, EBOOT.BIN). Encrypted parts are not touched.
/// </summary>
public sealed class SelfFile
{
    /// <summary>The "SCE" signature.</summary>
    public const uint Magic = 0x53434500;
    private const int MaxHeaders = 512;
    private readonly Stream file;
    private readonly long start;

    private SelfFile(Stream file, long start)
    {
        (this.file, this.start) = (file, start);
        var head = Read(0, 0x70).Bytes;
        if (head.U32Be(0) != Magic) throw new UserException(T("This is not a signed PS3 program. It has no SCE header."));
        HeaderVersion = head.U32Be(4);
        KeyRevision = head.U16Be(8);
        Category = head.U16Be(0x0A);
        MetadataOffset = head.U32Be(0x0C);
        HeaderLength = head.U64Be(0x10);
        FileSize = head.U64Be(0x18);
        if (Category != 1)
            throw new UserException(Category switch { 2 => T("This is a revoke list, not a program."), 3 => T("This is a system package, not a program."),
                _ => T($"The file type {Category} is unknown. Only SELF and SPRX files can be read.") });
        if (HeaderVersion != 2) throw new UserException(T("This program is not for the PS3."));

        InfoOffset = head.U64Be(0x28);
        ElfOffset = head.U64Be(0x30);
        ProgramHeaderOffset = head.U64Be(0x38);
        SectionHeaderOffset = head.U64Be(0x40);
        SegmentInfoOffset = head.U64Be(0x48);
        VersionOffset = head.U64Be(0x50);
        ControlOffset = head.U64Be(0x58);
        ControlSize = head.U64Be(0x60);

        var info = Read(InfoOffset, 0x18).Bytes;
        AuthorityId = info.U64Be(0);
        VendorId = info.U32Be(8);
        ProgramType = info.U32Be(0x0C);
        ProgramVersion = info.U64Be(0x10);
        Elf = ReadElf(Read(ElfOffset, 0x40));
        ControlInfos = ReadControlInfos();
        Segments = ReadSegments();
        ProgramHeaders = ReadProgramHeaders();
        SectionHeaders = ReadSectionHeaders();
    }

    public uint HeaderVersion { get; }

    /// <summary>Number of the key pair. 0x8000 marks programs for debug consoles, which are not encrypted.</summary>
    public ushort KeyRevision { get; }

    public bool IsDebug => (KeyRevision & 0x8000) != 0;

    public ushort Category { get; }

    public uint MetadataOffset { get; }

    public ulong HeaderLength { get; }

    /// <summary>Size of the program without the header.</summary>
    public ulong FileSize { get; }

    public ulong InfoOffset { get; }

    public ulong ElfOffset { get; }

    public ulong ProgramHeaderOffset { get; }

    public ulong SectionHeaderOffset { get; }

    public ulong SegmentInfoOffset { get; }

    public ulong VersionOffset { get; }

    public ulong ControlOffset { get; }

    public ulong ControlSize { get; }

    public ulong AuthorityId { get; }

    public uint VendorId { get; }

    /// <summary>4 = application, 8 = NP-DRM application, others belong to the system.</summary>
    public uint ProgramType { get; }

    public ulong ProgramVersion { get; }

    public ElfHeader Elf { get; }

    public IReadOnlyList<SelfControlInfo> ControlInfos { get; }

    public IReadOnlyList<SelfSegment> Segments { get; }

    public IReadOnlyList<ElfProgramHeader> ProgramHeaders { get; }

    /// <summary>Null when they are outside of the readable file, which is normal for games.</summary>
    public IReadOnlyList<ElfSectionHeader>? SectionHeaders { get; }

    /// <summary>Position of the 8 bytes with the required firmware from the start of the file, or null when the program does not state one.</summary>
    public long? FirmwarePosition => ControlInfos.FirstOrDefault(c => c is { Type: 2, Data.Length: >= 0x40 }) is { } digest ? digest.Position + 0x38 : null;

    /// <summary>Required firmware as decimal number: 42100 for 4.21. Null when the program does not state one.</summary>
    public ulong? Firmware => ControlInfos.FirstOrDefault(c => c is { Type: 2, Data.Length: >= 0x40 })?.Data.Bytes.U64Be(0x38) is { } value && value != 0 ? value : null;

    /// <summary>"4.21", or "" when the program does not state a firmware.</summary>
    public string FirmwareText => Firmware is { } value and >= 10000 and < 100000
        ? string.Create(System.Globalization.CultureInfo.InvariantCulture, $"{value / 10000}.{value % 10000 / 100:00}") : "";

    /// <summary>Content ID of NP-DRM programs, or "".</summary>
    public string ContentId => ControlInfos.FirstOrDefault(c => c is { Type: 3, Data.Length: >= 0x50 }) is { } drm ? drm.Data.Bytes.ZeroTerminated(0x20, 0x30, Encoding.ASCII) : "";

    /// <summary>Reads the header at the present position of a stream.</summary>
    public static SelfFile Read(Stream file)
    {
        try { return new SelfFile(file, file.Position); }
        catch (EndOfStreamException ex) { throw new UserException(T("The program is damaged or incomplete: its header points outside of the file."), ex); }
    }

    public static SelfFile Load(string path)
    {
        using var file = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite);
        return Read(file);
    }

    private byte[] Read(ulong offset, int count) => offset <= long.MaxValue ? file.ReadAt(start + (long)offset, count) : throw new EndOfStreamException();

    private static ElfHeader ReadElf(byte[] bytes)
    {
        var data = bytes.Bytes;
        if (data.U32Be(0) != 0x7F454C46) throw new UserException(T("The program is damaged: it has no ELF header."));
        return data[4] == 2
            ? new ElfHeader(true, data.U16Be(16), data.U16Be(18), data.U32Be(20), data.U64Be(24), data.U64Be(32), data.U64Be(40), data.U32Be(48), data.U16Be(52),
                data.U16Be(54), data.U16Be(56), data.U16Be(58), data.U16Be(60), data.U16Be(62))
            : new ElfHeader(false, data.U16Be(16), data.U16Be(18), data.U32Be(20), data.U32Be(24), data.U32Be(28), data.U32Be(32), data.U32Be(36), data.U16Be(40),
                data.U16Be(42), data.U16Be(44), data.U16Be(46), data.U16Be(48), data.U16Be(50));
    }

    private List<SelfControlInfo> ReadControlInfos()
    {
        var list = new List<SelfControlInfo>();
        for (ulong position = 0; position + 16 <= ControlSize && list.Count < 32;)
        {
            var head = Read(ControlOffset + position, 8).Bytes;
            uint type = head.U32Be(0), size = head.U32Be(4);
            if (size < 16 || position + size > ControlSize || size > 1 << 16) break;
            list.Add(new SelfControlInfo(type, (long)(ControlOffset + position), Read(ControlOffset + position, (int)size)));
            position += size;
        }
        return list;
    }

    private List<SelfSegment> ReadSegments()
    {
        var list = new List<SelfSegment>();
        int count = Math.Min((int)Elf.ProgramHeaderCount, MaxHeaders);
        if (SegmentInfoOffset == 0) return list;
        var data = Read(SegmentInfoOffset, count * 0x20).Bytes;
        for (int i = 0; i < count; i++)
        {
            var entry = data[(i * 0x20)..];
            list.Add(new SelfSegment(entry.U64Be(0), entry.U64Be(8), entry.U32Be(0x10), entry.U32Be(0x1C), entry.U32Be(0x14), entry.U32Be(0x18)));
        }
        return list;
    }

    private List<ElfProgramHeader> ReadProgramHeaders()
    {
        int size = Elf.Is64Bit ? 0x38 : 0x20, step = Math.Max(size, (int)Elf.ProgramHeaderSize), count = Math.Min((int)Elf.ProgramHeaderCount, MaxHeaders);
        var data = Read(ProgramHeaderOffset, count * step).Bytes;
        var list = new List<ElfProgramHeader>();
        for (int i = 0; i < count; i++)
        {
            var entry = data[(i * step)..];
            list.Add(Elf.Is64Bit
                ? new ElfProgramHeader(entry.U32Be(0), entry.U32Be(4), entry.U64Be(8), entry.U64Be(16), entry.U64Be(24), entry.U64Be(32), entry.U64Be(40), entry.U64Be(48))
                : new ElfProgramHeader(entry.U32Be(0), entry.U32Be(24), entry.U32Be(4), entry.U32Be(8), entry.U32Be(12), entry.U32Be(16), entry.U32Be(20), entry.U32Be(28)));
        }
        return list;
    }

    private List<ElfSectionHeader>? ReadSectionHeaders()
    {
        if (Elf.SectionHeaderCount == 0) return [];
        int size = Elf.Is64Bit ? 0x40 : 0x28, step = Math.Max(size, (int)Elf.SectionHeaderSize), count = Math.Min((int)Elf.SectionHeaderCount, MaxHeaders);
        if (SectionHeaderOffset == 0 || SectionHeaderOffset > long.MaxValue || start + (long)SectionHeaderOffset + (count * step) > file.Length) return null;
        var data = Read(SectionHeaderOffset, count * step).Bytes;
        var list = new List<ElfSectionHeader>();
        for (int i = 0; i < count; i++)
        {
            var entry = data[(i * step)..];
            list.Add(Elf.Is64Bit
                ? new ElfSectionHeader(entry.U32Be(0), entry.U32Be(4), entry.U64Be(8), entry.U64Be(16), entry.U64Be(24), entry.U64Be(32), entry.U32Be(40), entry.U32Be(44),
                    entry.U64Be(48), entry.U64Be(56))
                : new ElfSectionHeader(entry.U32Be(0), entry.U32Be(4), entry.U32Be(8), entry.U32Be(12), entry.U32Be(16), entry.U32Be(20), entry.U32Be(24), entry.U32Be(28),
                    entry.U32Be(32), entry.U32Be(36)));
        }
        return list;
    }
}
