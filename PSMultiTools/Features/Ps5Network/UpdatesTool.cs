using System.Collections.ObjectModel;
using System.Text.RegularExpressions;
using Avalonia.Media.Imaging;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Downloads;
using PSMultiTools.Core.Library;
using PSMultiTools.Core.Net;
using PSMultiTools.Core.Packages;
using PSMultiTools.Core.Ps5;
using PSMultiTools.Services;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Ps5Network;

/// <summary>Where a package of the list is on its way to this computer.</summary>
public enum UpdateState
{
    Waiting,
    Loading,
    Loaded,
    Failed,
}

/// <summary>A package of the list: found on the site, or in the download folder already.</summary>
public sealed partial class UpdateItem : ObservableObject
{
    public UpdateItem(string fileName, Uri? address, string? path, string titleId)
    {
        (FileName, Address, FilePath) = (fileName, address, path);
        Package = UpdatePackage.Parse(fileName);
        IsPiece = Package is { Part.Length: > 0 };
        TitleId = Package?.TitleId ?? titleId;
        State = path is null ? UpdateState.Waiting : UpdateState.Loaded;
    }

    public string FileName { get; }

    public Uri? Address { get; }

    public string TitleId { get; }

    public UpdatePackage? Package { get; }

    /// <summary>The file on the computer.</summary>
    [ObservableProperty]
    public partial string? FilePath { get; set; }

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(SizeText))]
    public partial long Size { get; set; }

    public string SizeText => Size > 0 ? ByteSize.Format(Size) : "";

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(StateText), nameof(IsLoaded), nameof(IsFailed), nameof(CanLoad))]
    public partial UpdateState State { get; set; }

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(MergeText))]
    public partial bool IsMerged { get; set; }

    /// <summary>True for a file that has to be merged with others.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(MergeText))]
    public partial bool IsPiece { get; set; }

    public bool IsLoaded => State == UpdateState.Loaded;

    public bool IsFailed => State == UpdateState.Failed;

    public bool CanLoad => Address is not null && State is UpdateState.Waiting or UpdateState.Failed;

    public string StateText => State switch { UpdateState.Loaded => T("Downloaded"), UpdateState.Loading => T("Downloading"), UpdateState.Failed => T("Failed"), _ => T("Not downloaded") };

    public string MergeText => IsMerged ? T("Merged") : IsPiece ? T("Not merged") : "";
}

/// <summary>Finds official game updates on prosperopatches.com, loads their packages and prepares them for the merger.</summary>
public sealed partial class UpdatesTool : ToolViewModel
{
    private readonly HashSet<UntrustedHost> accepted = [];
    private readonly SemaphoreSlim questions = new(1, 1);
    private string sortColumn = "File";
    private bool sortDescending;

