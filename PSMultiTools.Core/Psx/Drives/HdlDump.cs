using System.Globalization;
using System.Text.RegularExpressions;
using PSMultiTools.Core.External;

namespace PSMultiTools.Core.Psx.Drives;

/// <summary>The commands of hdl_dump that the program uses. Others, such as those that format a drive, cannot be called.</summary>
public enum HdlCommand
{
    /// <summary>List of partitions.</summary>
    Toc,

    /// <summary>List of games.</summary>
    Games,
    InjectCd,
    InjectDvd,

    /// <summary>Compatibility modes and transfer mode of a game.</summary>
    Modify,

    /// <summary>Takes system.cnf, icon.sys, list.ico ... from the working folder.</summary>
    ModifyHeader,
}

/// <summary>A line of "toc".</summary>
public sealed record TocRow(int Type, long Start, int Parts, int SizeInMb, string Name);

/// <summary>A line of "hdl_toc".</summary>
public sealed record GameRow(bool IsDvd, long SizeInKb, int Flags, string Dma, string Startup, string Title);

/// <summary>Progress of a game installation.</summary>
public sealed record HdlProgress(int Percent, string Remaining, string Speed);

/// <summary>Reads what hdl_dump prints.</summary>
public static partial class HdlDump
{
    public static string NameOf(HdlCommand command) => command switch
    {
        HdlCommand.Toc => "toc",
        HdlCommand.Games => "hdl_toc",
        HdlCommand.InjectCd => "inject_cd",
        HdlCommand.InjectDvd => "inject_dvd",
        HdlCommand.Modify => "modify",
        HdlCommand.ModifyHeader => "modify_header",
        _ => throw new ArgumentOutOfRangeException(nameof(command)),
    };

    public static bool Writes(HdlCommand command) => command is not (HdlCommand.Toc or HdlCommand.Games);

    /// <summary>Partitions of "toc". Names can contain spaces.</summary>
    public static IReadOnlyList<TocRow> ParseToc(string output) => [.. output.Split('\n').Select(l => TocLine().Match(l.TrimEnd('\r'))).Where(m => m.Success).Select(m => new TocRow(
        int.Parse(m.Groups["type"].Value, NumberStyles.AllowHexSpecifier, CultureInfo.InvariantCulture),
        long.Parse(m.Groups["start"].Value, NumberStyles.AllowHexSpecifier, CultureInfo.InvariantCulture),
        int.Parse(m.Groups["parts"].Value, CultureInfo.InvariantCulture),
        int.Parse(m.Groups["size"].Value, CultureInfo.InvariantCulture),
        m.Groups["name"].Value))];

    /// <summary>Total, used and free space in MB. Drives with two tables have two lines, which are added up.</summary>
    public static (long Total, long Used, long Free) ParseSpace(string output)
    {
        long total = 0, used = 0, free = 0;
        foreach (Match match in SpaceLine().Matches(output))
        {
            total += long.Parse(match.Groups[1].Value, CultureInfo.InvariantCulture);
            used += long.Parse(match.Groups[2].Value, CultureInfo.InvariantCulture);
            free += long.Parse(match.Groups[3].Value, CultureInfo.InvariantCulture);
        }
        return (total, used, free);
    }

    /// <summary>
    /// Games of "hdl_toc". Depending on the version the column with the modes is empty, "0", "+1+2" or "1+2", so it is found by its
    /// place in front of the transfer mode.
    /// </summary>
    public static IReadOnlyList<GameRow> ParseGames(string output) => [.. output.Split('\n').Select(l => l.TrimEnd('\r')).Select(l => GameLine().Match(l) is { Success: true } match ? match : PlainGameLine().Match(l)).Where(m => m.Success).Select(m => new GameRow(
        m.Groups["type"].Value == "DVD",
        long.Parse(m.Groups["size"].Value, CultureInfo.InvariantCulture),
        HdlOptions.ParseFlags(m.Groups["flags"].Value) ?? 0,
        m.Groups["dma"].Value.Trim(),
        m.Groups["startup"].Value.Trim(),
        m.Groups["title"].Value))];

