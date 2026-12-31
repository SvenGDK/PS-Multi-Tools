using PSMultiTools.Core.Common;
using PSMultiTools.Core.Discs;
using PSMultiTools.Dialogs;
using PSMultiTools.Services;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps1Ps2;

/// <summary>What <see cref="DiscConvertTool"/> does with the sheets.</summary>
public enum DiscConvertTask
{
    Export,
    Merge,
    Split,
    Toc,
}

/// <summary>Converts BIN/CUE dumps: tracks to ISO and WAV, all tracks into one BIN and back, TOC for the PS4.</summary>
public sealed class DiscConvertTool : FormTool
{
    private static readonly FileType Dumps = new(Mark("CUE sheets and BIN files"), "*.cue", "*.bin", "*.img");
    private readonly ChoiceField mode = new(T("Task"),
    [
        new Choice(T("Tracks to ISO and WAV"), DiscConvertTask.Export, T("Writes every track into its own file: data as ISO, sound as WAV.")),
        new Choice(T("Merge into one BIN"), DiscConvertTask.Merge, T("Joins disc images that have one BIN file per track and writes a new CUE sheet.")),
        new Choice(T("Split into tracks"), DiscConvertTask.Split, T("Writes one BIN file per track, named as in the Redump database.")),
        new Choice(T("Create TOC"), DiscConvertTask.Toc, T("Writes the TOC file that the PS1 emulator of the PS4 needs next to a BIN file.")),
    ]) { AsButtons = true };
    private readonly FileListField sheets = new(T("CUE sheets"), Dumps)
    {
        IsRequired = true, DialogKey = "disc.dumps", Help = T("BIN files are found automatically. A BIN file without a CUE sheet counts as one data track."),
    };
    private readonly CheckField onlySelected = new(T("Only the selected file")) { IsVisible = false };
    private readonly FolderField target = new(T("Output folder")) { DialogKey = "disc.converted", Help = T("Empty: next to the source.") };
    private readonly ChoiceField data = new(T("Data tracks"),
    [
        new Choice(T("ISO, 2048 bytes per sector"), DataTrackOutput.Iso, T("The result can be opened and mounted.")),
        new Choice(T("Raw, 2336 bytes per sector"), DataTrackOutput.Raw2336, T("As \"bchunk -p\" writes it. No program can mount this file. Only for tools that ask for it.")),
        new Choice(T("Leave out"), DataTrackOutput.None, T("Only the sound is written.")),
    ]);
    private readonly ChoiceField audio = new(T("Sound tracks"),
    [
        new Choice("WAV", AudioTrackOutput.Wave),
        new Choice(T("CDR, without header"), AudioTrackOutput.Cdr),
        new Choice(T("Leave out"), AudioTrackOutput.None),
    ]);
    private readonly FormSection options;
    private List<Job> jobs = [];

    public DiscConvertTool()
    {
        mode.Help = mode.Selected!.Help;
        data.Help = data.Selected!.Help;
        AddSection(null, mode, sheets, onlySelected, target);
        options = AddSection(T("Options"), data, audio);
        mode.Changed += _ => ShowFields();
        sheets.Changed += () => onlySelected.IsVisible = sheets.Files.Count > 1;
        ShowFields();
    }

    private sealed record Job(string Source, string Folder, string Name, bool KeepBoth);

    private DiscConvertTask Mode => mode.ValueAs<DiscConvertTask>();

    /// <summary>Opens the page for one file, for example from the library.</summary>
    public void Prepare(string file, DiscConvertTask wanted)
    {
        mode.Select(wanted);
        sheets.Files.Clear();
        sheets.Add([file]);
        onlySelected.IsVisible = false;
    }

    public override void UseFiles(IReadOnlyList<string> files)
    {
        // Files of a finished conversion make room for the new ones.
        if (Result is { IsError: false }) sheets.Files.Clear();
        sheets.Add(files);
    }

    protected override async Task<string?> ValidateAsync()
    {
        bool hasNoTracks = data.ValueAs<DataTrackOutput>() == DataTrackOutput.None && audio.ValueAs<AudioTrackOutput>() == AudioTrackOutput.None;
        if (Mode == DiscConvertTask.Export && hasNoTracks) return T("Choose at least one kind of tracks.");
        if (onlySelected is { IsVisible: true, IsChecked: true } && sheets.Selected is null) return T("Select a file in the list, or turn off \"Only the selected file\".");
        var sources = onlySelected is { IsVisible: true, IsChecked: true } ? [sheets.Selected!] : sheets.Files.ToList();
        var planned = new List<Job>();
        var existing = new List<string>();
        foreach (string source in sources)
        {
            string folder = target.IsEmpty ? Path.GetDirectoryName(Path.GetFullPath(source))! : target.Value;
            var job = new Job(source, folder, Path.GetFileNameWithoutExtension(source), false);
            planned.Add(job);
            // A sheet that cannot be read is reported when its turn comes, the others are converted.
            try { existing.AddRange(await Task.Run(() => Targets(job, CueSheet.Open(source)).Where(File.Exists).ToList())); }
            catch (Exception ex) when (ex is UserException or IOException or UnauthorizedAccessException) { }
        }
        if (existing.Count > 0)
        {
            string name = Path.GetFileName(existing[0]);
            string text = existing.Count == 1 ? T($"{name} is already in {Path.GetDirectoryName(existing[0])}.") : T(existing.Count, $"{existing.Count} file with one of these names already exists, for example {name}.", $"{existing.Count} files with these names already exist, for example {name}.");
            string? answer = await AppHost.Dialogs.ChooseAsync(T("Files already exist"), text, new("cancel", T("Cancel")), new("both", T("Keep both")), new("replace", T("Replace"), IsPrimary: true));
            if (answer is null or "cancel") return "";
            if (answer == "both") planned = [.. planned.Select(j => j with { KeepBoth = true })];
        }
        jobs = planned;
        return null;
    }

