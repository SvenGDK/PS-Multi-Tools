using System.Globalization;
using System.Text.RegularExpressions;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.External;

namespace PSMultiTools.Core.MemoryCards;

/// <summary>A memory card in the PS3 memory card adaptor (CECHZM1). ps3mca-tool does the work.</summary>
public sealed partial class AdaptorCard : IMemoryCard
{
    private const int MissingLibrary = unchecked((int)0xC0000135);
    private const int MissingLibraryUnix = 127;
    private static ExternalTool Tool => ExternalTool.Bundled("ps3mca-tool");

    public string Name => T("PS3 memory card adaptor");

    public async Task<CardInfo> ReadInfoAsync(Operation operation)
    {
        operation.Begin(T("Reading the memory card"));
        var lines = await RunAsync(operation, "-i");
        long? free = null;
        // These words are the output of ps3mca-tool, so they are never translated. A card without format has no free space. Everything else about it is known.
        try { free = Number(await RunAsync(operation, "-f"), "Available space") * 1024L; }
        catch (UserException ex) when (ex.Message == NotFormatted) { operation.Log(NotFormatted); }
        var erased = lines.Select(l => EraseLine().Match(l)).FirstOrDefault(m => m.Success);
        return new CardInfo
        {
            Size = Number(lines, "MC size") << 20,
            Free = free,
            PageSize = Number(lines, "Page size"),
            PagesPerBlock = Number(lines, "Block size"),
            // These two lines are missing when the card does not support it.
            HasEcc = lines.Any(l => l.Contains("support ECC", StringComparison.Ordinal)),
            HasBadBlockManagement = lines.Any(l => l.Contains("bad blocks management", StringComparison.Ordinal)),
            EraseByte = erased is null ? null : byte.Parse(erased.Groups[1].Value, NumberStyles.HexNumber, CultureInfo.InvariantCulture),
        };
    }

    public async Task<IReadOnlyList<CardEntry>> ListAsync(string folder, Operation operation)
    {
        operation.Begin(T("Reading the folder"));
        return ParseList(await RunAsync(operation, "-ls", ToCard(folder)), CardPath.Clean(folder));
    }

    public async Task ExtractAsync(CardEntry entry, string target, Operation operation)
    {
        target = Path.GetFullPath(target);
        Folders.Create(Path.GetDirectoryName(target)!);
        string temporary = target + ".part";
        try
        {
            await RunAsync(operation, "-x", ToCard(entry.Path), temporary);
            if (!File.Exists(temporary)) throw new UserException(T($"{entry.Name} could not be read from the memory card."));
            File.Move(temporary, target, overwrite: true);
            if (entry.Modified is { } time) File.SetLastWriteTimeUtc(target, DateTime.SpecifyKind(time, DateTimeKind.Utc));
        }
        finally { File.Delete(temporary); }
    }

    public async Task AddAsync(IReadOnlyList<string> files, string folder, Operation operation)
    {
        for (int i = 0; i < files.Count; i++)
        {
            operation.Report(i, files.Count, T($"Adding {Path.GetFileName(files[i])}"));
            await AddAsync(files[i], CardPath.Join(CardPath.Clean(folder), Path.GetFileName(files[i])), operation);
        }
    }

    /// <summary>Copies one file under its own name on the card.</summary>
    public async Task AddAsync(string file, string path, Operation operation)
    {
        CardPath.CheckName(CardPath.Split(path).Name);
        if (ByteSize.OfFile(file) == 0) throw new UserException(T($"{Path.GetFileName(file)} is empty. Empty files cannot be stored through the adaptor."));
        await RunAsync(operation, "-in", Path.GetFullPath(file), ToCard(path));
    }

    public Task CreateFolderAsync(string path, Operation operation)
    {
        CardPath.CheckName(CardPath.Split(path).Name);
        return RunAsync(operation, "-mkdir", ToCard(path));
    }

    public async Task DeleteAsync(CardEntry entry, Operation operation)
    {
        if (!entry.IsFolder) { await RunAsync(operation, "-rm", ToCard(entry.Path)); return; }
        // The tool deletes only empty folders.
        foreach (var child in await ListAsync(entry.Path, operation)) await DeleteAsync(child, operation);
        await RunAsync(operation, "-rmdir", ToCard(entry.Path));
    }

    public async Task FormatAsync(Operation operation)
    {
        operation.Begin(T("Formatting the memory card"));
        var lines = await RunAsync(operation, "--mc-format");
        if (!lines.Any(l => l.Contains("succesfully formated", StringComparison.Ordinal))) throw new UserException(T("The memory card could not be formatted."));
    }

    public async Task SaveImageAsync(string target, Operation operation)
    {
        operation.Begin(T("Saving the memory card. This takes several minutes."));
        target = Path.GetFullPath(target);
        string temporary = target + ".part";
        try
        {
            // The tool writes the pages without error correction data.
            await RunAsync(operation, "-img", temporary);
            if (CardImage.WantsEcc(target) == true) CardImage.Open(temporary).Convert(withEcc: true).Save(target);
            else File.Move(temporary, target, overwrite: true);
        }
        finally { File.Delete(temporary); }
    }

    /// <summary>Signs a program for the card in the adaptor. The console starts it only from this card.</summary>
    internal Task SignAsync(string source, string target, Operation operation) => RunAsync(operation, "-k", source, target);

    /// <summary>Stores a second name for a file without using space. The tool never reports an error here, so check the folder afterwards.</summary>
    internal Task LinkAsync(string path, string link, Operation operation) => RunAsync(operation, "-cl", ToCard(path), ToCard(link));

    private static string NotFormatted => T("The memory card is not formatted.");

    private static string ToCard(string path) => "/" + CardPath.Clean(path);

