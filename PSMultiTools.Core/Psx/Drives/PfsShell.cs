using System.Diagnostics;
using System.Globalization;
using System.Text;
using System.Text.RegularExpressions;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.External;

namespace PSMultiTools.Core.Psx.Drives;

/// <summary>The commands of pfsshell that the program uses. "initialize", which formats a whole drive, is missing on purpose.</summary>
public enum ShellVerb
{
    MakePartition,
    RemovePartition,
    Mount,
    Unmount,
    MakeFolder,
    RemoveFolder,

    /// <summary>
    /// Changes the folder inside of the partition, always with the full path. Commands that write use paths from the start folder instead,
    /// because pfsshell goes on after an error and would then work in the wrong folder.
    /// </summary>
    ChangeFolder,

    /// <summary>Changes the folder on the computer.</summary>
    LocalFolder,
    Put,
    Get,
    Remove,
    Rename,

    /// <summary>Prints the current folder and its content.</summary>
    List,
}

/// <summary>One command with its arguments.</summary>
public sealed record ShellStep(ShellVerb Verb, IReadOnlyList<string> Arguments)
{
    /// <summary>Size of the file for the progress of a transfer.</summary>
    public long Size { get; init; }

    /// <summary>An error of this step does not matter, for example when a folder exists already.</summary>
    public bool MayFail { get; init; }

    /// <summary>Text for the progress bar.</summary>
    public string? Status { get; init; }

    public static ShellStep MakePartition(string name, int sizeInMb) => new(ShellVerb.MakePartition, [name, string.Create(CultureInfo.InvariantCulture, $"{sizeInMb}M"), "PFS"]) { Status = T($"Creating the partition {name}") };
    public static ShellStep RemovePartition(string name) => new(ShellVerb.RemovePartition, [name]) { Status = T($"Deleting the partition {name}") };
    public static ShellStep Mount(string name) => new(ShellVerb.Mount, [name]) { Status = T($"Opening {name}") };
    public static ShellStep Unmount() => new(ShellVerb.Unmount, []) { Status = T("Finishing") };
    public static ShellStep MakeFolder(string path) => new(ShellVerb.MakeFolder, [path]);
    public static ShellStep ChangeFolder(string path) => new(ShellVerb.ChangeFolder, [path]);
    public static ShellStep LocalFolder(string path) => new(ShellVerb.LocalFolder, [path]);

    /// <param name="path">Path below the working folder on the computer. The file gets the same path in the partition.</param>
    public static ShellStep Put(string path, long size) => new(ShellVerb.Put, [path]) { Size = size, Status = T($"Copying {path[(path.LastIndexOf('/') + 1)..]}") };
    public static ShellStep Get(string name, long size) => new(ShellVerb.Get, [name]) { Size = size, Status = T($"Copying {name}") };
    public static ShellStep Remove(string path) => new(ShellVerb.Remove, [path]);
    public static ShellStep List() => new(ShellVerb.List, []);

    internal string ToCommand() => Verb switch
    {
        ShellVerb.MakePartition => Join("mkpart"),
        ShellVerb.RemovePartition => Join("rmpart"),
        ShellVerb.Mount => Join("mount"),
        ShellVerb.Unmount => "umount",
        ShellVerb.MakeFolder => Join("mkdir"),
        ShellVerb.RemoveFolder => Join("rmdir"),
        ShellVerb.ChangeFolder => Join("cd"),
        ShellVerb.LocalFolder => Join("lcd"),
        ShellVerb.Put => Join("put"),
        ShellVerb.Get => Join("get"),
        ShellVerb.Remove => Join("rm"),
        ShellVerb.Rename => Join("rename"),
        // The path in front of the list tells later which folder it belongs to.
        ShellVerb.List => "pwd\nls -l",
        _ => throw new InvalidOperationException($"{Verb} is not a command of pfsshell."),
    };

    private string Join(string command) => string.Join(' ', Arguments.Select(Quote).Prepend(command));

    /// <summary>pfsshell splits its input at spaces and knows both kinds of quotation marks, but no escape signs.</summary>
    internal static string Quote(string argument)
    {
        if (argument.Length == 0 || argument.Any(char.IsControl)) throw new UserException(T("pfsshell cannot use an empty name or a name with control characters."));
        if (!argument.Any(c => c is ' ' or '"' or '\'')) return argument;
        if (!argument.Contains('"')) return $"\"{argument}\"";
        return argument.Contains('\'') ? throw new UserException(T($"pfsshell cannot use the name {argument}: it contains both kinds of quotation marks.")) : $"'{argument}'";
    }
}

/// <summary>A file or folder inside of a partition.</summary>
public sealed record PfsEntry(string Name, bool IsFolder, long Size, DateTime? Modified);

