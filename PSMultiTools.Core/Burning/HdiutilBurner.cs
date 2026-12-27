using System.Globalization;
using System.Text.RegularExpressions;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.External;

namespace PSMultiTools.Core.Burning;

/// <summary>Burns on macOS with hdiutil. The details of the disc come from drutil. Both are part of the system.</summary>
public sealed partial class HdiutilBurner : IDiscBurner
{
    private readonly RunProgram run;

    public HdiutilBurner() : this(RunInstalledAsync) { }

    internal HdiutilBurner(RunProgram run) => this.run = run;

    public async Task<IReadOnlyList<DiscDrive>> ListDrivesAsync(CancellationToken token)
        => ParseDrives((await run("hdiutil", ["burn", "-list"], new Operation(token: token), GentleStop.Options(log: false)).ConfigureAwait(false)).Output);

    public async Task<DiscMedia> ReadMediaAsync(DiscDrive drive, CancellationToken token)
    {
        var result = await RunDrutilAsync(drive, ["status"], token).ConfigureAwait(false);
        return ParseMedia(result.Output) ?? throw new UserException(Sentences(T($"The state of the drive cannot be read."), result.LastLine));
    }

    public Task BurnAsync(DiscDrive drive, DiscMedia media, BurnJob job, Operation operation) => RunHdiutilAsync(BurnArguments(drive, media, job), T("Preparing the drive"), T("The disc was not burned."), operation);

    public Task EraseAsync(DiscDrive drive, bool complete, Operation operation)
        => RunHdiutilAsync(["burn", "-puppetstrings", "-device", drive.Id, complete ? "-fullerase" : "-erase"], T("Erasing the disc"), T("The disc was not erased."), operation);

    public async Task EjectAsync(DiscDrive drive, CancellationToken token)
    {
        var result = await RunDrutilAsync(drive, ["tray", "eject"], token).ConfigureAwait(false);
        if (!result.Succeeded) throw new UserException(Sentences(T($"The drive does not open."), result.LastLine));
    }

    private async Task RunHdiutilAsync(IReadOnlyList<string> arguments, string firstStep, string error, Operation operation)
    {
        operation.Begin(firstStep);
        var progress = new HdiutilProgress(operation, firstStep);
        var result = await run("hdiutil", arguments, operation, GentleStop.Options(log: true, progress.Read)).ConfigureAwait(false);
        if (!result.Succeeded) throw new UserException(Sentences(error, result.LastLine));
    }

    /// <summary>drutil knows drives only by their number in its own list.</summary>
    private async Task<ToolRun> RunDrutilAsync(DiscDrive drive, IReadOnlyList<string> command, CancellationToken token)
    {
        var operation = new Operation(token: token);
        var list = await run("drutil", ["list"], operation, GentleStop.Options(log: false)).ConfigureAwait(false);
        return await run("drutil", ["-drive", NumberOf(drive, list.Output), .. command], operation, GentleStop.Options(log: false)).ConfigureAwait(false);
    }

    /// <summary>Two lines for each drive: its name, then its path in the device tree.</summary>
    internal static IReadOnlyList<DiscDrive> ParseDrives(string output)
    {
        string[] lines = [.. output.Split('\n').Select(l => l.Trim()).Where(l => l.Length > 0)];
        var drives = new List<DiscDrive>();
        for (int i = 1; i < lines.Length; i++)
            if (IsPath(lines[i]) && !IsPath(lines[i - 1])) drives.Add(new DiscDrive(lines[i], Spaces().Replace(lines[i - 1], " ")));
        return drives;

        static bool IsPath(string line) => line.Contains(":/", StringComparison.Ordinal) || line.StartsWith('/');
    }

    /// <summary>Finds a drive in "drutil list" by its name. " 1  HL-DT-ST BD-RE  WH16NS40 1.05 USB   Unsupported"</summary>
    internal static string NumberOf(DiscDrive drive, string list)
    {
        var numbers = DriveLine().Matches(list).Where(m => Spaces().Replace(m.Groups[2].Value, " ").StartsWith(drive.Name, StringComparison.OrdinalIgnoreCase)).Select(m => m.Groups[1].Value).ToList();
        // Two drives of the same model cannot be told apart. Showing the disc of the wrong one could cost its content.
        return numbers switch
        {
            [var number] => number,
            [] => throw new UserException(T($"The drive {drive.Name} was not found. Search for drives again.")),
            _ => throw new UserException(T($"Several drives have the name {drive.Name}. Disconnect all but one.")),
        };
    }