    [ObservableProperty]
    public partial string SearchText { get; set; } = "";

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasSearchError))]
    public partial string? SearchError { get; private set; }

    public bool HasSearchError => SearchError is not null;

    [ObservableProperty]
    public partial bool IsSearching { get; private set; }

    /// <summary>Data of the title from the site.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasTitle), nameof(TitleName), nameof(TitleDetails))]
    public partial UpdateTitle? Found { get; private set; }

    public bool HasTitle => Found is not null;

    public string TitleName => Found?.Name ?? "";

    public string TitleDetails => Found is { } t ? ListOf([t.TitleId, T(t.Region), t.Publisher, t.ContentId]) : "";

    [ObservableProperty]
    public partial Bitmap? Cover { get; private set; }

    /// <summary>The page in the web view.</summary>
    [ObservableProperty]
    public partial Uri? PageAddress { get; private set; }

    /// <summary>0: site, 1: downloads.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsSitePage))]
    public partial int Page { get; set; }

    public bool IsSitePage => Page == 0;

    public ObservableCollection<UpdateItem> Items { get; } = [];

    public ObservableCollection<UpdateItem> SelectedItems { get; } = [];

    public string DownloadsLabel => Items.Count(i => i.CanLoad) is > 0 and var waiting ? T(waiting, $"Downloads ({waiting} new)", $"Downloads ({waiting} new)") : T("Downloads");

    public bool HasItems => Items.Count > 0;

    public bool HasSelection => SelectedItems.Count > 0;

    /// <summary>Starts a download as soon as its button is clicked on the site. Otherwise it waits in the list.</summary>
    [ObservableProperty]
    public partial bool LoadAtOnce { get; set; }

    [ObservableProperty]
    public partial string PastedText { get; set; } = "";

    /// <summary>What happened last, shown below the site.</summary>
    [ObservableProperty]
    public partial string Message { get; private set; } = T("Click a download button on the page. Its package appears in the Downloads list.");

    public UpdatesTool()
    {
        SelectedItems.CollectionChanged += (_, _) => OnPropertyChanged(nameof(HasSelection));
        Items.CollectionChanged += (_, _) => { OnPropertyChanged(nameof(DownloadsLabel)); OnPropertyChanged(nameof(HasItems)); };
    }

    public override void OnShown() => _ = ScanAsync();

    /// <summary>Takes a title ID, a game folder or a package and looks for its updates. PKG files of updates are listed.</summary>
    public override void UseFiles(IReadOnlyList<string> files)
    {
        string first = files[0], id = first.Trim();
        if (UpdateBlocker.IsTitleId(id.ToUpperInvariant())) { Search(id); return; }
        _ = UseFileAsync(first);
    }

    /// <summary>Looks for the updates of a title.</summary>
    public void Search(string titleId)
    {
        SearchText = titleId;
        SearchCommand.Execute(null);
    }

    [RelayCommand]
    private async Task SearchAsync()
    {
        string id = SearchText.Trim().ToUpperInvariant();
        SearchError = UpdateBlocker.IsTitleId(id) ? null : T("Enter a title ID with four letters and five digits, for example PPSA01650.");
        if (SearchError is not null) return;
        IsSearching = true;
        (Found, Cover) = (null, null);
        try
        {
            var title = await Task.Run(() => UpdateSite.FindAsync(id, CancellationToken.None));
            if (title is null) { SearchError = T($"The site does not know {id}. Only PS5 titles are listed there."); return; }
            Found = title;
            Page = 0;
            PageAddress = UpdateSite.PageOf(id);
            if (title.CoverUrl is { } cover && await CoverCache.GetAsync([cover], CancellationToken.None) is { } data) Cover = new Bitmap(new MemoryStream(data));
        }
        catch (Exception ex) when (ex is HttpRequestException or OperationCanceledException or IOException)
        {
            AppLog.Error($"The updates of {id} could not be looked up", ex);
            SearchError = T($"The site does not answer. {UserException.Describe(ex)}");
        }
        catch (Exception ex) when (ex is ArgumentException or InvalidOperationException) { AppLog.Error("The cover could not be shown", ex); }
        finally { IsSearching = false; }
    }

    [RelayCommand]
    private void OpenInBrowser()
    {
        string id = SearchText.Trim().ToUpperInvariant();
        SystemOpen.Url(UpdateBlocker.IsTitleId(id) ? UpdateSite.PageOf(id).AbsoluteUri : UpdateSite.Address);
    }

    /// <summary>Takes over a package address from the web view, the clipboard or a dropped link.</summary>
    /// <returns>False when the address is no package.</returns>
    public bool AddAddress(Uri address)
    {
        if (!UpdateSite.IsPackage(address)) return false;
        string name = FileNames.Clean(Uri.UnescapeDataString(address.Segments[^1]), "update.pkg");
        if (Items.FirstOrDefault(i => i.FileName.Equals(name, StringComparison.OrdinalIgnoreCase)) is { } known)
        {
            Message = T($"{name} is already in the list.");
            if (LoadAtOnce && known.CanLoad) _ = LoadAsync(known);
            return true;
        }
        var item = new UpdateItem(name, address, null, Found?.TitleId ?? "");
        Insert(item);
        Message = T($"{name} is in the Downloads list now.");
        _ = LoadAtOnce ? LoadAsync(item) : MeasureAsync(item);
        return true;
    }

    /// <summary>Adds all package addresses of a text.</summary>
    public int AddText(string text)
    {
        int count = 0;
        foreach (Match match in WebAddress().Matches(text))
            if (Uri.TryCreate(match.Value, UriKind.Absolute, out var address) && AddAddress(address)) count++;
        return count;
    }

    [RelayCommand]
    private void AddPasted()
    {
        if (AddText(PastedText) > 0) PastedText = "";
        else AppHost.Toasts.Error(T("The text contains no address of a .pkg file."));
    }

    /// <summary>Loads the selected packages, or all that are new when nothing is selected.</summary>
    [RelayCommand]
    private async Task DownloadAsync()
    {
        var chosen = (HasSelection ? SelectedItems.AsEnumerable() : Items).Where(i => i.CanLoad).ToList();
        if (chosen.Count == 0) { AppHost.Toasts.Info(T("The selected packages are already downloaded.")); return; }
        await Task.WhenAll(chosen.Select(LoadAsync));
    }

    [RelayCommand]
    private Task DownloadItemAsync(UpdateItem item) => LoadAsync(item);

    /// <summary>Collects the pieces of the selected update and opens the merger with them.</summary>
    [RelayCommand]
    private async Task MergeAsync()
    {
        if (SelectedItems.FirstOrDefault() is not { } item) return;
        if (item is not { IsPiece: true, Package: { } package, FilePath: { } path })
        {
            Result = new ToolResult(item.IsMerged ? T($"{item.FileName} is already merged.") : T("Choose a downloaded part of the update, for example the last one with _sc.pkg.")) { IsError = true };
            return;
        }
        if (Items.Any(i => i.State == UpdateState.Loading && i.Package?.Set == package.Set)) { Result = new ToolResult(T("Wait until all parts of this update are downloaded.")) { IsError = true }; return; }
        if (item.IsMerged && !await AppHost.Dialogs.ConfirmAsync(T("Merge again"), T($"{package.MergedName} already exists."), T("Merge again"))) return;
        IReadOnlyList<string> pieces = [];
        var result = await RunJobAsync(T("Prepare the update"), operation =>
        {
            operation.Begin(T("Collecting the parts"));
            pieces = UpdatePackage.PrepareMerge(path);
            return Task.FromResult<ToolResult?>(new ToolResult(T(pieces.Count, $"{pieces.Count} part is ready to be merged.", $"{pieces.Count} parts are ready to be merged.")) { OutputPath = Path.GetDirectoryName(pieces[0]) });
        });
        await ScanAsync();
        if (result is not null && AppHost.Tools.Find("pkg.merger") is not null) AppHost.Navigator.OpenTool("pkg.merger", pieces);
    }

    [RelayCommand]
    private async Task DeleteAsync()
    {
        var chosen = SelectedItems.ToList();
        if (chosen.Count == 0) return;
        var files = chosen.Select(i => i.FilePath).OfType<string>().ToList();
        string text = files.Count == 1 ? T($"{files[0]} will be deleted from this computer.") : T(files.Count, $"{files.Count} file will be deleted from this computer.", $"{files.Count} files will be deleted from this computer.");
        if (files.Count > 0 && !await AppHost.Dialogs.ConfirmAsync(T("Delete packages"), text, T("Delete"), dangerous: true, details: files.Count > 1 ? string.Join("\n", files) : null)) return;
        foreach (var item in chosen)
        {
            if (item.State == UpdateState.Loading) { AppHost.Toasts.Error(T($"{item.FileName} is being downloaded. Cancel it on the Activity page first.")); continue; }
            try
            {
                if (item.FilePath is { } path) File.Delete(path);
                Items.Remove(item);
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { AppHost.Toasts.Error(T($"{item.FileName} could not be deleted. {UserException.Describe(ex)}")); }
        }
    }

    [RelayCommand]
    private void ShowFile()
    {
        if (SelectedItems.FirstOrDefault(i => i.FilePath is not null) is { FilePath: { } path }) SystemOpen.Reveal(path);
        else SystemOpen.Folder(AppHost.Settings.EffectiveDownloadFolder);
    }

    [RelayCommand]
    private void Sort(string column)
    {
        sortDescending = column == sortColumn && !sortDescending;
        sortColumn = column;
        var sorted = Sorted(Items);
        Items.Clear();
        foreach (var item in sorted) Items.Add(item);
    }

    private IReadOnlyList<UpdateItem> Sorted(IEnumerable<UpdateItem> items)
    {
        IOrderedEnumerable<UpdateItem> By<T>(Func<UpdateItem, T> key) => sortDescending ? items.OrderByDescending(key) : items.OrderBy(key);
        return [.. (sortColumn switch
        {
            "Title" => By(i => i.TitleId),
            "Size" => By(i => i.Size),
            "State" => By(i => i.State),
            "Merge" => By(i => i.MergeText),
            _ => By(i => i.FileName.ToUpperInvariant()),
        }).ThenBy(i => i.FileName, StringComparer.OrdinalIgnoreCase)];
    }

    /// <summary>Loads one package. A certificate problem is only accepted for the last part of an update, and only after a question.</summary>
    private async Task LoadAsync(UpdateItem item)
    {
        if (!item.CanLoad || item.Address is not { } address) return;
        item.State = UpdateState.Loading;
        try
        {
            HttpClient? client = null;
            if (item.Package is { IsSource: true } && await Task.Run(() => UntrustedHost.FindAsync(address)) is { } server)
            {
                if (!await IsAcceptedAsync(server, item.FileName)) { item.State = UpdateState.Waiting; return; }
                client = server.Client;
            }
            var result = await AppHost.Downloads.StartAsync(new DownloadRequest(address.AbsoluteUri, item.FileName) { FileName = item.FileName, Client = client });
            item.State = result.Outcome switch { DownloadOutcome.Completed => UpdateState.Loaded, DownloadOutcome.Failed => UpdateState.Failed, _ => UpdateState.Waiting };
            if (result.Path is not { } path) return;
            item.FilePath = path;
            item.Size = ByteSize.OfFile(path);
            item.IsPiece = item.Package?.IsPiece(path) == true;
        }
        catch (Exception ex)
        {
            item.State = UpdateState.Failed;
            AppLog.Error($"{item.FileName} could not be loaded", ex);
            AppHost.Toasts.Error(Titled(item.FileName, UserException.Describe(ex)));
        }
        finally { OnPropertyChanged(nameof(DownloadsLabel)); }
    }

    /// <summary>Asks once for each certificate. When several downloads need an answer, one question comes after the other.</summary>
    private async Task<bool> IsAcceptedAsync(UntrustedHost server, string fileName)
    {
        await questions.WaitAsync();
        try
        {
            if (accepted.Contains(server)) return true;
            string text = T($"{fileName} comes from {server.Host}. The system cannot check who runs this server, so the file could be changed on its way. This is a known problem of the server for the last part of an update.");
            return await AppHost.Dialogs.ConfirmAsync(T("The certificate is not trusted"), text, T($"Download from {server.Host}")) && accepted.Add(server);
        }
        finally { questions.Release(); }
    }

    /// <summary>Asks the server for the size, so it is known before the download.</summary>
    private static async Task MeasureAsync(UpdateItem item)
    {
        try { item.Size = (await Task.Run(() => new FileDownload().ProbeAsync(item.Address!, CancellationToken.None))).Size ?? 0; }
        catch (Exception ex) when (ex is HttpRequestException or UserException or IOException or OperationCanceledException) { AppLog.Info($"The size of {item.FileName} is unknown: {ex.Message}"); }
    }

    /// <summary>Lists the update packages of the download folder and looks which updates are merged.</summary>
    private async Task ScanAsync()
    {
        string folder = AppHost.Settings.EffectiveDownloadFolder;
        IReadOnlyList<(UpdatePackage Package, FileInfo File)> files;
        HashSet<string> pieces;
        try
        {
            (files, pieces) = await Task.Run(() =>
            {
                var all = UpdatePackage.Find(folder, CancellationToken.None);
                return (all, all.Where(f => f.Package.IsPiece(f.File.FullName)).Select(f => f.File.FullName).ToHashSet());
            });
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { AppLog.Error($"{folder} could not be searched", ex); return; }

        foreach (var gone in Items.Where(i => i.IsLoaded && !files.Any(f => f.File.FullName == i.FilePath)).ToList())
        {
            if (gone.FilePath is { } path && File.Exists(path)) continue;
            Items.Remove(gone);
        }
        foreach (var (package, file) in files)
        {
            if (Items.Any(i => i.FilePath == file.FullName)) continue;
            if (Items.FirstOrDefault(i => i.FilePath is null && i.State != UpdateState.Loading && i.FileName.Equals(package.FileName, StringComparison.OrdinalIgnoreCase)) is { } listed)
            {
                (listed.FilePath, listed.Size, listed.State) = (file.FullName, file.Size, UpdateState.Loaded);
                continue;
            }
            Insert(new UpdateItem(package.FileName, null, file.FullName, package.TitleId) { Size = file.Size });
        }
        var merged = files.Where(f => f.Package.IsMerged).Select(f => f.Package.Set).ToHashSet(StringComparer.OrdinalIgnoreCase);
        foreach (var item in Items)
        {
            item.IsMerged = item.Package is { } package && merged.Contains(package.Set);
            if (item.FilePath is { } path) item.IsPiece = pieces.Contains(path);
        }
        OnPropertyChanged(nameof(DownloadsLabel));
    }

    private void Insert(UpdateItem item)
    {
        var sorted = Sorted(Items.Append(item)).ToList();
        Items.Insert(sorted.IndexOf(item), item);
    }

    private async Task UseFileAsync(string path)
    {
        string? id = null;
        try
        {
            id = await Task.Run(() =>
            {
                if (Directory.Exists(path)) return Ps5ParamInfo.Parse(File.ReadAllText(Path.Combine(path, "sce_sys", "param.json"))).TitleId;
                using var package = Ps5Package.Open(path);
                return package.TitleId;
            });
        }
        catch (Exception ex) when (ex is UserException or IOException or UnauthorizedAccessException) { AppLog.Error($"{path} has no title ID", ex); }
        if (id is not null && UpdateBlocker.IsTitleId(id)) Search(id);
        else AppHost.Toasts.Error(T($"{Path.GetFileName(path)} has no PS5 title ID."));
    }

    [GeneratedRegex(@"https?://[^\s""'<>]+", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant)]
    private static partial Regex WebAddress();
}
