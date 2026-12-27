using System.Buffers.Binary;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Formats;

namespace PSMultiTools.Core.Packages;

/// <summary>One of the eight parts of a PBP file. Missing parts have the size 0.</summary>
public sealed record PbpSection(string Name, long Offset, long Size)
{
    public bool IsEmpty => Size == 0;
}

/// <summary>What the last part (DATA.PSAR) of a PBP file holds.</summary>
public enum PbpContent
{
    /// <summary>No data, as in most homebrew.</summary>
    None,

    /// <summary>A PSP disc image from the PlayStation Store or from an ISO converter.</summary>
    PspDisc,

    /// <summary>One PS1 disc.</summary>
    Ps1Disc,

    /// <summary>Several PS1 discs.</summary>
    Ps1Discs,

    /// <summary>System software of the PSP.</summary>
    Firmware,

    Other,
}

/// <summary>
/// PBP file of the PSP (EBOOT.PBP): a header with eight offsets, then the parts one after the other without gaps.
/// </summary>
public sealed class PbpFile : IDisposable
{
    private const uint Magic = 0x50425000;
    private const uint UsualVersion = 0x00010000;
    private const int HeaderSize = 0x28;
    private readonly Stream stream;

    private PbpFile(Stream stream, string name)
    {
        this.stream = stream;
        Size = stream.Length;
        var head = stream.ReadUpTo(0, HeaderSize).Bytes;
        if (head.Length < HeaderSize || head.U32Le(0) != Magic) throw new UserException(T($"{name} is not a PBP file."));
        Version = head.U32Le(4);
        var sections = new PbpSection[Names.Count];
        for (int i = 0; i < sections.Length; i++)
        {
            long start = head.U32Le(8 + (i * 4)), end = i + 1 < sections.Length ? head.U32Le(12 + (i * 4)) : Size;
            if (start < HeaderSize || end < start || end > Size) throw new UserException(T($"{name} is damaged or incomplete: {Names[i]} lies outside of the file."));
            sections[i] = new PbpSection(Names[i], start, end - start);
        }
        Sections = sections;
    }

    /// <summary>Names of the parts in the order of the file.</summary>
    public static IReadOnlyList<string> Names { get; } = ["PARAM.SFO", "ICON0.PNG", "ICON1.PMF", "PIC0.PNG", "PIC1.PNG", "SND0.AT3", "DATA.PSP", "DATA.PSAR"];

    public uint Version { get; }

    public long Size { get; }

    public IReadOnlyList<PbpSection> Sections { get; }

    /// <summary>Tells the kind of game by the first bytes of DATA.PSAR.</summary>
    public PbpContent Content
    {
        get
        {
            var section = this["DATA.PSAR"];
            if (section.IsEmpty) return PbpContent.None;
            var head = stream.ReadUpTo(section.Offset, (int)Math.Min(16, section.Size)).Bytes;
            return head.StartsWith("NPUMDIMG"u8) ? PbpContent.PspDisc
                : head.StartsWith("PSISOIMG"u8) ? PbpContent.Ps1Disc
                : head.StartsWith("PSTITLEIMG"u8) ? PbpContent.Ps1Discs
                : head.StartsWith("PSAR"u8) ? PbpContent.Firmware
                : PbpContent.Other;
        }
    }

    /// <summary>A part by its name, for example "ICON0.PNG".</summary>
    public PbpSection this[string name] => Sections.First(s => s.Name.Equals(name, StringComparison.OrdinalIgnoreCase));

    /// <summary>The parts that are not empty, for a PBP file inside of a package. An empty list when the data is no PBP file. The stream stays open.</summary>
    internal static IReadOnlyList<PbpSection> PartsOf(Stream stream)
    {
        try { return [.. new PbpFile(stream, "EBOOT.PBP").Sections.Where(s => !s.IsEmpty)]; }
        catch (UserException) { return []; }
    }

    public static PbpFile Open(string path)
    {
        var file = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
        try { return new PbpFile(file, Path.GetFileName(path)); }
        catch { file.Dispose(); throw; }
    }

    /// <summary>Reads a PBP file inside of another file, for example of a package. The stream is closed with this object.</summary>
    public static PbpFile Open(Stream stream, string name) => new(stream, name);

    /// <summary>A part in memory, or null when it is empty or larger than <paramref name="maxSize"/>.</summary>
    public byte[]? Read(string name, int maxSize = 16 << 20) => this[name] is { IsEmpty: false } section && section.Size <= maxSize ? stream.ReadAt(section.Offset, (int)section.Size) : null;

    /// <summary>The first bytes of a part.</summary>
    public byte[] ReadStart(string name, int count) => this[name] is { } section ? stream.ReadUpTo(section.Offset, (int)Math.Min(count, section.Size)) : [];

    /// <summary>The parameters of the game, or null when they are missing or damaged.</summary>
    public SfoFile? ReadSfo() => Read("PARAM.SFO", 1 << 20) is { } data ? SfoFile.TryParse(data) : null;

