using System.Collections.ObjectModel;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Catalog;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Files;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Files;

/// <summary>A pattern to choose from.</summary>
public sealed record PatternChoice(string Name, string? Pattern)
{
    public string Name { get => T(field); init; } = Name;

    public override string ToString() => Name;
}

/// <summary>Renames backups and packages of all consoles by a pattern, with preview and undo.</summary>
public sealed partial class RenameTool : ToolViewModel
{
    private const string PatternKey = "files.rename.pattern";
    [Text]
    private const string AllName = "All", ReadyName = "To rename", ConflictName = "Conflicts", OtherName = "No change";
    private static readonly PatternChoice Own = new(Mark("Custom pattern"), null);
    private readonly List<RenameRow> rows = [];

    /// <summary>The entries are changed by one worker at a time.</summary>
    private readonly Lock gate = new();

    /// <summary>Chosen and dropped folders and files. Empty when somebody typed a folder.</summary>
    private IReadOnlyList<string> sources = [];
    private CancellationTokenSource planning = new();
    private bool isSelecting;

    public RenameTool()
    {
        Patterns = [.. NamePattern.Presets.Select(p => new PatternChoice(p.Name, p.Pattern)), Own];
        Filters = [new FilterOption(AllName, 0) { IsSelected = true }];
        Pattern = AppHost.Settings.Values.GetValueOrDefault(PatternKey) ?? NamePattern.Presets[1].Pattern;
        ShowUndo();
    }

    [ObservableProperty]
    [NotifyCanExecuteChangedFor(nameof(ReadCommand))]
    public partial string Folder { get; set; } = "";

    [ObservableProperty]
    public partial bool WithFolders { get; set; } = true;

    [ObservableProperty]
    public partial bool WithPackages { get; set; } = true;

    [ObservableProperty]
    public partial bool WithImages { get; set; } = true;

    [ObservableProperty]
    public partial bool WithSubFolders { get; set; } = true;

    /// <summary>Covers, keys and other files with the same name move along.</summary>
    [ObservableProperty]
    public partial bool WithCompanions { get; set; } = true;

    public IReadOnlyList<PatternChoice> Patterns { get; }

    [ObservableProperty]
    public partial PatternChoice? SelectedPattern { get; set; }

