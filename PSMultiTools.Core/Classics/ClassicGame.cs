using System.Buffers;
using System.Runtime.InteropServices;
using System.Text.RegularExpressions;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Discs;
using PSMultiTools.Core.Formats;

namespace PSMultiTools.Core.Classics;

/// <summary>Consoles whose games run in an emulator on PS4 and PS5.</summary>
public enum ClassicConsole
{
    Ps1,
    Ps2,
    Psp,
}

/// <summary>What the first disc tells about a game.</summary>
public sealed partial class ClassicGame
{
    private const int MaxPicture = 8 << 20;

    private ClassicGame(ClassicConsole console, string path) => (Console, Path) = (console, path);

    public ClassicConsole Console { get; }

    public string Path { get; }

    /// <summary>For example "SLUS-20002" or "ULUS-10041", "" when the disc does not tell it.</summary>
    public string Id { get; private init; } = "";

    /// <summary>Title of the lists or of PARAM.SFO, else the file name without region and disc number.</summary>
    public string Title { get; private init; } = "";

    /// <summary>The id without line, as the package needs it: "SLUS20002".</summary>
    public string TitleId => Id.Replace("-", "", StringComparison.Ordinal);

    /// <summary>PS2: name of the program on the disc, for example "SLUS_200.02". The configuration files are named like this.</summary>
    public string BootName { get; private init; } = "";

    /// <summary>PS2: checksum of the program as PCSX2 shows it. Widescreen patches are named like this.</summary>
    public uint? Crc { get; private init; }

    /// <summary>PS1: value for games with LibCrypt.</summary>
    public ushort? LibCrypt { get; private init; }

    /// <summary>PSP: ICON0.PNG of the disc.</summary>
    public byte[]? Icon { get; private init; }

    /// <summary>PSP: PIC1.PNG of the disc.</summary>
    public byte[]? Background { get; private init; }

    /// <summary>Reads a disc image. Fails when the file is no image, but not when only the id is missing.</summary>
    public static ClassicGame Read(ClassicConsole console, string path)
    {
        using var disc = DiscImage.Open(path);
        return console switch { ClassicConsole.Ps1 => ReadPs1(disc, path), ClassicConsole.Ps2 => ReadPs2(disc, path), _ => ReadPsp(disc, path) };
    }

    /// <summary>"Game Name (USA) (Disc 1) [v1.1].iso" becomes "Game Name".</summary>
    public static string TitleOfFile(string path)
    {
        string name = Brackets().Replace(System.IO.Path.GetFileNameWithoutExtension(path).Replace('_', ' '), " ");
        name = Spaces().Replace(name, " ").Trim(' ', '-');
        return name.Length > 0 ? name : System.IO.Path.GetFileNameWithoutExtension(path);
    }

    /// <summary>The lists have a title for each disc, "Game [Disc1of2]". A package holds all of them.</summary>
    internal static string? WithoutDiscNumber(string? title) => title is null ? null : DiscNumber().Replace(title, "").Trim();

    /// <summary>XOR of all 32-bit words of a program. One to three bytes at the end do not count.</summary>
    public static uint ChecksumOf(Stream program)
    {
        byte[] buffer = ArrayPool<byte>.Shared.Rent(1 << 16);
        try
        {
            uint sum = 0;
            for (int read; (read = program.ReadAtLeast(buffer.AsSpan(0, 1 << 16), 1 << 16, throwOnEndOfStream: false)) >= 4;)
            {
                foreach (uint word in MemoryMarshal.Cast<byte, uint>(buffer.AsSpan(0, read & ~3))) sum ^= word;
                if (read < 1 << 16) break;
            }
            return BitConverter.IsLittleEndian ? sum : System.Buffers.Binary.BinaryPrimitives.ReverseEndianness(sum);
        }
        finally { ArrayPool<byte>.Shared.Return(buffer); }
    }

    private static ClassicGame ReadPs1(DiscImage disc, string path)
    {
        string id = DiscIds.Read(disc) ?? "";
        return new ClassicGame(ClassicConsole.Ps1, path) { Id = id, Title = WithoutDiscNumber(GameTitles.Ps1(id)) ?? TitleOfFile(path), LibCrypt = GameTitles.LibCrypt(id) };
    }

    private static ClassicGame ReadPs2(DiscImage disc, string path)
    {
        string id = DiscIds.Read(disc) ?? "", boot = DiscIds.BootFile(disc) ?? "";
        using var program = boot.Length > 0 ? disc.OpenFile(boot) : null;
        return new ClassicGame(ClassicConsole.Ps2, path)
        {
            Id = id, Title = WithoutDiscNumber(GameTitles.Ps2(id)) ?? TitleOfFile(path), BootName = id.Length > 0 ? DiscIds.ToBootName(id) : "", Crc = program is null ? null : ChecksumOf(program),
        };
    }

    private static ClassicGame ReadPsp(DiscImage disc, string path)
    {
        if (disc.ReadFile("PSP_GAME/PARAM.SFO", 1 << 20) is not { } data || SfoFile.TryParse(data) is not { } sfo) throw new UserException(T($"{System.IO.Path.GetFileName(path)} is not a PSP game: PSP_GAME/PARAM.SFO is missing."));
        string id = sfo.Text("DISC_ID"), umd = disc.ReadFile("UMD_DATA.BIN", 64) is { } head ? head.Bytes.ZeroTerminated(0, 10, System.Text.Encoding.ASCII) : "";
        if (PspId().Match(umd + " " + id) is { Success: true } match) id = $"{match.Groups[1].Value}-{match.Groups[2].Value}";
        string title = Spaces().Replace(sfo.Text("TITLE"), " ").Trim();
        return new ClassicGame(ClassicConsole.Psp, path)
        {
            Id = id, Title = title.Length > 0 ? title : TitleOfFile(path), Icon = Picture("ICON0.PNG"), Background = Picture("PIC1.PNG"),
        };

        byte[]? Picture(string name) => disc.Find("PSP_GAME/" + name) is { Size: > 0 and < MaxPicture } ? disc.ReadFile("PSP_GAME/" + name) : null;
    }

    [GeneratedRegex(@"\s*(\([^)]*\)|\[[^\]]*\])")]
    private static partial Regex Brackets();

    [GeneratedRegex(@"\s*[\[(]\s*Discs?\s*\d[^\])]*[\])]", RegexOptions.IgnoreCase)]
    private static partial Regex DiscNumber();

    [GeneratedRegex(@"\s+")]
    private static partial Regex Spaces();

    [GeneratedRegex(@"\b([A-Z]{4})-?(\d{5})")]
    private static partial Regex PspId();
}