    /// <summary>"[==>   ]  42%, 3 min, 20 sec remaining, 12.34 MB/sec", or null for other lines.</summary>
    public static HdlProgress? ParseProgress(string line)
    {
        var match = ProgressLine().Match(line);
        return match.Success ? new HdlProgress(Math.Min(100, int.Parse(match.Groups["percent"].Value, CultureInfo.InvariantCulture)), match.Groups["left"].Value, match.Groups["speed"].Value) : null;
    }

    /// <summary>Text for the user when hdl_dump reports an error.</summary>
    public static string DescribeError(ToolRun run, HdlCommand command = HdlCommand.Toc)
    {
        string detail = run.LastLine;
        return run.ExitCode switch
        {
            // The same number stands for a missing partition and for a missing file on the disc.
            103 when command is HdlCommand.InjectCd or HdlCommand.InjectDvd => T("hdl_dump cannot find the file SYSTEM.CNF;1 on the disc image. The image is damaged or was built without version numbers in its file names."),
            1 => T($"The drive or a file could not be opened. {detail}"),
            2 => T("hdl_dump does not have enough memory."),
            101 => T("The drive has no PlayStation 2 partition table."),
            102 => T("The partition contains no game."),
            103 => T($"The partition does not exist. {detail}"),
            106 => T("There is not enough free space on the drive."),
            107 => T("The partition table of the drive is damaged. hdl_dump refuses to change it."),
            109 => T("The installation was interrupted."),
            110 => T("There is already a partition with this name. The game may already be installed."),
            111 => T("The disc image has no readable file system."),
            112 => T("The disc image is not from a PlayStation 2 game."),
            113 => T("SYSTEM.CNF on the disc image has an unknown format."),
            114 or 115 or 116 => T($"hdl_dump cannot use the disc image or the drive. {detail}"),
            117 or 127 or 128 => T($"The connection to the console was interrupted. {detail}"),
            120 or 121 => T($"A file is missing. {detail}"),
            122 => T("The drive is larger than 128 GB, but its partition table supports only 128 GB."),
            131 => T($"A file is too large. {detail}"),
            132 => T("The program is not wrapped correctly (invalid KELF header)."),
            133 => T("The disc image has several tracks. Convert it to one BIN file or to an ISO file first."),
            _ => T($"hdl_dump stopped with error {run.ExitCode}. {detail}"),
        };
    }

    [GeneratedRegex(@"^0x(?<type>[0-9a-f]{4}) (?<start>[0-9a-f]+)[.*][:*]\s+(?<parts>\d+)\s+(?<size>\d+)MB (?<name>.*)$")]
    private static partial Regex TocLine();

    [GeneratedRegex(@"Total slice size: (\d+)MB, used: (\d+)MB, available: (\d+)MB")]
    private static partial Regex SpaceLine();

    [GeneratedRegex(@"^(?<type>DVD|CD)\s+(?<size>\d+)KB(?<flags>[ +0-9]*?) (?<dma>\*[um]\d) (?<startup>\S+)\s+(?<title>.*)$")]
    private static partial Regex GameLine();

    /// <summary>A game with an unknown transfer mode has spaces in this column.</summary>
    [GeneratedRegex(@"^(?<type>DVD|CD)\s+(?<size>\d+)KB(?<flags>[ +0-9]*) {4}(?<dma>)(?<startup>[A-Za-z_]\S*)\s+(?<title>.*)$")]
    private static partial Regex PlainGameLine();

    [GeneratedRegex(@"(?<percent>\d{1,3})%(?:, (?<left>.+?) remaining, (?<speed>[\d.]+) MB/sec)?\s*$")]
    private static partial Regex ProgressLine();
}
