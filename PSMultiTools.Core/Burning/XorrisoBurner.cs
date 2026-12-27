using System.Globalization;
using System.Text.RegularExpressions;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.External;

namespace PSMultiTools.Core.Burning;

/// <summary>Starts a program of the system. Tests replace it.</summary>
internal delegate Task<ToolRun> RunProgram(string name, IReadOnlyList<string> arguments, Operation operation, ToolRunOptions options);

/// <summary>Burns on Linux and FreeBSD with the program xorriso.</summary>
public sealed partial class XorrisoBurner : IDiscBurner
{
    private const string BlockDevices = "/sys/block";
    private readonly RunProgram run;

    public XorrisoBurner() : this(RunInstalledAsync) { }

    internal XorrisoBurner(RunProgram run) => this.run = run;

    /// <summary>On Linux the drives sr0, sr1, ... are in the device tree, so they are found even without xorriso.</summary>
    public async Task<IReadOnlyList<DiscDrive>> ListDrivesAsync(CancellationToken token)
    {
        if (Directory.Exists(BlockDevices)) return await Task.Run(() => ListBlockDevices(BlockDevices), token).ConfigureAwait(false);
        return ParseDrives((await run("xorriso", ["-devices"], new Operation(token: token), GentleStop.Options(log: false)).ConfigureAwait(false)).Output);
    }

    public async Task<DiscMedia> ReadMediaAsync(DiscDrive drive, CancellationToken token)
    {
        // Closed discs and empty drives count as problems, but the table is still wanted.
        var result = await run("xorriso", ["-abort_on", "NEVER", "-outdev", drive.Id, "-toc", "-list_speeds"], new Operation(token: token), GentleStop.Options(log: false)).ConfigureAwait(false);
        return ParseMedia(result.Output) ?? throw new UserException(Sentences(T($"xorriso cannot use the drive {drive.Id}."), Reason(result.Errors)));
    }

    public async Task BurnAsync(DiscDrive drive, DiscMedia media, BurnJob job, Operation operation)
    {
        operation.Begin(T("Preparing the drive"));
        // Writing takes about as long as reading the disc again.
        var writing = job.Verify ? operation.Part(0, 0.5) : operation;
        var result = await run("xorriso", BurnArguments(drive, media, job), writing, GentleStop.Options(log: true, line => ShowProgress(line, writing))).ConfigureAwait(false);
        if (!result.Succeeded) throw new UserException(Sentences(T($"The disc was not burned."), Reason(result.Errors)));
        if (!job.Verify) return;
        await CompareAsync(drive, job.Image, operation.Part(0.5, 1)).ConfigureAwait(false);
        try { if (job.Eject) await EjectAsync(drive, operation.Token).ConfigureAwait(false); }
        // The disc is complete, also when it stays in the drive.
        catch (UserException ex) { operation.Log(ex.Message); }
    }

    public async Task EraseAsync(DiscDrive drive, bool complete, Operation operation)
    {
        operation.Begin(T("Erasing the disc"));
        var result = await run("xorriso", ["-outdev", drive.Id, "-blank", complete ? "all" : "fast"], operation, GentleStop.Options(log: true)).ConfigureAwait(false);
        if (!result.Succeeded) throw new UserException(Sentences(T($"The disc was not erased."), Reason(result.Errors)));
    }

    public async Task EjectAsync(DiscDrive drive, CancellationToken token)
    {
        var result = await run("xorriso", ["-outdev", drive.Id, "-eject", "out"], new Operation(token: token), GentleStop.Options(log: false)).ConfigureAwait(false);
        if (!result.Succeeded) throw new UserException(Sentences(T($"The drive does not open."), Reason(result.Errors)));
    }