    protected override Task<ToolResult?> ExecuteAsync(Operation operation)
    {
        int failed = 0;
        string? output = null, problem = null;
        for (int i = 0; i < jobs.Count; i++)
        {
            var part = operation.Part((double)i / jobs.Count, (double)(i + 1) / jobs.Count);
            string name = Path.GetFileName(jobs[i].Source);
            try
            {
                if (jobs.Count > 1) operation.Log($"{name}:");
                output = Convert(jobs[i], part);
            }
            catch (Exception ex) when (jobs.Count > 1 && ex is UserException or IOException or UnauthorizedAccessException)
            {
                failed++;
                problem = UserException.Describe(ex);
                operation.Log(T($"Error: {problem}"));
            }
        }
        if (jobs.Count == 1) return Task.FromResult<ToolResult?>(new ToolResult(DoneText()) { OutputPath = output });
        if (failed == 0) return Task.FromResult<ToolResult?>(new ToolResult(T(jobs.Count, $"{jobs.Count} file was converted.", $"{jobs.Count} files were converted.")) { OutputPath = output });
        string reason = failed == 1 ? problem! : T(failed, $"{failed} failed. The log shows the reason.", $"{failed} failed. The log shows the reasons.");
        var result = new ToolResult(Sentences(T(jobs.Count - failed, $"{jobs.Count - failed} of {jobs.Count} files was converted.", $"{jobs.Count - failed} of {jobs.Count} files were converted."), reason)) { IsWarning = failed < jobs.Count, IsError = failed == jobs.Count, OutputPath = output };
        return Task.FromResult<ToolResult?>(result);
    }

    private string DoneText() => Mode switch
    {
        DiscConvertTask.Merge => T("The tracks are in one BIN file now."),
        DiscConvertTask.Split => T("Every track has its own BIN file now."),
        DiscConvertTask.Toc => T("The TOC file was created. Keep it next to the BIN file."),
        _ => T("The tracks were written."),
    };

    /// <summary>Converts one sheet and returns the first new file.</summary>
    private string Convert(Job job, Operation operation)
    {
        var sheet = CueSheet.Open(job.Source);
        if (job.KeepBoth) for (int i = 2; Targets(job, sheet).Any(File.Exists); i++) job = job with { Name = $"{Path.GetFileNameWithoutExtension(job.Source)} ({i})" };
        // The options may leave no track of this disc. The exporter says so.
        if (Mode == DiscConvertTask.Export) return TrackExporter.Export(sheet, job.Folder, job.Name, data.ValueAs<DataTrackOutput>(), audio.ValueAs<AudioTrackOutput>(), operation)[0];
        string cue = Targets(job, sheet)[0];
        switch (Mode)
        {
            case DiscConvertTask.Merge:
                if (sheet.Files.Count == 1) throw new UserException(T($"{Path.GetFileName(job.Source)} already has all tracks in one BIN file."));
                BinMerger.Merge(sheet, cue, operation);
                operation.Log(T(sheet.Files.Count, $"{sheet.Files.Count} file merged into {Path.GetFileName(Path.ChangeExtension(cue, ".bin"))}", $"{sheet.Files.Count} files merged into {Path.GetFileName(Path.ChangeExtension(cue, ".bin"))}"));
                return cue;
            case DiscConvertTask.Split:
                if (sheet.Tracks.Count == 1) throw new UserException(T($"{Path.GetFileName(job.Source)} has only one track."));
                foreach (string file in BinMerger.Split(sheet, cue, operation)) operation.Log(Path.GetFileName(file));
                return cue;
            default:
                OutputFile.WriteAllBytes(cue, CueToc.Create(sheet));
                operation.Log(Path.GetFileName(cue));
                return cue;
        }
    }

    /// <summary>Files that a job writes. For merging and splitting the sheet is the first one.</summary>
    private IReadOnlyList<string> Targets(Job job, CueSheet sheet)
    {
        switch (Mode)
        {
            case DiscConvertTask.Merge:
                string merged = Path.Combine(job.Folder, job.Name + "_merged");
                return [merged + ".cue", merged + ".bin"];
            case DiscConvertTask.Split:
                string folder = Path.Combine(job.Folder, job.Name + "_tracks");
                return [Path.Combine(folder, job.Name + ".cue"), .. sheet.Tracks.Select(t => Path.Combine(folder, BinMerger.TrackFileName(job.Name, t.Number, sheet.Tracks.Count)))];
            case DiscConvertTask.Toc:
                // The emulator looks for the name of the BIN file.
                return [Path.Combine(job.Folder, (job.KeepBoth ? job.Name : Path.GetFileNameWithoutExtension(sheet.Files[0])) + ".TOC")];
            default:
                return TrackExporter.Plan(sheet, job.Folder, job.Name, data.ValueAs<DataTrackOutput>(), audio.ValueAs<AudioTrackOutput>());
        }
    }

    private void ShowFields()
    {
        options.IsVisible = Mode == DiscConvertTask.Export;
        RunLabel = Mode switch { DiscConvertTask.Merge => T("Merge"), DiscConvertTask.Split => T("Split"), DiscConvertTask.Toc => T("Create TOC"), _ => T("Convert") };
    }
}