    private static async Task<IReadOnlyList<string>> RunAsync(Operation operation, params string[] arguments)
    {
        if (!AdaptorDriver.HasLibrary) throw new UserException(T("The driver of the memory card adaptor is not installed. Install it first, then read the card again."));
        var run = await Tool.RunAsync(arguments, operation, new ToolRunOptions { ExplainStartProblems = false }).ConfigureAwait(false);
        var lines = (run.Output + run.Errors).Split('\n', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries).ToList();
        if (Explain(run.ExitCode, lines) is { } problem) throw new UserException(problem);
        return lines;
    }

    /// <summary>Text for the user when a run of the tool failed, or null.</summary>
    internal static string? Explain(int exitCode, IReadOnlyList<string> lines)
    {
        string? error = lines.FirstOrDefault(l => l.Contains("Error:", StringComparison.OrdinalIgnoreCase));
        if (error is null && exitCode == 0) return null;
        bool Has(string text) => lines.Any(l => l.Contains(text, StringComparison.Ordinal));
        if (exitCode is MissingLibrary or MissingLibraryUnix || Has("shared librar") || Has("Library not loaded")) return LibraryHint();
        if (error is null) return Sentences(T($"ps3mca-tool stopped with error {exitCode}."), (lines.Count > 1 ? lines[^1] : ""));
        if (error.Contains("attach USB device", StringComparison.Ordinal)) return Sentences(T($"The memory card adaptor was not found. Connect it to a USB port."), DeviceHint());
        if (error.Contains("no PS2 Memory Card detected", StringComparison.Ordinal)) return T("There is no PS2 memory card in the adaptor, or the card is not an original MagicGate card.");
        if (error.Contains("not formatted", StringComparison.Ordinal)) return NotFormatted;
        if (WrongPath().Match(error) is { Success: true } path) return path.Groups[2].Value == "not found" ? T($"{path.Groups[1].Value} is not on the memory card.") : T($"{path.Groups[1].Value} is not a folder.");
        string text = error[(error.IndexOf("Error:", StringComparison.OrdinalIgnoreCase) + 6)..].Trim();
        string? reason = ErrorNumber().Match(text) is { Success: true } match ? Reason(int.Parse(match.Groups[1].Value, CultureInfo.InvariantCulture)) : null;
        return reason ?? T($"ps3mca-tool reports: {text}");
    }

    private static string LibraryHint()
    {
        if (FreeBsd.IsHost) return T("The memory card adaptor cannot be used on FreeBSD, because its Linux layer has no access to USB devices.");
        if (OperatingSystem.IsWindows()) return T("The file libusb0.dll is missing. Install the driver of the memory card adaptor.");
        if (OperatingSystem.IsMacOS()) return T("The library libusb 0.1 is missing. Install it with \"brew install libusb-compat\".");
        return T("The library libusb 0.1 is missing. Install the package libusb-0.1-4 (Debian, Ubuntu), libusb-compat (Arch) or libusb-compat-0.1 (Fedora).");
    }

    private static string DeviceHint()
        => OperatingSystem.IsWindows() ? T("Its driver has to be installed before the first use.") : OperatingSystem.IsLinux() ? T("It also needs a udev rule. See the hint on this page.") : "";

    internal static List<CardEntry> ParseList(IEnumerable<string> lines, string folder)
    {
        var entries = new List<CardEntry>();
        foreach (var match in lines.Select(l => ListLine().Match(l)).Where(m => m.Success))
        {
            string name = match.Groups[1].Value.Trim();
            if (name is "." or ".." or "") continue;
            DateTime? time = DateTime.TryParseExact(match.Groups[3].Value, "MM/dd/yyyy-HH:mm:ss", CultureInfo.InvariantCulture, DateTimeStyles.None, out var parsed) ? parsed : null;
            entries.Add(new CardEntry(CardPath.Join(folder, name), match.Groups[2].Value == "dir", null, time));
        }
        return entries;
    }

    private static string? Reason(int number) => number switch
    {
        -2 => NotFormatted,
        -3 => T("The memory card is full."),
        -4 => T("The file or folder is not on the memory card."),
        -5 => T("Access denied. The entry on the memory card is protected."),
        -6 => T("The folder on the memory card is not empty."),
        -47 or -48 => T("Reading or writing the memory card failed. Try again or use another card."),
        -90 => T("The MagicGate check failed. Only original cards work."),
        -1000 => T("The file could not be opened."),
        -1001 or -1003 => T("The file could not be read completely, or it is empty."),
        -1004 => T("The file could not be written completely. The card may be full."),
        _ => null,
    };

    private static int Number(IReadOnlyList<string> lines, string label)
    {
        string line = lines.FirstOrDefault(l => l.StartsWith(label, StringComparison.Ordinal)) ?? "";
        if (FirstNumber().Match(line) is { Success: true } match) return int.Parse(match.Value, CultureInfo.InvariantCulture);
        throw new UserException(T($"ps3mca-tool did not report the value \"{label}\". Read the card again."));
    }

    [GeneratedRegex(@"^(.+?)\s*\|\s*<(file|dir)>\s*\|\s*(\d\d/\d\d/\d{4}-\d\d:\d\d:\d\d)\s*$")]
    private static partial Regex ListLine();

    [GeneratedRegex(@"erase byte:\s*0x([0-9A-Fa-f]{2})")]
    private static partial Regex EraseLine();

    [GeneratedRegex(@"path '(.+)' (not found|is not a directory)")]
    private static partial Regex WrongPath();

    [GeneratedRegex(@"\((-\d+)\)\s*$")]
    private static partial Regex ErrorNumber();

    [GeneratedRegex(@"\d+")]
    private static partial Regex FirstNumber();
}
