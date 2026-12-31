using System.Collections.Concurrent;
using System.Collections.ObjectModel;
using Avalonia.Media.Imaging;
using Avalonia.Threading;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Catalog;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Library;
using PSMultiTools.Services;

namespace PSMultiTools.Library;

/// <summary>How the tiles are sorted.</summary>
public sealed record SortOption(string Label, Comparison<LibraryEntry> Compare)
{
    public string Label { get => T(field); init; } = Label;

    public static SortOption BySize { get; } = new(Mark("Size, largest first"), (a, b) => b.Item.Size.CompareTo(a.Item.Size));

    public static IReadOnlyList<SortOption> All { get; } =
    [
        new(Mark("Title"), (a, b) => string.Compare(a.Title, b.Title, StringComparison.CurrentCultureIgnoreCase)),
        new(Mark("ID"), (a, b) => string.Compare(a.Item.Id, b.Item.Id, StringComparison.OrdinalIgnoreCase)),
        BySize,
        new(Mark("Format"), (a, b) => string.Compare(a.Item.Format, b.Item.Format, StringComparison.OrdinalIgnoreCase) is not 0 and var c ? c : string.Compare(a.Title, b.Title, StringComparison.CurrentCultureIgnoreCase)),
    ];

    public override string ToString() => Label;
}

/// <summary>
/// Library of one console: folders, scan, filters, tiles, details, music and actions.
/// Subclasses provide the scanner and the actions.
/// </summary>
public abstract partial class LibraryViewModel : ObservableObject
{
    [Text]
    private const string AllGroups = "All", LocalEntries = "This computer", RemoteEntries = "On the console";
    private readonly List<LibraryEntry> entries = [];
    private readonly List<(string Path, string Reason)> skipped = [];
    private readonly SemaphoreSlim scanOrder = new(1);
    private CancellationTokenSource scans = new();
    private CancellationTokenSource? selection;
    private int waitingScans;
    private bool loadedOnce;
    private bool keepSelection;

    protected LibraryViewModel(ConsoleId console)
    {
        Console = console;
        Folders = new ObservableCollection<string>(AppHost.Settings.Library.Folders.GetValueOrDefault(console.ToString()) ?? []);
        Sort = SortOption.All[0];
        AppHost.Sound.Listen(this, static (page, _) => page.OnPropertyChanged(nameof(IsMusicPlaying)));
    }

    public ConsoleId Console { get; }

    // --- To be provided by the console ---

    /// <summary>Which files are found, for the empty page.</summary>
    public abstract string EmptyText { get; }

    /// <summary>Height of the cover area in the tiles. Tiles are at least 150 wide.</summary>
    public virtual double CoverHeight => 150;

    /// <summary>True when backups can also be read from the console.</summary>
    public virtual bool CanLoadFromConsole => false;

    /// <summary>Finds all backups below a folder. Runs on a worker thread.</summary>
    protected abstract Task ScanFolderAsync(string folder, ILibrarySink sink, Operation operation);

    /// <summary>Reads the backups on the console. Runs on a worker thread.</summary>
    protected virtual Task ScanConsoleAsync(ILibrarySink sink, Operation operation) => Task.CompletedTask;

    /// <summary>Actions for an entry: buttons and menu. Called on the UI thread when the entry is selected.</summary>
    protected abstract IReadOnlyList<LibraryAction> CreateActions(LibraryEntry entry);

    /// <summary>Called on the UI thread for every entry that was added, for example to look up more data in the background.</summary>
    protected virtual void OnAdded(LibraryEntry entry) { }

    // --- List ---

    public ObservableCollection<string> Folders { get; }

    /// <summary>All entries, also those the filter hides.</summary>
    protected IReadOnlyList<LibraryEntry> Entries => entries;

    public ObservableCollection<LibraryEntry> Visible { get; } = [];

    public ObservableCollection<FilterOption> Groups { get; } = [];

    public IReadOnlyList<SortOption> SortOptions => SortOption.All;

