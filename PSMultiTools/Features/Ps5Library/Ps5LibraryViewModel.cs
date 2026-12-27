using Avalonia.Threading;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Library;
using PSMultiTools.Core.Net;
using PSMultiTools.Features.Shared;
using PSMultiTools.Library;

namespace PSMultiTools.Features.Ps5Library;

/// <summary>Backups, homebrew and packages on the computer and on the console.</summary>
public sealed class Ps5LibraryViewModel : LibraryViewModel
{
    /// <summary>Folders are measured one or two at a time, so a hard disk is not slowed down.</summary>
    private readonly SemaphoreSlim measuring = new(2);
    private readonly Dictionary<LibraryEntry, (CancellationTokenSource Cancel, Task Work)> measurements = [];
    private readonly Ps5Actions actions;

    public Ps5LibraryViewModel() : base(ConsoleId.PS5)
    {
        actions = new Ps5Actions(this);
        JsonEditorTool.Saved.Listen(this, static (page, file) => page.OnFileSaved(file.Source, file.Data));
    }

    internal Ps5Actions Actions => actions;

    public override string EmptyText => T("PS Multi Tools finds folders with sce_sys/param.json, homebrew and packages (.pkg), also in subfolders. \"Load from console\" shows what is on your PS5.");

    public override bool CanLoadFromConsole => true;

    protected override Task ScanFolderAsync(string folder, ILibrarySink sink, Operation operation)
    {
        new Ps5Scanner(AppHost.Settings.Library).Scan(folder, sink, operation);
        return Task.CompletedTask;
    }

    protected override async Task ScanConsoleAsync(ILibrarySink sink, Operation operation)
    {
        if (await Dispatcher.UIThread.InvokeAsync(() => ConsoleAddressPrompt.RequireAsync(ConsoleId.PS5)) is not { } address) return;
        await using var ftp = await Ps5Console.ConnectAsync(address, operation.Token);
        await Ps5Console.ScanAsync(ftp, AppHost.Settings.Library, sink, operation);
    }

    protected override IReadOnlyList<LibraryAction> CreateActions(LibraryEntry entry) => actions.Create(entry, (Ps5Item)entry.Item);

    protected override void OnAdded(LibraryEntry entry)
    {
        var item = (Ps5Item)entry.Item;
        var settings = AppHost.Settings.Library;
        if (item.Source == Ps5Source.Folder)
        {
            if (!settings.SkipFileChecks) item.LoadDetails = CheckProgramsAsync;
            Measure(entry);
        }
        if (!entry.HasCover && settings.DownloadCovers && (item.IsRemote ? settings.FtpLoadIcons : settings.LoadIcons)) _ = LoadCoverAsync(entry, item);
    }

    /// <summary>Shows an entry again after an action changed its backup.</summary>
    internal void ShowChanges(LibraryEntry entry)
    {
        ((Ps5Item)entry.Item).Describe();
        entry.Refresh();
        RefreshList();
        if (ReferenceEquals(Selected, entry)) ShowTexts(entry);
    }

    internal void Remove(LibraryEntry entry) => RemoveEntry(entry);

    /// <summary>Shows an entry as if it was chosen again, which also loads its background.</summary>
    internal void Select(LibraryEntry entry)
    {
        if (!ReferenceEquals(Selected, entry)) return;
        Selected = null;
        Selected = entry;
    }

    /// <summary>The copy action every library has.</summary>
    internal static LibraryAction Copy(Func<LibraryEntry, IReadOnlyList<string>>? files = null) => CopyAction(files);

    /// <summary>A backup that is a folder of the library itself keeps its place there when it gets another name.</summary>
    internal void ReplaceFolder(string before, string after)
    {
        int index = Folders.IndexOf(before);
        if (index < 0) return;
        Folders[index] = after;
        AppHost.SettingsStore.Update(s => s.Library.Folders[Console.ToString()] = [.. Folders]);
    }

    /// <summary>Reads the headers of the programs when the entry is selected.</summary>
    private static async Task CheckProgramsAsync(LibraryItem library, CancellationToken token)
    {
        var item = (Ps5Item)library;
        var (text, needsSigning) = Ps5Programs.Summarize(item.Path, token);
        await Dispatcher.UIThread.InvokeAsync(() =>
        {
            (item.Programs, item.NeedsSigning) = (text, needsSigning);
            item.Describe();
        });
    }

    /// <summary>Calculates the size of a folder in the background. It needs a look at every file, which takes long for some games, so the entry is shown before.</summary>
    internal void Measure(LibraryEntry entry)
    {
        if (entry.Item is not Ps5Item { Source: Ps5Source.Folder, Size: 0 } item || measurements.ContainsKey(entry)) return;
        var cancel = new CancellationTokenSource();
        measurements[entry] = (cancel, MeasureAsync(entry, item, cancel.Token));
    }

    /// <summary>Stops the calculation, because it keeps the folder open.</summary>
    internal async Task StopMeasuringAsync(LibraryEntry entry)
    {
        if (!measurements.TryGetValue(entry, out var running)) return;
        await running.Cancel.CancelAsync();
        await running.Work;
    }

    private async Task MeasureAsync(LibraryEntry entry, Ps5Item item, CancellationToken token)
    {
        item.IsMeasuring = true;
        item.Describe();
        // The caller has to note this task first.
        await Task.Yield();
        try
        {
            await measuring.WaitAsync(token);
            try
            {
                // The library may have been emptied in the meantime.
                if (Entries.Contains(entry)) item.Size = await Task.Run(() => ByteSize.OfFolder(item.Path, token), token);
            }
            finally { measuring.Release(); }
        }
        catch (OperationCanceledException) { /* Another action needs the folder. */ }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { AppLog.Error($"{item.Path} could not be measured", ex); }
        measurements.Remove(entry);
        item.IsMeasuring = false;
        item.Describe();
        entry.Refresh();
        if (ReferenceEquals(Selected, entry)) ShowTexts(entry);
        if (measurements.Count == 0 && Sort == SortOption.BySize) RefreshList();
    }

    private static async Task LoadCoverAsync(LibraryEntry entry, Ps5Item item)
    {
        if (await Task.Run(() => Ps5Covers.GetAsync(item.Id, CancellationToken.None)) is not { } picture) return;
        item.Cover = picture;
        entry.SetCover(picture);
    }

    /// <summary>The editor saved a param.json that belongs to an entry.</summary>
    private void OnFileSaved(JsonSource source, byte[] data)
    {
        if (source is JsonPackageSource) return;
        bool isRemote = source is JsonConsoleSource;
        var entry = Entries.FirstOrDefault(e => e.Item.IsRemote == isRemote && source.IsParamOf(e.Item.Path));
        if (entry is null) return;
        try { Ps5Scanner.Reload((Ps5Item)entry.Item, data); }
        catch (UserException ex) { AppLog.Info($"{source.Place}: {ex.Message}"); return; }
        ShowChanges(entry);
    }
}