    /// <summary>
    /// Lets xorriso read the disc and compares its output with the image. The device file is not used, because Linux keeps the old size of
    /// the disc until the drive was opened and closed.
    /// </summary>
    private async Task CompareAsync(DiscDrive drive, string image, Operation operation)
    {
        long sectors = ByteSize.OfFile(image) / MediaTypes.SectorSize;
        string[] arguments = ["-outdev", drive.Id, "-check_media", "use=outdev", "min_lba=0", string.Create(CultureInfo.InvariantCulture, $"max_lba={sectors - 1}"), "data_to=-", "--"];
        var options = GentleStop.Options(log: false, onLine: null, readOutput: disc => Task.Run(() =>
        {
            using var file = new FileStream(image, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 16, FileOptions.SequentialScan);
            DiscBurner.Compare(disc, file, operation);
        }));
        var result = await run("xorriso", arguments, operation, options).ConfigureAwait(false);
        if (!result.Succeeded) throw new UserException(Sentences(T($"The disc was burned, but reading it again found errors."), Reason(result.Errors)));
    }

    /// <summary>Every option is an own argument, so file names need no quotes.</summary>
    internal static IReadOnlyList<string> BurnArguments(DiscDrive drive, DiscMedia media, BurnJob job)
    {
        var arguments = new List<string> { "-as", "cdrecord", "-v", $"dev={drive.Id}" };
        if (job.Speed.Value.Length > 0) arguments.Add($"speed={job.Speed.Value}");
        // Also formats new BD-RE and DVD-RAM discs.
        if (media.IsRewritable) arguments.Add("blank=as_needed");
        // By default 300 KB of zeros follow the image, then an image of exactly the size of the disc does not fit. Only CDs need them.
        if (!MediaTypes.IsCd(media.Type)) arguments.Add("padsize=0");
        // Without this option the disc is closed.
        if (!job.Close) arguments.Add("-multi");
        // The disc stays in the drive when it is read again.
        if (job is { Eject: true, Verify: false }) arguments.Add("-eject");
        arguments.Add(Path.GetFullPath(job.Image));
        return arguments;
    }

    internal static IReadOnlyList<DiscDrive> ListBlockDevices(string folder)
    {
        return [.. Directory.EnumerateFileSystemEntries(folder, "sr*").Select(Path.GetFileName).OfType<string>().Order(StringComparer.Ordinal)
            .Select(name => new DiscDrive($"/dev/{name}", $"/dev/{name}  {Value(name, "vendor")} {Value(name, "model")}".TrimEnd()))];

        string Value(string name, string key)
        {
            string file = Path.Combine(folder, name, "device", key);
            try { return File.Exists(file) ? File.ReadAllText(file).Trim() : ""; }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { return ""; }
        }
    }

    /// <summary>Reads the answer to "-devices": 0  -dev '/dev/cd0' rwrw-- :  'HL-DT-ST' 'BD-RE BU40N'</summary>
    internal static IReadOnlyList<DiscDrive> ParseDrives(string output)
        => [.. DeviceLine().Matches(output).Select(m => new DiscDrive(m.Groups[1].Value, $"{m.Groups[1].Value}  {m.Groups[2].Value.Trim()} {m.Groups[3].Value.Trim()}".TrimEnd()))];

    /// <summary>Reads the answer to "-toc -list_speeds". Null when the drive could not be used.</summary>
    internal static DiscMedia? ParseMedia(string output)
    {
        string status = Field(output, "Media status"), current = Field(output, "Media current");
        if (current.Length == 0) return null;
        if (status.Contains("not present", StringComparison.Ordinal)) return DiscMedia.None;
        if (current.Contains("not recognizable", StringComparison.Ordinal)) return new DiscMedia { IsPresent = true, Problem = T("The drive does not recognize this disc.") };

        // "DVD-R/DL sequential recording , sequential": only the first word is the type.
        string type = current.Split(' ', ',')[0].Replace("/", " ", StringComparison.Ordinal);
        bool isBlank = status.Contains("is blank", StringComparison.Ordinal), isRewritable = MediaTypes.IsRewritable(type);
        long free = 0, capacity = 0;
        if (Blocks().Match(output) is { Success: true } blocks) (free, capacity) = (Number(blocks.Groups[1].Value) * MediaTypes.SectorSize, Number(blocks.Groups[2].Value) * MediaTypes.SectorSize);
        if (free == 0 && Free().Match(output) is { Success: true } summary) free = (long)(double.Parse(summary.Groups[1].Value, CultureInfo.InvariantCulture) * Unit(summary.Groups[2].Value));
        return new DiscMedia
        {
            IsPresent = true, Type = type, IsBlank = isBlank, IsRewritable = isRewritable, Capacity = capacity, Free = free,
            Speeds = [.. Speeds().Matches(output).Select(m => (Rate: Number(m.Groups[1].Value), Factor: double.Parse(m.Groups[2].Value, CultureInfo.InvariantCulture))).DistinctBy(s => s.Rate).OrderByDescending(s => s.Rate)
                .Select(s => MediaTypes.Speed(type, s.Factor, string.Create(CultureInfo.InvariantCulture, $"{s.Rate}k")))],
            Problem = status.Contains("unsuitable", StringComparison.Ordinal) ? T("This disc cannot be written. It was formatted by another program.")
                : status.Contains("is closed", StringComparison.Ordinal) && !isRewritable ? T($"This {type} disc is closed and cannot be written.") : null,
        };
    }

