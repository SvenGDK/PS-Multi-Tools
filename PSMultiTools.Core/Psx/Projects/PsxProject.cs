using System.Globalization;
using System.Text;
using System.Text.RegularExpressions;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Psx.Drives;

namespace PSMultiTools.Core.Psx.Projects;

public enum PsxProjectKind
{
    /// <summary>A PS2 program.</summary>
    Homebrew,
    Ps1Game,
    Ps2Game,
}

/// <summary>
/// One project: a .CFG file with its settings and a folder with everything that goes to the console. The first ten lines have the
/// format of all earlier versions. Settings that are new in version 17 follow behind them, where older versions do not look.
/// </summary>
public sealed partial class PsxProject
{
    public const string FileExtension = ".CFG";
    public const string ProgramFile = "EXECUTE.KELF";
    public const string IconFile = "list.ico";
    public const int MaxDiscs = 4;

    /// <summary>Path of the .CFG file. Empty until the project is saved for the first time.</summary>
    public string File { get; set; } = "";

    public PsxProjectKind Kind { get; set; }

    /// <summary>Name in the list of projects.</summary>
    public string Name { get; set; } = "";

    /// <summary>Subtitle of a program, SLUS-12345 for PS1 games, SLUS_123.45 for PS2 games.</summary>
    public string Id { get; set; } = "";

    public string Folder { get; set; } = "";

    /// <summary>The ELF file, the first VCD file or the disc image. It can lie anywhere.</summary>
    public string Source { get; set; } = "";

    /// <summary>EXECUTE.KELF was created.</summary>
    public bool IsPrepared { get; set; }

    /// <summary>Discs 2 to 4 of a PS1 game.</summary>
    public List<string> MoreDiscs { get; } = [];

    /// <summary>Name of the partition for the menu, "PP.…". Empty until it is known.</summary>
    public string Partition { get; set; } = "";

    /// <summary>Compatibility modes of a PS2 game, one bit for each.</summary>
    public int Flags { get; set; }

    /// <summary>Transfer mode of a PS2 game.</summary>
    public string Dma { get; set; } = HdlOptions.DefaultDma;

    /// <summary>All discs of a PS1 game, the first one included.</summary>
    public IReadOnlyList<string> Discs => Source.Length == 0 ? [] : [Source, .. MoreDiscs];

    /// <summary>Id in the form SLUS-12345, or empty when it is none.</summary>
    public string TitleId => ToTitleId(Id);

    public string KindName => Kind switch { PsxProjectKind.Homebrew => T("Homebrew"), PsxProjectKind.Ps1Game => T("PS1 game"), _ => T("PS2 game") };

    public string PathOf(params ReadOnlySpan<string> parts) => Path.Combine([Folder, .. parts]);

    public static string DiscName(int index) => string.Create(CultureInfo.InvariantCulture, $"IMAGE{index}.VCD");

    /// <summary>Reads a project file. Earlier versions found the values by line number, so unknown keys in the first lines are accepted.</summary>
    public static PsxProject Load(string path)
    {
        var text = TextLines.Parse(System.IO.File.ReadAllText(path, Encoding.UTF8), "=");
        string Value(string key) => text[key] ?? throw new UserException(T($"{Path.GetFileName(path)} is not a complete project: the line {key} is missing."));
        var project = new PsxProject
        {
            File = path,
            Name = Value("TITLE"),
            Id = Value("ID"),
            Folder = Value("DIR"),
            Source = Value("ELForISO"),
            IsPrepared = !Value("SIGNED").Equals("FALSE", StringComparison.OrdinalIgnoreCase),
            Kind = Value("TYPE").Equals("APP", StringComparison.OrdinalIgnoreCase) ? PsxProjectKind.Homebrew
                : Value("GAMETYPE").Equals("PS1", StringComparison.OrdinalIgnoreCase) ? PsxProjectKind.Ps1Game : PsxProjectKind.Ps2Game,
            Partition = text["PARTITION"] ?? "",
            Flags = HdlOptions.ParseFlags(text["FLAGS"] ?? "") ?? 0,
            Dma = text["DMA"] is { } dma && HdlOptions.DmaModes.Contains(dma) ? dma : HdlOptions.DefaultDma,
        };
        if (project.Name.Length == 0) project.Name = Path.GetFileNameWithoutExtension(path);
        if (project.Kind == PsxProjectKind.Ps1Game)
            for (int i = 1; i < MaxDiscs; i++) if (text[$"IMAGE{i}"] is { Length: > 0 } disc) project.MoreDiscs.Add(disc);
        return project;
    }

    /// <summary>Writes the project file.</summary>
    public void Save()
    {
        if (File.Length == 0) throw new InvalidOperationException("The project has no file yet.");
        var lines = new StringBuilder();
        void Line(string key, string value) => lines.Append(key).Append('=').Append(TextLines.Clean(value)).Append("\r\n");
        Line("TITLE", Name);
        Line("ID", Id);
        Line("DIR", Folder);
        Line("ELForISO", Source);
        Line("TYPE", Kind == PsxProjectKind.Homebrew ? "APP" : "GAME");
        Line("SIGNED", IsPrepared ? "TRUE" : "FALSE");
        Line("GAMETYPE", Kind == PsxProjectKind.Ps1Game ? "PS1" : "PS2");
        for (int i = 0; i < MoreDiscs.Count && Kind == PsxProjectKind.Ps1Game; i++) Line($"IMAGE{i + 1}", MoreDiscs[i]);
        if (Partition.Length > 0) Line("PARTITION", Partition);
        if (Kind == PsxProjectKind.Ps2Game && Flags != 0) Line("FLAGS", HdlOptions.FlagsText(Flags));
        if (Kind == PsxProjectKind.Ps2Game && Dma != HdlOptions.DefaultDma) Line("DMA", Dma);
        OutputFile.WriteAllText(File, lines.ToString());
    }

    /// <summary>SLUS_209.46, slus-20946 and "SLUS 20946" become SLUS-20946. Empty when the text is no title ID.</summary>
    public static string ToTitleId(string text)
    {
        var match = TitleIdPattern().Match(text.Trim());
        return match.Success ? $"{match.Groups[1].Value.ToUpperInvariant()}-{match.Groups[2].Value}{match.Groups[3].Value}" : "";
    }

    /// <summary>SLUS-20946 becomes SLUS_209.46, the name of the start file. Empty when the text is no title ID.</summary>
    public static string ToStartFile(string text) => ToTitleId(text) is { Length: 10 } id ? $"{id[..4]}_{id[5..8]}.{id[8..]}" : "";

    /// <summary>Region letter of info.sys for a title ID.</summary>
    public static string RegionOf(string titleId) => titleId.Length < 3 ? "" : titleId[2] switch
    {
        // The third letter is the region in all Sony ids: SLES, SCES, SLUS, SCUS, SLPS, SLPM, SCPS, SCAJ, SLKA ...
        'E' => "E",
        'U' => "U",
        'P' or 'A' or 'K' or 'C' => "J",
        _ => "",
    };

    [GeneratedRegex(@"^([A-Za-z]{4})[-_ ]?(\d{3})\.?(\d{2})$")]
    private static partial Regex TitleIdPattern();
}