    public double TileHeight => CoverHeight + 46;

    public bool HasEntries => entries.Count > 0;

    public bool IsEmpty => entries.Count == 0 && !IsScanning;

    public bool HasNoHits => entries.Count > 0 && Visible.Count == 0;

    public string SkippedText => T(skipped.Count, $"{skipped.Count} item was skipped", $"{skipped.Count} items were skipped");

    public bool HasSkipped => skipped.Count > 0;

    [ObservableProperty]
    public partial string Search { get; set; } = "";

    [ObservableProperty]
    public partial SortOption Sort { get; set; }

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsEmpty))]
    public partial bool IsScanning { get; private set; }

    [ObservableProperty]
    public partial string ScanStatus { get; private set; } = "";

    [ObservableProperty]
    public partial double ScanPercent { get; private set; }

    [ObservableProperty]
    public partial bool IsScanIndeterminate { get; private set; }

    // --- Selection ---

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasSelection))]
    public partial LibraryEntry? Selected { get; set; }

    public bool HasSelection => Selected is not null;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasBackground))]
    public partial Bitmap? Background { get; private set; }

    public bool HasBackground => Background is not null;

    [ObservableProperty]
    public partial bool IsLoadingDetails { get; private set; }

    public ObservableCollection<DetailRow> Details { get; } = [];

    [ObservableProperty]
    public partial LibraryAction? PrimaryAction { get; private set; }

    public ObservableCollection<LibraryAction> ButtonActions { get; } = [];

    /// <summary>All actions, for the context menu and the button "More".</summary>
    public ObservableCollection<LibraryAction> AllActions { get; } = [];

    public bool HasMusic => Selected?.Item.LoadSound is not null;

    public bool IsMusicPlaying => Selected is { } entry && AppHost.Sound.Current == entry.Item.Path;

    /// <summary>The first visit loads the folders of the last session.</summary>
    public void OnShown()
    {
        // The user can turn on the covers in the settings while the list has its entries already.
        foreach (var entry in entries) AskForCover(entry);
        if (loadedOnce) return;
        loadedOnce = true;
        if (Folders.Count > 0) _ = LoadFoldersAsync(Folders.ToList());
    }

    public void OnHidden() => AppHost.Sound.Stop();

    partial void OnSearchChanged(string value) => RefreshVisible();

    partial void OnSortChanged(SortOption value) => RefreshVisible();

    partial void OnSelectedChanged(LibraryEntry? value)
    {
        if (!keepSelection) _ = ShowSelectionAsync(value);
    }

    [RelayCommand]
    private async Task AddFolderAsync()
    {
        if (await AppHost.Files.OpenFolderAsync(T("Folder with backups"), $"library.{Console}") is not { } folder) return;
        await AddFoldersAsync([folder]);
    }

    /// <summary>Adds folders to the library and reads them.</summary>
    public async Task AddFoldersAsync(IReadOnlyList<string> folders)
    {
        var fresh = folders.Where(f => Directory.Exists(f) && !Folders.Contains(f)).ToList();
        if (fresh.Count == 0) return;
        foreach (string folder in fresh) Folders.Add(folder);
        SaveFolders();
        loadedOnce = true;
        await LoadFoldersAsync(fresh);
    }

    [RelayCommand]
    private void RemoveFolder(string folder)
    {
        Folders.Remove(folder);
        SaveFolders();
        string prefix = Path.TrimEndingDirectorySeparator(folder) + Path.DirectorySeparatorChar;
        RemoveEntries(e => !e.Item.IsRemote && (e.Item.Path + Path.DirectorySeparatorChar).StartsWith(prefix, StringComparison.OrdinalIgnoreCase));
    }

    /// <summary>Reads all folders again.</summary>
    [RelayCommand]
    public async Task ReloadAsync()
    {
        CancelScan();
        RemoveEntries(e => !e.Item.IsRemote);
        await LoadFoldersAsync(Folders.ToList());
    }

    [RelayCommand]
    private void Clear()
    {
        CancelScan();
        Folders.Clear();
        SaveFolders();
        skipped.Clear();
        OnPropertyChanged(nameof(HasSkipped));
        RemoveEntries(_ => true);
    }

    [RelayCommand]
    private Task LoadFromConsoleAsync()
    {
        RemoveEntries(e => e.Item.IsRemote);
        return RunScanAsync(ScanConsoleAsync, T("Connecting"));
    }

    /// <summary>Stops the running scan and those that wait for it.</summary>
    [RelayCommand]
    private void CancelScan()
    {
        scans.Cancel();
        scans = new CancellationTokenSource();
    }

    /// <summary>Takes an entry out of the list, for example after its files were deleted or moved.</summary>
    protected void RemoveEntry(LibraryEntry entry) => RemoveEntries(e => ReferenceEquals(e, entry));

    /// <summary>Sorts and groups the entries again, for example after an action changed the group or size of one.</summary>
    protected void RefreshList()
    {
        RefreshGroups();
        RefreshVisible();
    }

    private void RemoveEntries(Predicate<LibraryEntry> match)
    {
        if (entries.RemoveAll(match) == 0) return;
        RefreshGroups();
        RefreshVisible();
    }

    [RelayCommand]
    private Task ShowSkippedAsync() => AppHost.Dialogs.MessageAsync(T("Skipped items"), T("These files look like backups but could not be read."), string.Join("\n\n", skipped.Select(s => $"{s.Path}\n  {s.Reason}")));

    /// <summary>Saves the covers of all visible entries as pictures.</summary>
    [RelayCommand]
    private async Task SaveCoversAsync()
    {
        var items = Visible.Select(e => e.Item).ToList();
        if (items.Count == 0) return;
        string? choice = await AppHost.Dialogs.ChooseAsync(T("Save covers"), T(items.Count, $"{items.Count} entry is visible. webMAN MOD shows covers that are next to the backup and have the same name.", $"{items.Count} entries are visible. webMAN MOD shows covers that are next to the backup and have the same name."),
            new("cancel", T("Cancel")), new("folder", T("One folder")), new("next", T("Next to the backups"), IsPrimary: true));
        if (choice is not ("folder" or "next")) return;
        string? folder = null;
        if (choice == "folder" && (folder = await AppHost.Files.OpenFolderAsync(T("Folder for the covers"), "covers")) is null) return;
        var item = new ActivityItem { Title = T("Save covers", "name of a running job"), Icon = "Icon.Images", Detail = folder ?? T("Next to the backups") };
        (int Saved, int Missing, int Kept) result = default;
        if (!await AppHost.Activity.RunAsync(item, async operation =>
        {
            result = await LibraryExport.SaveCoversAsync(items, folder is null ? CoverPlace.NextToBackup : CoverPlace.OneFolder, folder, replace: false, operation);
            return folder;
        }, notify: false)) return;
        string text = T(result.Saved, $"{result.Saved} cover was saved.", $"{result.Saved} covers were saved.");
        if (result.Kept > 0) text = Sentences(text, T(result.Kept, $"{result.Kept} already existed.", $"{result.Kept} already existed."));
        if (result.Missing > 0) text = Sentences(text, T(result.Missing, $"{result.Missing} entry has no cover.", $"{result.Missing} entries have no cover."));
        item.Status = text;
        AppHost.Toasts.Success(text);
    }

    /// <summary>Saves the visible entries as a table.</summary>
    [RelayCommand]
    private async Task SaveListAsync()
    {
        if (Visible.Count == 0 || await AppHost.Files.SaveFileAsync(T("Save list"), "list", T($"Library {Console}") + ".csv", new FileType(T("Table"), "*.csv")) is not { } file) return;
        try
        {
            LibraryExport.SaveList(Visible.Select(e => e.Item), file);
            AppHost.Toasts.Success(T("The list was saved."), new ToastAction(T("Open folder"), () => SystemOpen.Reveal(file)));
        }
        catch (Exception ex) { await AppHost.Dialogs.ErrorAsync(T("Save list"), ex); }
    }

    [RelayCommand]
    private void SelectGroup(FilterOption group)
    {
        foreach (var option in Groups) option.IsSelected = ReferenceEquals(option, group);
        RefreshVisible();
    }

    [RelayCommand]
    private async Task RunActionAsync(LibraryAction action)
    {
        if (Selected is not { } entry || action.Children.Count > 0) return;
        try { await action.Run(entry); }
        catch (OperationCanceledException) { /* Stopped by the user. */ }
        catch (Exception ex) { await AppHost.Dialogs.ErrorAsync(action.Label, ex); }
    }

    [RelayCommand]
    private async Task ToggleMusicAsync()
    {
        if (IsMusicPlaying) { AppHost.Sound.Stop(); return; }
        if (Selected is { } entry) await PlayAsync(entry, CancellationToken.None);
    }

    private Task LoadFoldersAsync(IReadOnlyList<string> folders) => RunScanAsync(async (sink, operation) =>
    {
        for (int i = 0; i < folders.Count; i++)
        {
            if (!Directory.Exists(folders[i])) { sink.Skip(folders[i], T("The folder does not exist or the drive is not connected.")); continue; }
            await ScanFolderAsync(folders[i], sink, operation.Part((double)i / folders.Count, (double)(i + 1) / folders.Count)).ConfigureAwait(false);
        }
    }, T("Reading folders"));

    /// <summary>Runs one scan after the other, so a folder that is added during a scan does not stop it.</summary>
    private async Task RunScanAsync(Func<ILibrarySink, Operation, Task> work, string status)
    {
        var token = scans.Token;
        waitingScans++;
        IsScanning = true;
        try
        {
            await scanOrder.WaitAsync(token);
            try { await RunSingleScanAsync(work, status, token); }
            finally { scanOrder.Release(); }
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested) { /* Stopped by the user. */ }
        finally { IsScanning = --waitingScans > 0; }
    }

    private async Task RunSingleScanAsync(Func<ILibrarySink, Operation, Task> work, string status, CancellationToken token)
    {
        var sink = new Sink();
        skipped.Clear();
        ScanStatus = status;
        IsScanIndeterminate = true;
        bool active = true;
        var progress = new Progress<JobProgress>(p =>
        {
            if (!active) return;
            IsScanIndeterminate = p.Fraction is null;
            if (p.Fraction is { } fraction) ScanPercent = fraction * 100;
            if (p.Status is { } text) ScanStatus = text;
        });
        // Results are shown in groups while the scan runs.
        var timer = new DispatcherTimer(TimeSpan.FromMilliseconds(250), DispatcherPriority.Background, (_, _) => { if (!token.IsCancellationRequested) Take(sink); });
        timer.Start();
        try { await Task.Run(() => work(sink, new Operation(progress, null, token)), token); }
        catch (OperationCanceledException) when (token.IsCancellationRequested) { /* The entries found so far stay. */ }
        catch (Exception ex)
        {
            AppLog.Error($"Scan of the {Console} library", ex);
            await AppHost.Dialogs.MessageAsync(T("The library could not be read completely"), UserException.Describe(ex));
        }
        finally
        {
            active = false;
            timer.Stop();
            // After a cancelled scan the list may have been emptied on purpose.
            if (!token.IsCancellationRequested) Take(sink);
            OnPropertyChanged(nameof(HasSkipped));
            OnPropertyChanged(nameof(SkippedText));
        }
    }

    /// <summary>Moves found items from the worker thread into the list.</summary>
    private void Take(Sink sink)
    {
        bool added = false;
        while (sink.Items.TryDequeue(out var entry))
        {
            entries.Add(entry);
            added = true;
            AskForCover(entry);
            OnAdded(entry);
        }
        while (sink.Skipped.TryDequeue(out var problem)) skipped.Add(problem);
        if (!added) return;
        RefreshGroups();
        RefreshVisible();
    }

    /// <summary>Looks once on the internet for the cover of an entry that has none.</summary>
    private static void AskForCover(LibraryEntry entry)
    {
        bool needsCover = !entry.HasCover || entry.Item.PrefersOnlineCover;
        if (!needsCover || entry.HasAskedForCover || entry.Item.CoverUrls.Count == 0 || !AppHost.Settings.Library.DownloadCovers) return;
        entry.HasAskedForCover = true;
        _ = LoadCoverAsync(entry);
    }

    private static async Task LoadCoverAsync(LibraryEntry entry)
    {
        byte[]? data = await Task.Run(() => CoverCache.GetAsync(entry.Item.CoverUrls, CancellationToken.None));
        entry.SetCover(data);
    }

    private void RefreshGroups()
    {
        string before = Groups.FirstOrDefault(g => g.IsSelected)?.Name ?? AllGroups;
        Groups.Clear();
        if (entries.Count > 0)
        {
            Groups.Add(new FilterOption(AllGroups, entries.Count));
            foreach (var group in entries.GroupBy(e => e.Item.Group).OrderByDescending(g => g.Key == "Games").ThenByDescending(g => g.Count())) Groups.Add(new FilterOption(group.Key, group.Count()));
            // With backups from both places the place can be chosen too.
            if (entries.Count(e => e.Item.IsRemote) is > 0 and var remote && remote < entries.Count)
            {
                Groups.Add(new FilterOption(LocalEntries, entries.Count - remote));
                Groups.Add(new FilterOption(RemoteEntries, remote));
            }
            (Groups.FirstOrDefault(g => g.Name == before) ?? Groups[0]).IsSelected = true;
        }
        OnPropertyChanged(nameof(HasEntries));
        OnPropertyChanged(nameof(IsEmpty));
    }

    private void RefreshVisible()
    {
        string group = Groups.FirstOrDefault(g => g.IsSelected)?.Name ?? AllGroups;
        string[] words = Search.Split(' ', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);
        var wanted = entries.Where(e => (group == AllGroups || e.Item.Group == group || group == (e.Item.IsRemote ? RemoteEntries : LocalEntries)) && words.All(w => Contains($"{e.Title} {e.Item.Id} {e.Item.Format} {T(e.Item.Format)}", w))).ToList();
        wanted.Sort((a, b) => Sort.Compare(a, b));
        var selected = Selected;
        if (!wanted.SequenceEqual(Visible))
        {
            // The list box clears the selection with the items. It is the same entry afterwards, so nothing is loaded again.
            keepSelection = true;
            Visible.Clear();
            foreach (var entry in wanted) Visible.Add(entry);
            Selected = selected;
            keepSelection = false;
        }
        if (selected is not null && !wanted.Contains(selected)) Selected = null;
        OnPropertyChanged(nameof(HasNoHits));
    }

    private async Task ShowSelectionAsync(LibraryEntry? entry)
    {
        // The buttons belong to the new entry at once. The work for the entry before ends on the side.
        var ended = selection?.CancelAsync() ?? Task.CompletedTask;
        var token = (selection = new CancellationTokenSource()).Token;
        AppHost.Sound.Stop();
        Background = null;
        ShowTexts(entry);
        await ended;
        if (entry is null || token.IsCancellationRequested) return;
        try
        {
            if (entry.Item.LoadDetails is { } load)
            {
                IsLoadingDetails = true;
                await Task.Run(() => load(entry.Item, token), token);
                entry.Item.LoadDetails = null;
                entry.Refresh();
                token.ThrowIfCancellationRequested();
                ShowTexts(entry);
            }
            IsLoadingDetails = false;
            if (entry.Item.LoadBackground is { } picture && await Task.Run(() => picture(token), token) is { Length: > 0 } data)
            {
                var bitmap = await Task.Run(() => { using var stream = new MemoryStream(data); return Bitmap.DecodeToWidth(stream, 960); }, token);
                if (!token.IsCancellationRequested) Background = bitmap;
            }
            // A short pause, so walking through the list does not start a sound for every entry.
            await Task.Delay(400, token);
            if (AppHost.Settings.Library.PlayMusic) await PlayAsync(entry, token);
        }
        catch (OperationCanceledException) { /* Another entry was selected. */ }
        catch (Exception ex) { AppLog.Error($"Details of {entry.Item.Path}", ex); }
        finally { if (ReferenceEquals(Selected, entry)) IsLoadingDetails = false; }
    }

    private static async Task PlayAsync(LibraryEntry entry, CancellationToken token)
    {
        if (entry.Item.LoadSound is not { } sound || await Task.Run(() => sound(token), token) is not { } file || token.IsCancellationRequested) return;
        await AppHost.Sound.PlayAsync(file, entry.Item.Path);
    }

    /// <summary>Fills the details panel and the actions again, for example after a backup was changed.</summary>
    protected void ShowTexts(LibraryEntry? entry)
    {
        Details.Clear();
        ButtonActions.Clear();
        AllActions.Clear();
        PrimaryAction = null;
        OnPropertyChanged(nameof(HasMusic));
        OnPropertyChanged(nameof(IsMusicPlaying));
        if (entry is null) return;
        foreach (var row in entry.Item.Details) Details.Add(row);
        foreach (var action in CreateActions(entry))
        {
            AllActions.Add(action);
            if (action.IsPrimary && PrimaryAction is null) PrimaryAction = action;
            else if (action.IsButton) ButtonActions.Add(action);
        }
    }

    // --- Actions every library has ---

    /// <summary>Copies the backup to a folder. More files, such as the tracks of a CUE sheet, can be given.</summary>
    protected static LibraryAction CopyAction(Func<LibraryEntry, IReadOnlyList<string>>? files = null) => new(T("Copy to folder"), "Icon.Copy", async entry =>
    {
        if (await AppHost.Files.OpenFolderAsync(T("Copy to folder"), "copy") is not { } target) return;
        var sources = files?.Invoke(entry) ?? [entry.Item.Path];
        string first = Path.Combine(target, Path.GetFileName(Path.TrimEndingDirectorySeparator(sources[0])));
        if ((File.Exists(first) || Directory.Exists(first)) && !await AppHost.Dialogs.ConfirmAsync(T("Replace backup"), T($"{Path.GetFileName(first)} is already in {target}."), T("Replace"))) return;
        _ = AppHost.Activity.RunAsync(new ActivityItem { Title = T($"Copy {entry.Title}"), Icon = "Icon.Copy", Detail = target }, operation => Task.FromResult<string?>(FileCopy.CopyInto(sources, target, operation)));
    });

    protected static LibraryAction OpenFolderAction() => new(T("Open folder"), "Icon.FolderOpen", entry =>
    {
        SystemOpen.Reveal(entry.Item.Path);
        return Task.CompletedTask;
    });

    protected static LibraryAction CopyIdAction() => new(T("Copy ID"), "Icon.Clipboard", async entry =>
    {
        if (entry.Item.Id.Length > 0 && await SystemClipboard.SetTextAsync(entry.Item.Id)) AppHost.Toasts.Info(T($"{entry.Item.Id} was copied."));
    });

    private void SaveFolders() => AppHost.SettingsStore.Update(s => s.Library.Folders[Console.ToString()] = [.. Folders]);

    private sealed class Sink : ILibrarySink
    {
        public ConcurrentQueue<LibraryEntry> Items { get; } = new();
        public ConcurrentQueue<(string, string)> Skipped { get; } = new();

        /// <summary>The entry decodes its cover here, on the worker thread, so a large scan does not slow down the window.</summary>
        public void Add(LibraryItem item) => Items.Enqueue(new LibraryEntry(item));

        public void Skip(string path, string reason)
        {
            AppLog.Info($"Skipped {path}: {reason}");
            Skipped.Enqueue((path, reason));
        }
    }
}