    [ObservableProperty]
    public partial string Pattern { get; set; } = "";

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasPatternError))]
    public partial string? PatternError { get; private set; }

    public bool HasPatternError => PatternError is not null;

    public IReadOnlyList<PatternField> Fields => NamePattern.Fields;

    [ObservableProperty]
    public partial IReadOnlyList<FilterOption> Filters { get; private set; }

    public ObservableCollection<RenameRow> Visible { get; } = [];

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsEmpty))]
    public partial bool HasRows { get; private set; }

    public bool IsEmpty => !HasRows;

    /// <summary>What the empty list says.</summary>
    [ObservableProperty]
    public partial string EmptyText { get; private set; } = T("Choose a folder with backups. The new names are shown before anything is renamed.");

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(RenameLabel))]
    [NotifyCanExecuteChangedFor(nameof(RenameCommand))]
    public partial int ReadyCount { get; private set; }

    public string RenameLabel => ReadyCount == 0 ? T("Rename") : T(ReadyCount, $"Rename {ReadyCount} entry", $"Rename {ReadyCount} entries");

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(UndoLabel))]
    [NotifyCanExecuteChangedFor(nameof(UndoCommand))]
    public partial int UndoCount { get; private set; }

    public string UndoLabel => UndoCount > 0 ? T($"Undo last run ({UndoCount})") : T("Undo last run");

    private bool CanRead => Folder.Trim().Length > 0 || sources.Count > 0;

    private bool CanRename => ReadyCount > 0;

    private bool CanUndo => UndoCount > 0;

    /// <summary>Folders and files that were dropped on the page.</summary>
    public override void UseFiles(IReadOnlyList<string> files)
    {
        sources = files;
        Folder = files is [var single] && Directory.Exists(single) ? single : Path.GetDirectoryName(files[0]) ?? "";
        sources = files;
        _ = ReadAsync();
    }

    partial void OnFolderChanged(string value) => sources = [];

    partial void OnWithCompanionsChanged(bool value) => _ = PlanAsync();

    partial void OnPatternChanged(string value)
    {
        PatternError = NamePattern.Check(value);
        isSelecting = true;
        SelectedPattern = Patterns.FirstOrDefault(p => p.Pattern == value) ?? Own;
        isSelecting = false;
        if (PatternError is null) _ = PlanAsync(wait: true);
        else ShowCounts(isPatternValid: false);
    }

    partial void OnSelectedPatternChanged(PatternChoice? value)
    {
        if (!isSelecting && value?.Pattern is { } pattern) Pattern = pattern;
    }

    [RelayCommand]
    private async Task ChooseFolderAsync()
    {
        if (await AppHost.Files.OpenFolderAsync(T("Folder with backups"), "files.rename") is not { } folder) return;
        Folder = folder;
        sources = [folder];
        await ReadAsync();
    }

    [RelayCommand(CanExecute = nameof(CanRead))]
    private async Task ReadAsync()
    {
        if (IsBusy) return;
        IReadOnlyList<string> paths = sources.Count > 0 ? sources : [FileNames.FromInput(Folder)];
        var options = new FindOptions(WithFolders, WithPackages, WithImages, WithSubFolders);
        if (options is { Folders: false, Packages: false, DiscImages: false }) { Result = new ToolResult(T("Choose at least one kind: folders, packages or disc images.")) { IsError = true }; return; }
        IReadOnlyList<RenameItem> found = [];
        var result = await RunJobAsync(T("Reading the backups"), operation =>
        {
            found = BackupFinder.Find(paths, options, operation);
            return Task.FromResult<ToolResult?>(new ToolResult(""));
        });
        if (result is null) return;
        // The list itself is the result.
        Result = null;
        rows.Clear();
        rows.AddRange(found.Select(i => new RenameRow(i, row => _ = PlanAsync())));
        EmptyText = T("No backups or packages were found in this folder.");
        await PlanAsync();
    }

    [RelayCommand(CanExecute = nameof(CanRename))]
    private async Task RenameAsync()
    {
        if (IsBusy || PatternError is not null) return;
        var items = rows.Select(r => r.Item).ToList();
        bool companions = WithCompanions;
        AppHost.SettingsStore.Update(s => s.Values[PatternKey] = Pattern);
        planning.Cancel();
        await RunJobAsync(T("Renaming"), operation =>
        {
            lock (gate)
            {
                foreach (var item in items.Where(i => i.State is RenameState.Conflict or RenameState.Skipped)) operation.Log(T($"Not renamed: {item.Path}: {item.Note}"));
                try
                {
                    var (renamed, failed) = RenameRun.Run(items, companions, RenameHistory.Default, operation);
                    return Task.FromResult<ToolResult?>(failed == 0 ? new ToolResult(Renamed(renamed)) : new ToolResult(Sentences(Renamed(renamed), T(failed, $"{failed} entry could not be renamed. See the list.", $"{failed} entries could not be renamed. See the list."))) { IsWarning = true });
                }
                catch (OperationCanceledException) { return Task.FromResult<ToolResult?>(new ToolResult(Sentences(T("Canceled."), Renamed(items.Count(i => i.State == RenameState.Done)))) { IsWarning = true }); }
            }
        });

        static string Renamed(int count) => T(count, $"{count} entry was renamed.", $"{count} entries were renamed.");
        foreach (var row in rows) row.Refresh();
        ShowCounts();
        ShowUndo();
    }

    [RelayCommand(CanExecute = nameof(CanUndo))]
    private async Task UndoAsync()
    {
        if (IsBusy) return;
        await RunJobAsync(T("Undoing the last run"), operation =>
        {
            int before = RenameHistory.Default.Count;
            try
            {
                var (undone, problems) = RenameHistory.Default.Undo(operation);
                foreach (string problem in problems) operation.Log(problem);
                return Task.FromResult<ToolResult?>(problems.Count == 0 ? new ToolResult(Undone(undone)) : new ToolResult(Sentences(Undone(undone), T(problems.Count, $"{problems.Count} entry could not be changed. See the log.", $"{problems.Count} entries could not be changed. See the log."))) { IsWarning = true });
            }
            catch (OperationCanceledException) { return Task.FromResult<ToolResult?>(new ToolResult(Sentences(T("Canceled."), Undone(before - RenameHistory.Default.Count))) { IsWarning = true }); }
        });
        ShowUndo();
        var result = Result;
        if (rows.Count == 0) return;
        await ReadAsync();
        // Reading the folder again must not hide what the undo said.
        Result ??= result;

        static string Undone(int count) => T(count, $"{count} entry has its old name again.", $"{count} entries have their old names again.");
    }

    [RelayCommand]
    private void SelectFilter(FilterOption filter)
    {
        foreach (var option in Filters) option.IsSelected = ReferenceEquals(option, filter);
        ShowRows();
    }

    /// <summary>Chooses all entries, or none when all are chosen.</summary>
    [RelayCommand]
    private Task ToggleAllAsync()
    {
        var choosable = rows.Where(r => r.CanChoose).ToList();
        bool include = choosable.Exists(r => !r.Item.IsIncluded);
        foreach (var row in choosable) row.Item.IsIncluded = include;
        return PlanAsync();
    }

    /// <summary>Calculates the new names in the background. A newer call replaces the running one.</summary>
    /// <param name="wait">Waits a moment, so not every typed letter starts a calculation.</param>
    private async Task PlanAsync(bool wait = false)
    {
        if (rows.Count == 0 || IsBusy) { ShowCounts(); return; }
        planning.Cancel();
        var current = planning = new CancellationTokenSource();
        var items = rows.Select(r => r.Item).ToList();
        string pattern = Pattern;
        bool companions = WithCompanions;
        try
        {
            if (wait) await Task.Delay(150, current.Token);
            await Task.Run(() => { lock (gate) RenameRun.Plan(items, pattern, companions, current.Token); }, current.Token);
        }
        catch (OperationCanceledException) { return; }
        catch (Exception ex) when (ex is UserException or IOException or UnauthorizedAccessException) { ShowError(ex); return; }
        if (current.IsCancellationRequested) return;
        foreach (var row in rows) row.Refresh();
        ShowCounts();
    }

    private void ShowCounts(bool isPatternValid = true)
    {
        string selected = Filters.FirstOrDefault(f => f.IsSelected)?.Name ?? AllName;
        int conflicts = rows.Count(r => r.State is RenameState.Conflict or RenameState.Failed), changing = rows.Count(r => r.State is RenameState.Ready or RenameState.Done);
        Filters = [new(AllName, rows.Count), new(ReadyName, changing), new(ConflictName, conflicts), new(OtherName, rows.Count - conflicts - changing)];
        (Filters.FirstOrDefault(f => f.Name == selected) ?? Filters[0]).IsSelected = true;
        ReadyCount = isPatternValid ? rows.Count(r => r.IsReady) : 0;
        HasRows = rows.Count > 0;
        ShowRows();
    }

    private void ShowRows()
    {
        string filter = Filters.First(f => f.IsSelected).Name;
        var wanted = rows.Where(r => filter switch
        {
            ReadyName => r.State is RenameState.Ready or RenameState.Done,
            ConflictName => r.State is RenameState.Conflict or RenameState.Failed,
            OtherName => r.IsQuiet,
            _ => true,
        }).ToList();
        // Unchanged lists keep their scroll position.
        if (Visible.SequenceEqual(wanted)) return;
        Visible.Clear();
        foreach (var row in wanted) Visible.Add(row);
    }

    private void ShowUndo() => UndoCount = RenameHistory.Default.Count;
}