/// <summary>Reads what pfsshell prints.</summary>
public static partial class PfsShellOutput
{
    /// <summary>Names are bytes for the console. This encoding keeps every byte.</summary>
    internal static Encoding Encoding => Encoding.Latin1;

    /// <summary>The lists of all "List" steps by folder.</summary>
    public static IReadOnlyDictionary<string, IReadOnlyList<PfsEntry>> ParseFolders(string output)
    {
        var folders = new Dictionary<string, IReadOnlyList<PfsEntry>>();
        List<PfsEntry>? current = null;
        foreach (string raw in output.Split('\n'))
        {
            string line = raw.TrimEnd('\r');
            if (line.StartsWith('/')) { folders[line] = current = []; continue; }
            var match = EntryLine().Match(line);
            if (current is null || !match.Success) continue;
            bool isFolder = match.Groups["kind"].Value == "d";
            string name = match.Groups["name"].Value;
            // Folders and links have a sign at the end that is not part of the name.
            if (isFolder || match.Groups["kind"].Value == "l") name = name[..^1];
            if (name is "." or "..") continue;
            current.Add(new PfsEntry(name, isFolder, long.Parse(match.Groups["size"].Value, CultureInfo.InvariantCulture),
                DateTime.TryParseExact(match.Groups["time"].Value, "yyyy-MM-dd HH:mm", CultureInfo.InvariantCulture, DateTimeStyles.None, out var time) ? time : null));
        }
        return folders;
    }

    /// <summary>
    /// Assigns the error output to the commands. pfsshell prints a prompt without line end before it reads a command, and the errors of
    /// this command follow. Null means that the command was not reached.
    /// </summary>
    /// <param name="prompts">All prompts that can appear.</param>
    internal static string?[] SplitErrors(string errors, int commands, IEnumerable<string> prompts)
    {
        string text = errors.Replace("\r", "", StringComparison.Ordinal);
        const string BannerEnd = "for a list of commands.\n\n";
        int at = text.IndexOf(BannerEnd, StringComparison.Ordinal) is >= 0 and var banner ? banner + BannerEnd.Length : 0;
        string[] known = [.. prompts.Distinct().OrderByDescending(p => p.Length)];
        string?[] result = new string?[commands];
        for (int command = -1; at < text.Length;)
        {
            if (Array.Find(known, p => string.CompareOrdinal(text, at, p, 0, p.Length) == 0) is { } prompt)
            {
                at += prompt.Length;
                if (++command < commands) result[command] = "";
                continue;
            }
            int end = text.IndexOf('\n', at) is >= 0 and var found ? found : text.Length;
            if (command >= 0 && command < commands) result[command] += text[at..end] + "\n";
            at = end + 1;
        }
        return result;
    }

    /// <summary>Text of an error for people, or null when the command worked. Every failed command prints "(!)".</summary>
    internal static string? DescribeError(string errors)
    {
        if (!errors.Contains("(!)", StringComparison.Ordinal)) return null;
        var lines = errors.Split('\n').Select(l => l.Trim()).Where(l => l.Length > 0).ToList();
        var texts = lines.Where(l => !l.StartsWith("(!) Exit code", StringComparison.Ordinal)).Select(l => l.Replace("(!) ", "", StringComparison.Ordinal)).ToList();
        if (texts.Count > 0) return string.Join(" ", texts);
        // Without a text only the number of the system error is left, always about a file on the computer.
        var number = SystemError().Match(errors);
        return !number.Success ? "" : number.Groups[1].Value switch { "2" => T("A file on the computer does not exist."), "13" => T("A file on the computer cannot be opened."), "28" => T("The drive of the computer is full."), _ => T($"System error {number.Groups[1].Value}.") };
    }

    [GeneratedRegex(@"^(?<kind>[dl\-?])[rwx\-]{9}\s+(?<size>\d+)\s\s(?<time>\d{4}-\d{2}-\d{2} \d{2}:\d{2})\s\s(?<name>.+)$")]
    private static partial Regex EntryLine();

    [GeneratedRegex(@"errno (\d+)")]
    private static partial Regex SystemError();
}

/// <summary>
/// Runs pfsshell with a list of commands. The program for Windows shows its messages only at its end, so all commands are sent at once
/// and the errors are assigned to them afterwards.
/// </summary>
internal static class PfsShell
{
    /// <summary>pfsshell never ends when a partition is full. Without a written byte for this time it is stopped.</summary>
    internal static TimeSpan StallLimit { get; set; } = TimeSpan.FromSeconds(90);