    /// <summary>Id of the disc inside: from the image header of PSP games, else from the parameters.</summary>
    public string DiscId
    {
        get
        {
            // The image header starts with "NPUMDIMG", two numbers and the content ID, for example UP0000-ULUS10001_00-0000000000000000.
            if (Content == PbpContent.PspDisc && ReadStart("DATA.PSAR", 0x40).Bytes.ZeroTerminated(0x10, 0x30, System.Text.Encoding.ASCII) is { Length: >= 16 } contentId) return NpPackage.TitleIdOf(contentId);
            return ReadSfo()?.Text("DISC_ID").Replace("-", "", StringComparison.Ordinal) ?? "";
        }
    }

    /// <summary>Writes all parts that are not empty into a folder.</summary>
    /// <returns>The written parts.</returns>
    public IReadOnlyList<PbpSection> Extract(string targetFolder, Operation operation)
    {
        var chosen = Sections.Where(s => !s.IsEmpty).ToList();
        long total = Math.Max(1, chosen.Sum(s => s.Size)), done = 0;
        Folders.Create(targetFolder);
        DiskSpace.Require(targetFolder, total);
        foreach (var section in chosen)
        {
            using var output = new OutputFile(Path.Combine(targetFolder, section.Name));
            stream.Position = section.Offset;
            stream.CopyBytesTo(output.Stream, section.Size, operation, done, total, T($"Writing {section.Name}"));
            output.Commit();
            done += section.Size;
        }
        operation.Report(1, 1);
        return chosen;
    }

    /// <summary>Builds a PBP file.</summary>
    /// <param name="files">The eight parts in the order of <see cref="Names"/>. Null or "" for an empty part.</param>
    public static void Pack(IReadOnlyList<string?> files, string target, Operation operation)
    {
        if (files.Count != Names.Count) throw new ArgumentException($"{Names.Count} files are needed.", nameof(files));
        long[] sizes = [.. files.Select(f => string.IsNullOrEmpty(f) ? 0 : ByteSize.OfFile(f))];
        long total = HeaderSize + sizes.Sum();
        // The offsets are 32-bit numbers. Only the end of the last part may lie behind this border.
        if (total - sizes[^1] > uint.MaxValue) throw new UserException(T("The files are too large for a PBP file. All parts before DATA.PSAR together must be smaller than 4 GB."));

        byte[] header = new byte[HeaderSize];
        BinaryPrimitives.WriteUInt32LittleEndian(header, Magic);
        BinaryPrimitives.WriteUInt32LittleEndian(header.AsSpan(4), UsualVersion);
        long offset = HeaderSize;
        for (int i = 0; i < sizes.Length; i++)
        {
            BinaryPrimitives.WriteUInt32LittleEndian(header.AsSpan(8 + (i * 4)), (uint)offset);
            offset += sizes[i];
        }

        using var output = new OutputFile(target, total);
        output.Stream.Write(header);
        long done = HeaderSize;
        for (int i = 0; i < sizes.Length; i++)
        {
            if (sizes[i] == 0) continue;
            using var source = new FileStream(files[i]!, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 20, FileOptions.SequentialScan);
            source.CopyBytesTo(output.Stream, sizes[i], operation, done, total, T($"Adding {Names[i]}"));
            done += sizes[i];
        }
        output.Commit();
        operation.Report(1, 1);
    }

    /// <summary>Checks that a file fits to its part, so a wrong choice is found before packing. Null when it fits.</summary>
    public static string? CheckPart(string name, string path)
    {
        using var file = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite);
        var head = file.ReadUpTo(0, 16).Bytes;
        if (head.Length == 0) return T("This file is empty.");
        return name.ToUpperInvariant() switch
        {
            "PARAM.SFO" => head.Length >= 4 && head.U32Le(0) == 0x46535000 ? null : T("This is not a PARAM.SFO file."),
            "ICON0.PNG" or "PIC0.PNG" or "PIC1.PNG" => head.StartsWith((ReadOnlySpan<byte>)[0x89, 0x50, 0x4E, 0x47]) ? null : T("This is not a PNG picture."),
            "ICON1.PMF" => head.StartsWith("PSMF"u8) ? null : T("This is not a PMF video."),
            "SND0.AT3" => head.StartsWith("RIFF"u8) ? null : T("This is not an ATRAC3 sound file."),
            "DATA.PSP" => head.StartsWith("~PSP"u8) || head.StartsWith("~SCE"u8) || head.StartsWith((ReadOnlySpan<byte>)[0x7F, 0x45, 0x4C, 0x46]) ? null : T("This is not a PSP program. It has to start with ~PSP or ELF."),
            _ => null,
        };
    }

    /// <summary>Readable name of a content kind.</summary>
    public static string Describe(PbpContent content) => content switch
    {
        PbpContent.PspDisc => T("PSP disc image"),
        PbpContent.Ps1Disc => T("PS1 disc"),
        PbpContent.Ps1Discs => T("PS1 game with several discs"),
        PbpContent.Firmware => T("PSP system software"),
        PbpContent.None => T("Program without disc data"),
        _ => T("Other data"),
    };

    public void Dispose() => stream.Dispose();
}
