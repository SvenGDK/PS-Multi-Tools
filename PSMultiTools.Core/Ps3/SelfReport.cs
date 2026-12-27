using System.Globalization;
using System.Text;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Ps3;

/// <summary>The header of a SELF file as text, in the layout of the program readself.</summary>
public static class SelfReport
{
    /// <summary>Title of the part that needs keys. readself writes it when it finds its key files.</summary>
    public const string MetadataTitle = "Encrypted Metadata";
    private const string ElfTitle = "ELF header";

    public static string ProgramTypeName(uint type) => type switch
    {
        1 => "level 0",
        2 => "level 1",
        3 => "level 2",
        4 => "application",
        5 => "isolated SPU module",
        6 => "secure loader",
        8 => "NP-DRM application",
        _ => "unknown",
    };

    public static string KeyRevisionName(ushort revision) => revision switch
    {
        0 => "Retail (Type 0)",
        1 => "Retail",
        2 => "Retail (Type 1)",
        >= 0x8000 => "Devkit",
        _ => $"Retail (key {revision:X2})",
    };

    public static string ElfTypeName(ushort type) => type switch
    {
        0 => "None",
        1 => "Relocatable file",
        2 => "Executable file",
        3 => "Shared object file",
        4 => "Core file",
        0xFFA4 => "PRX module",
        _ => "unknown",
    };

    public static string MachineName(ushort machine) => machine switch
    {
        20 => "PowerPC",
        21 => "PowerPC64",
        23 => "SPE",
        _ => "unknown",
    };

    /// <param name="self">The program.</param>
    /// <param name="metadata">Text of the metadata part from readself, or null to leave it out.</param>
    public static string Create(SelfFile self, string? metadata = null)
    {
        var text = new Lines();
        AddSelfHeader(text, self);
        AddControlInfo(text, self);
        AddSegments(text, self);
        if (metadata is not null) text.Add(MetadataTitle).Add(metadata.TrimEnd()).Add();
        AddElfHeader(text, self.Elf);
        AddProgramHeaders(text, self);
        AddSectionHeaders(text, self);
        return text.ToString();
    }

    /// <summary>The metadata part of the output of readself, without its title. Null when it is missing.</summary>
    public static string? FindMetadata(string output)
    {
        output = output.ReplaceLineEndings("\n");
        int from = output.IndexOf(MetadataTitle + "\n", StringComparison.Ordinal);
        if (from < 0) return null;
        from += MetadataTitle.Length + 1;
        int to = output.IndexOf(ElfTitle + "\n", from, StringComparison.Ordinal);
        return (to < 0 ? output[from..] : output[from..to]).Trim('\n');
    }

    private static void AddSelfHeader(Lines text, SelfFile self) => text
        .Add("SELF header")
        .Add($"  elf #1 offset:  {Long(self.ElfOffset)}")
        .Add($"  header len:     {Long(self.HeaderLength)}")
        .Add($"  meta offset:    {Long(self.MetadataOffset)}")
        .Add($"  phdr offset:    {Long(self.ProgramHeaderOffset - self.ElfOffset)}")
        .Add($"  shdr offset:    {Long(self.SectionHeaderOffset - self.ElfOffset)}")
        .Add($"  file size:      {Long(self.FileSize)}")
        .Add($"  auth id:        {Long(self.AuthorityId)}")
        .Add($"  vendor id:      {self.VendorId:x8}")
        .Add($"  info offset:    {Long(self.InfoOffset)}")
        .Add($"  sinfo offset:   {Long(self.SegmentInfoOffset)}")
        .Add($"  version offset: {Long(self.VersionOffset)}")
        .Add($"  control info:   {Long(self.ControlOffset)} ({Long(self.ControlSize)} bytes)")
        .Add($"  app version:    {(ushort)(self.ProgramVersion >> 48):x}.{(ushort)(self.ProgramVersion >> 32):x}.{(uint)self.ProgramVersion:x}")
        .Add($"  SDK type:       {KeyRevisionName(self.KeyRevision)}")
        .Add($"  app type:       {ProgramTypeName(self.ProgramType)}")
        .Add();