    /// <returns>What the program printed.</returns>
    public static async Task<string> RunAsync(string device, IReadOnlyList<ShellStep> steps, string folder, Operation operation)
    {
        operation.ThrowIfCancelled();
        var commands = steps.SelectMany(s => s.ToCommand().Split('\n').Select(c => (Step: s, Text: c))).ToList();
        foreach (var command in commands) operation.Log($"pfsshell: {command.Text}");
        string script = $"device {ShellStep.Quote(device)}\n{string.Concat(commands.Select(c => c.Text + "\n"))}exit\n";

        using var stop = new CancellationTokenSource();
        Process? process = null;
        var options = new ToolRunOptions { WorkingDirectory = folder, Encoding = PfsShellOutput.Encoding, Input = script, LogOutput = false, OnStarted = p => process = p };
        var running = ExternalTool.Bundled("pfsshell").RunAsync([], new Operation(token: stop.Token), options);
        bool stalled = await WatchAsync(running, () => process, steps, stop, operation).ConfigureAwait(false);
        ToolRun run;
        try { run = await running.ConfigureAwait(false); }
        catch (OperationCanceledException)
        {
            operation.ThrowIfCancelled();
            throw new UserException(stalled ? T("pfsshell no longer answered and was stopped. The partition may be full, or the connection was lost.") : T("pfsshell was stopped."));
        }

        if (run.ExitCode != 0) throw new UserException(Sentences(T($"The drive could not be opened."), run.Errors.Split('\n').FirstOrDefault(l => l.Trim().Length > 0)?.Trim()));
        string partition = steps.FirstOrDefault(s => s.Verb == ShellVerb.Mount)?.Arguments[0] ?? "";
        var prompts = steps.Where(s => s.Verb == ShellVerb.ChangeFolder).Select(s => s.Arguments[0]).Append("/").Select(p => $"{partition}:{p}# ").Concat(["> ", "# "]);
        var errors = PfsShellOutput.SplitErrors(run.Errors, commands.Count + 1, prompts);
        if (errors[0] is { } start && PfsShellOutput.DescribeError(start) is { } opening) throw new UserException(Sentences(T($"The drive could not be opened."), opening));
        for (int i = 0; i < commands.Count; i++)
        {
            var (step, text) = commands[i];
            if (errors[i + 1] is not { } output) throw new UserException(T($"pfsshell ended before \"{text}\"."));
            if (PfsShellOutput.DescribeError(output) is not { } problem) continue;
            operation.Log($"pfsshell: {text}: {problem}");
            if (step.MayFail) continue;
            if (step.Verb == ShellVerb.MakePartition && run.Output.Contains("already exists", StringComparison.Ordinal)) problem = T("There is already a partition with this name.");
            throw new UserException(Sentences(T($"pfsshell reports an error at \"{text}\"."), problem));
        }
        if (!ChangesTable(steps)) operation.ThrowIfCancelled();
        return run.Output;
    }

    /// <summary>"2 min 05 s left, 9.5 MB/s", as for other copies. Empty in the first seconds, when the values are not useful.</summary>
    internal static string Rate(TimeSpan elapsed, long done, long total)
    {
        if (elapsed.TotalSeconds < 2 || done <= 0 || done >= total) return "";
        double speed = done / elapsed.TotalSeconds;
        return ListOf([T($"{ByteSize.FormatTime(TimeSpan.FromSeconds((total - done) / speed))} left"), ByteSize.FormatSpeed(speed)]);
    }

    private static bool ChangesTable(IReadOnlyList<ShellStep> steps) => steps.Any(s => s.Verb is ShellVerb.MakePartition or ShellVerb.RemovePartition);

    /// <summary>
    /// Reports how much is written and stops the program when it hangs or when the user cancels. Changes of the partition table are never interrupted.
    /// </summary>
    /// <returns>True when the program did not answer any more.</returns>
    private static async Task<bool> WatchAsync(Task running, Func<Process?> process, IReadOnlyList<ShellStep> steps, CancellationTokenSource stop, Operation operation)
    {
        long total = steps.Sum(s => s.Size), last = 0;
        Stopwatch idle = Stopwatch.StartNew(), clock = Stopwatch.StartNew();
        while (await Task.WhenAny(running, Task.Delay(250, CancellationToken.None)).ConfigureAwait(false) != running)
        {
            if (operation.Token.IsCancellationRequested && !ChangesTable(steps)) { await stop.CancelAsync().ConfigureAwait(false); return false; }
            long? written = process() is { } p ? ProcessControl.BytesWritten(p) : null;
            if (written is null || written != last) { last = written ?? 0; idle.Restart(); }
            else if (idle.Elapsed > StallLimit) { await stop.CancelAsync().ConfigureAwait(false); return true; }
            if (written is null || total == 0 || operation.Token.IsCancellationRequested) continue;
            // The files are written one after the other, so the amount tells which one it is.
            long before = 0;
            var current = steps.FirstOrDefault(s => s.Size > 0 && (before += s.Size) > last) ?? steps.Last(s => s.Size > 0);
            try { operation.Report(Math.Min(last, total), total, ListOf([current.Status, Rate(clock.Elapsed, last, total)])); }
            catch (OperationCanceledException) { /* Handled in the next round. */ }
        }
        return false;
    }
}