    /// <summary>"  12 of  350 MB written (fifo 100%) [buf  99%]   4.1x."</summary>
    internal static void ShowProgress(string line, Operation operation)
    {
        if (operation.Token.IsCancellationRequested) return;
        if (Written().Match(line) is { Success: true } match) operation.Report(Number(match.Groups[1].Value), Number(match.Groups[2].Value), T("Writing"));
        else if (line.Contains("Closing track", StringComparison.Ordinal)) operation.Begin(T("Closing the disc"));
        else if (line.Contains("Formatting", StringComparison.Ordinal)) operation.Begin(T("Formatting the disc"));
        else if (line.Contains("Blanking", StringComparison.Ordinal)) operation.Begin(T("Erasing the disc"));
    }

    /// <summary>The first message that names a problem, later ones are only consequences: "libburn : SORRY : Cannot open busy device '/dev/sr0'".</summary>
    internal static string Reason(string errors)
    {
        if (errors.Contains("Permission denied", StringComparison.OrdinalIgnoreCase)) return T($"You do not have permission to use the drive. Add your user to the group {(FreeBsd.IsHost ? "operator" : AnyOf(["cdrom", "optical"]))} and sign in again.");
        if (errors.Contains("busy", StringComparison.OrdinalIgnoreCase)) return T("The disc is mounted or another program is using the drive. Unmount it and try again.");
        return Problem().Match(errors) is { Success: true } problem ? problem.Groups[1].Value.Trim() : "";
    }

    private static Task<ToolRun> RunInstalledAsync(string name, IReadOnlyList<string> arguments, Operation operation, ToolRunOptions options)
        => (ExternalTool.OnSystem(name) ?? throw new UserException(T("The program xorriso is missing. Install the package xorriso (libisoburn on Arch Linux)."))).RunAsync(arguments, operation, options);

    private static string Field(string output, string name)
        => output.Split('\n').FirstOrDefault(l => l.StartsWith(name, StringComparison.Ordinal)) is { } line && line.IndexOf(':') is > 0 and var colon ? line[(colon + 1)..].Trim() : "";

    private static long Number(string text) => long.Parse(text, CultureInfo.InvariantCulture);

    private static double Unit(string letter) => letter switch { "k" => 1 << 10, "m" => 1 << 20, "g" => 1 << 30, "t" => 1L << 40, _ => 1 };

    [GeneratedRegex(@"^\d+\s+-dev '([^']+)'[^:\n]*:\s+'([^']*)' '([^']*)'", RegexOptions.Multiline)]
    private static partial Regex DeviceLine();

    [GeneratedRegex(@"^Media blocks *:.*?(\d+) (?:writable|unused) , (\d+) overall", RegexOptions.Multiline)]
    private static partial Regex Blocks();

    [GeneratedRegex(@"^Media summary:.*, *(\d+(?:\.\d+)?)([kmgt]?) free", RegexOptions.Multiline)]
    private static partial Regex Free();

    [GeneratedRegex(@"^Write speed  : *(\d+)k *, *(\d+(?:\.\d+)?)x", RegexOptions.Multiline)]
    private static partial Regex Speeds();

    [GeneratedRegex(@"(\d+)\s+of\s+(\d+)\s+MB written")]
    private static partial Regex Written();

    [GeneratedRegex(@"^\w+ : (?:SORRY|FAILURE|FATAL|ABORT) : (.+)$", RegexOptions.Multiline)]
    private static partial Regex Problem();
}