    private static void AddControlInfo(Lines text, SelfFile self)
    {
        text.Add("Control info");
        foreach (var info in self.ControlInfos)
        {
            var data = info.Data.Bytes;
            switch (info.Type)
            {
                case 1 when data.Length == 0x30:
                    text.Add("  control flags:").Add($"    {Hash(data.Slice(0x10, 0x10))}");
                    break;
                case 2 when data.Length is 0x30 or 0x40:
                    text.Add("  file digest:").Add($"    {Hash(data.Slice(0x10, 0x14))}");
                    if (data.Length == 0x40)
                    {
                        string firmware = self.FirmwareText.Length > 0 ? self.FirmwareText : data.U64Be(0x38).ToString(CultureInfo.InvariantCulture);
                        text.Add($"    {Hash(data.Slice(0x24, 0x14))}").Add($"  required firmware: {firmware}");
                    }
                    break;
                case 3 when data.Length == 0x90:
                    text.Add("  NPDRM info:")
                        .Add($"    magic: {data.U32Be(0x10):x8}")
                        .Add($"    version: {data.U32Be(0x14):x8}")
                        .Add($"    license type: {data.U32Be(0x18):x8} ({LicenseName(data.U32Be(0x18))})")
                        .Add($"    app type: {data.U32Be(0x1C):x8}")
                        .Add($"    content_id: {self.ContentId}")
                        .Add($"    digest:    {Hash(data.Slice(0x50, 0x10))}")
                        .Add($"    invdigest: {Hash(data.Slice(0x60, 0x10))}")
                        .Add($"    xordigest: {Hash(data.Slice(0x70, 0x10))}");
                    break;
                default:
                    text.Add($"  type {info.Type}:");
                    for (int i = 0; i < data.Length; i += 16) text.Add($"    {Hash(data[i..Math.Min(data.Length, i + 16)])}");
                    break;
            }
        }
        text.Add();
    }

    private static string LicenseName(uint type) => type switch { 1 => "network", 2 => "local", 3 => "free", _ => "unknown" };

    private static void AddSegments(Lines text, SelfFile self)
    {
        text.Add("Section header").Add("    offset             size              compressed unk1     unk2     encrypted");
        foreach (var s in self.Segments)
        {
            string compressed = s.Compression switch { 1 => "[NO ]", 2 => "[YES]", _ => "[???]" }, encrypted = s.Encryption switch { 0 => "[N/A]", 1 => "[YES]", 2 => "[NO ]", _ => "[???]" };
            text.Add($"    {Long(s.Offset)}  {Long(s.Size)} {compressed}      {s.Unknown1:x8} {s.Unknown2:x8} {encrypted}");
        }
        text.Add();
    }

    private static void AddElfHeader(Lines text, ElfHeader elf)
    {
        string Address(ulong value) => elf.Is64Bit ? Long(value) : $"{value:x8}";
        text.Add(ElfTitle)
            .Add($"  type:                                 {ElfTypeName(elf.Type)}")
            .Add($"  machine:                              {MachineName(elf.Machine)}")
            .Add($"  version:                              {elf.Version}")
            .Add($"  phdr offset:                          {Address(elf.ProgramHeaders)}")
            .Add($"  shdr offset:                          {Address(elf.SectionHeaders)}")
            .Add($"  entry:                                {Address(elf.Entry)}")
            .Add($"  flags:                                {elf.Flags:x8}")
            .Add($"  header size:                          {elf.HeaderSize:x8}")
            .Add($"  program header size:                  {elf.ProgramHeaderSize:x8}")
            .Add($"  program headers:                      {elf.ProgramHeaderCount}")
            .Add($"  section header size:                  {elf.SectionHeaderSize:x8}")
            .Add($"  section headers:                      {elf.SectionHeaderCount}")
            .Add($"  section header string table index:    {elf.NameSection}")
            .Add();
    }