    internal static IReadOnlyList<string> BurnArguments(DiscDrive drive, DiscMedia media, BurnJob job)
    {
        var arguments = new List<string> { "burn", "-puppetstrings", "-device", drive.Id, job.Verify ? "-verifyburn" : "-noverifyburn", job.Eject ? "-eject" : "-noeject", job.Close && !media.IsRewritable ? "-forceclose" : "-noforceclose" };
        if (job.Speed.Value.Length > 0) arguments.AddRange(["-speed", job.Speed.Value]);
        // Erases the disc first, then burns the image.
        if (!media.IsBlank && media.IsRewritable) arguments.Add("-erase");
        arguments.Add(Path.GetFullPath(job.Image));
        return arguments;
    }

    /// <summary>Reads the answer of "drutil status". Null when it has another form.</summary>
    internal static DiscMedia? ParseMedia(string output)
    {
        if (Type().Match(output) is not { Success: true } match) return null;
        string type = match.Groups[1].Value.Trim();
        if (type.Contains("No Media", StringComparison.OrdinalIgnoreCase)) return DiscMedia.None;
        string writability = Writability().Match(output).Groups[1].Value.Trim();
        bool isRewritable = MediaTypes.IsRewritable(type);
        long free = Bytes(output, "Space Free"), used = Bytes(output, "Space Used");
        return new DiscMedia
        {
            IsPresent = true, Type = type, IsBlank = writability.Contains("blank", StringComparison.Ordinal), IsRewritable = isRewritable, Free = free, Capacity = Math.Max(Bytes(output, "Overwritable"), free + used),
            Speeds = [.. SpeedList().Match(output).Groups[1].Value.Split(',', StringSplitOptions.TrimEntries).Select(s => double.TryParse(s.TrimEnd('x'), NumberStyles.AllowDecimalPoint, CultureInfo.InvariantCulture, out double factor) ? factor : 0)
                .Where(f => f > 0).OrderDescending().Select(f => MediaTypes.Speed(type, f, f.ToString(CultureInfo.InvariantCulture)))],
            Problem = writability.Length == 0 && !isRewritable ? T($"This {type} disc is closed and cannot be written.") : null,
        };
    }

    private static long Bytes(string output, string name)
        => Regex.Match(output, $@"{name}:.*?blocks: *(\d+)") is { Success: true } match ? long.Parse(match.Groups[1].Value, CultureInfo.InvariantCulture) * MediaTypes.SectorSize : 0;

    private static Task<ToolRun> RunInstalledAsync(string name, IReadOnlyList<string> arguments, Operation operation, ToolRunOptions options)
        => (ExternalTool.OnSystem(name) ?? throw new UserException(T($"The macOS program {name} is missing."))).RunAsync(arguments, operation, options);

    [GeneratedRegex(@"^ *Type: *(\S.*?)(?: {2,}.*)?\r?$", RegexOptions.Multiline)]
    private static partial Regex Type();

    [GeneratedRegex(@"^ *Writability:(.*)$", RegexOptions.Multiline)]
    private static partial Regex Writability();

    [GeneratedRegex(@"^ *Write Speeds:(.*)$", RegexOptions.Multiline)]
    private static partial Regex SpeedList();

    [GeneratedRegex(@"^ *(\d+) +(\S.*)$", RegexOptions.Multiline)]
    private static partial Regex DriveLine();

    [GeneratedRegex(" +")]
    private static partial Regex Spaces();
}

/// <summary>Turns the output of "hdiutil burn -puppetstrings" into progress.</summary>
internal sealed partial class HdiutilProgress(Operation operation, string step)
{
    /// <summary>Words in the messages of hdiutil and the step they stand for.</summary>
    private static readonly (string Word, string Step)[] Steps =
        [("Preparing", Mark("Preparing the drive")), ("Opening", Mark("Preparing the drive")), ("Writing", Mark("Writing")), ("Closing", Mark("Closing the disc")), ("Finishing", Mark("Closing the disc")), ("Verifying", Mark("Checking the disc")), ("Erasing", Mark("Erasing the disc"))];

    private string step = step;

    /// <summary>"PERCENT:12.5", or -1 for work of unknown length. Other lines name the step.</summary>
    public void Read(string line)
    {
        if (operation.Token.IsCancellationRequested) return;
        if (Percent().Match(line) is { Success: true } match)
        {
            double percent = double.Parse(match.Groups[1].Value, CultureInfo.InvariantCulture);
            if (percent < 0) operation.Begin(step);
            else operation.Report((long)(percent * 100), 10_000, step);
        }
        else if (Steps.FirstOrDefault(s => line.Contains(s.Word, StringComparison.OrdinalIgnoreCase)) is { Step: { } found } && T(found) is var next && next != step) operation.Begin(step = next);
    }

    [GeneratedRegex(@"PERCENT: *(-?\d+(?:\.\d+)?)")]
    private static partial Regex Percent();
}