    private static void AddProgramHeaders(Lines text, SelfFile self)
    {
        text.Add("Program headers");
        if (self.ProgramHeaders.Count == 0) { text.Add("No program headers in this file.").Add(); return; }
        bool wide = self.Elf.Is64Bit;
        if (wide) text.Add("    type  offset            vaddr             paddr").Add("          memsize           filesize          PPU  SPE  RSX  align");
        else text.Add("    type  offset   vaddr    paddr    memsize  filesize  PPU  SPE  RSX  align");
        foreach (var p in self.ProgramHeaders)
        {
            string type = p.Type switch { 0 => "NULL", 1 => "LOAD", 2 => "DYN", 3 => "INTPR", 4 => "NOTE", 5 => "SHLIB", 6 => "PHDR", 7 => "TLS", _ => "?????" };
            string rights = $"{Rights(p.Flags)}  {Rights(p.Flags >> 20)}  {Rights(p.Flags >> 24)}";
            if (wide)
                text.Add($"    {type,5} {Long(p.Offset)} {Long(p.VirtualAddress)} {Long(p.PhysicalAddress)}")
                    .Add($"          {Long(p.MemorySize)} {Long(p.FileSize)} {rights}  {Long(p.Alignment)}");
            else text.Add($"    {type,5} {p.Offset:x8} {p.VirtualAddress:x8} {p.PhysicalAddress:x8} {p.MemorySize:x8} {p.FileSize:x8}  {rights}  {p.Alignment:x8}");
        }
        text.Add();
    }

    private static void AddSectionHeaders(Lines text, SelfFile self)
    {
        text.Add("Section headers");
        if (self.SectionHeaders is not { } sections) { text.Add("The section headers are not part of the readable file."); return; }
        if (sections.Count == 0) { text.Add("No section headers in this file."); return; }
        bool wide = self.Elf.Is64Bit;
        text.Add(wide ? "  [Nr] Type      Addr              Off               Size              ES Flg Lk  Inf Al" : "  [Nr] Type      Addr     Off      Size     ES Flg Lk  Inf Al");
        for (int i = 0; i < sections.Count; i++)
        {
            var s = sections[i];
            string type = s.Type switch { 0 => "NULL", 1 => "PROGBITS", 2 => "SYMTAB", 3 => "STRTAB", 4 => "RELA", 5 => "HASH", 6 => "DYNAMIC", 7 => "NOTE", 8 => "NOBITS",
                9 => "REL", 10 => "SHLIB", 11 => "DYNSYM", _ => "????" };
            string flags = $"{((s.Flags & 1) != 0 ? 'w' : ' ')}{((s.Flags & 2) != 0 ? 'a' : ' ')}{((s.Flags & 4) != 0 ? 'e' : ' ')}";
            string places = wide ? $"{Long(s.Address)} {Long(s.Offset)} {Long(s.Size)}" : $"{s.Address:x8} {s.Offset:x8} {s.Size:x8}";
            text.Add($"  [{i:00}] {type,-9} {places} {s.EntrySize:00} {flags} {s.Link:00}  {s.Info:000} {s.Alignment:00}");
        }
    }

    private static string Rights(uint flags) => $"{((flags & 4) != 0 ? 'r' : '-')}{((flags & 2) != 0 ? 'w' : '-')}{((flags & 1) != 0 ? 'x' : '-')}";

    private static string Long(ulong value) => string.Create(CultureInfo.InvariantCulture, $"{(uint)(value >> 32):x8}_{(uint)value:x8}");

    private static string Hash(ReadOnlySpan<byte> data) => string.Join(' ', Convert.ToHexStringLower(data).Chunk(2).Select(c => new string(c)));

    private sealed class Lines
    {
        private readonly StringBuilder text = new();

        public Lines Add(string line = "")
        {
            text.Append(line).Append('\n');
            return this;
        }

        public override string ToString() => text.ToString().TrimEnd('\n');
    }
}
