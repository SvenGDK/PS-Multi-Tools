using System.Globalization;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Net;

namespace PSMultiTools.Features.Packages;

/// <summary>A file or folder in one of the two lists.</summary>
public sealed record PaneEntry(string Path, string Name, bool IsFolder, long Size, DateTime Modified)
{
    /// <summary>The line ".." that leads to the parent folder. It is never transferred, renamed or deleted.</summary>
    public bool IsParent { get; init; }

    public bool IsLink { get; init; }

    public string Permissions { get; init; } = "";

    public string Owner { get; init; } = "";

    public string Icon => IsParent ? "Icon.ArrowUp" : IsLink ? "Icon.Link" : IsFolder ? "Icon.Folder" : "Icon.File";

    public bool IsStrong => IsFolder || IsParent;

    public string Type => IsParent ? "" : IsLink ? T("Link") : IsFolder ? T("Folder") : T("File");

    public string SizeText => IsFolder || IsParent ? "" : ByteSize.Format(Size);

    public string ModifiedText => Modified.Year > 1980 ? Modified.ToString("yyyy-MM-dd HH:mm", CultureInfo.InvariantCulture) : "";

    public override string ToString() => Name;

    public static PaneEntry Parent(string path) => new(path, "..", true, 0, default) { IsParent = true };
}

/// <summary>Order of a list. Folders always come first.</summary>
public enum PaneSort
{
    Name,
    Size,
    Modified,
    Type,
    Permissions,
    Owner,
}

/// <summary>A list of files with a current folder: the computer or the console.</summary>
public abstract partial class FilePane : ObservableObject
{
    private readonly List<PaneEntry> selected = [];
    private readonly HashSet<string> marked;
    private IReadOnlyList<PaneEntry> all = [];
    private int request;

    protected FilePane(StringComparer names) => (Names, marked) = (names, new HashSet<string>(names));

    /// <summary>Tells whether names that only differ in upper and lower case are the same.</summary>
    protected StringComparer Names { get; }

    /// <summary>The folder that is shown. It only changes after the new folder could be read.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(CanGoUp))]
    [NotifyCanExecuteChangedFor(nameof(UpCommand))]
    public partial string Path { get; private set; } = "";

    /// <summary>Text of the path field.</summary>
    [ObservableProperty]
    public partial string PathInput { get; set; } = "";

    [ObservableProperty]
    public partial IReadOnlyList<PaneEntry> Entries { get; private set; } = [];

    [ObservableProperty]
    public partial bool IsLoading { get; private set; }

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(StatusText))]
    public partial int SelectedCount { get; private set; }

    [ObservableProperty]
    public partial PaneSort Sort { get; private set; }

    [ObservableProperty]
    public partial bool IsDescending { get; private set; }

    /// <summary>The selected files and folders without the line "..".</summary>
    public IReadOnlyList<PaneEntry> Selected => selected;

    public bool CanGoUp => ParentOf(Path) is not null;

    public string StatusText
    {
        get
        {
            if (selected.Count > 0) return ListOf([T(selected.Count, $"{selected.Count} selected", $"{selected.Count} selected"), .. selected.Any(e => !e.IsFolder) ? [ByteSize.Format(selected.Sum(e => e.Size))] : Array.Empty<string>()]);
            int folders = all.Count(e => e.IsFolder), files = all.Count - folders;
            return ListOf([Counts.Folders(folders), Counts.Files(files)]);
        }
    }

    /// <summary>Called by the view, which knows the selected rows.</summary>
    public void Select(IEnumerable<PaneEntry> entries)
    {
        selected.Clear();
        selected.AddRange(entries.Where(e => !e.IsParent));
        SelectedCount = selected.Count;
        OnPropertyChanged(nameof(StatusText));
        SelectionChanged?.Invoke();
    }

    public event Action? SelectionChanged;

    /// <summary>Raised when a folder could not be read. The old list stays.</summary>
    public event Action<Exception>? Failed;

    /// <summary>
    /// Shows a folder and selects the given paths in it. When it cannot be read the present folder stays.
    /// A newer request replaces one that is still running.
    /// </summary>
    public async Task<bool> GoToAsync(string path, params string[] mark)
    {
        int current = ++request;
        IsLoading = true;
        try
        {
            string target = Clean(path);
            var entries = await ReadAsync(target);
            if (current != request) return false;
            Mark(mark.Length > 0 ? mark : target == Path ? selected.Select(e => e.Path) : [Path]);
            (Path, PathInput, all) = (target, target, entries);
            Select([]);
            Show();
            OnShown();
            return true;
        }
        catch (Exception ex)
        {
            if (current != request) return false;
            PathInput = Path;
            Failed?.Invoke(ex);
            return false;
        }
        finally { if (current == request) IsLoading = false; }
    }

    public bool Contains(string name) => all.Any(e => Names.Equals(e.Name, name));

    /// <summary>True for entries the view selects in a new list: what was selected before, the folder that was left or what was changed.</summary>
    public bool IsMarked(PaneEntry entry) => !entry.IsParent && marked.Contains(entry.Path);

    /// <summary>Opens a folder. Returns false for files, which the page handles.</summary>
    public async Task<bool> OpenAsync(PaneEntry entry)
    {
        if (!entry.IsFolder && !(entry.IsLink && await LeadsToFolderAsync(entry))) return false;
        await GoToAsync(entry.Path);
        return true;
    }

    /// <summary>Checks a link that is not known as folder.</summary>
    protected virtual Task<bool> LeadsToFolderAsync(PaneEntry link) => Task.FromResult(false);

    protected abstract Task<IReadOnlyList<PaneEntry>> ReadAsync(string path);

    /// <summary>The parent folder, or null at the top.</summary>
    protected abstract string? ParentOf(string path);

    protected abstract string Clean(string path);

    /// <summary>The path in a typed text. Names can end with a space, but around a text it only comes from copying.</summary>
    protected virtual string FromInput(string text) => text.Trim();

    protected virtual void OnShown() { }

    /// <summary>Clears the list. The answer of a running request is dropped.</summary>
    protected void Empty()
    {
        request++;
        IsLoading = false;
        (Path, PathInput, all) = ("", "", []);
        Select([]);
        Entries = [];
    }

    private void Mark(IEnumerable<string> paths)
    {
        marked.Clear();
        marked.UnionWith(paths);
    }

    private void Show()
    {
        var ordered = all.OrderByDescending(e => e.IsFolder);
        ordered = (Sort, IsDescending) switch
        {
            (PaneSort.Size, false) => ordered.ThenBy(e => e.Size),
            (PaneSort.Size, true) => ordered.ThenByDescending(e => e.Size),
            (PaneSort.Modified, false) => ordered.ThenBy(e => e.Modified),
            (PaneSort.Modified, true) => ordered.ThenByDescending(e => e.Modified),
            (PaneSort.Type, false) => ordered.ThenBy(e => System.IO.Path.GetExtension(e.Name), StringComparer.OrdinalIgnoreCase),
            (PaneSort.Type, true) => ordered.ThenByDescending(e => System.IO.Path.GetExtension(e.Name), StringComparer.OrdinalIgnoreCase),
            (PaneSort.Permissions, false) => ordered.ThenBy(e => e.Permissions, StringComparer.Ordinal),
            (PaneSort.Permissions, true) => ordered.ThenByDescending(e => e.Permissions, StringComparer.Ordinal),
            (PaneSort.Owner, false) => ordered.ThenBy(e => e.Owner, StringComparer.Ordinal),
            (PaneSort.Owner, true) => ordered.ThenByDescending(e => e.Owner, StringComparer.Ordinal),
            (_, true) => ordered.ThenByDescending(e => e.Name, StringComparer.CurrentCultureIgnoreCase),
            _ => ordered,
        };
        var sorted = ordered.ThenBy(e => e.Name, StringComparer.CurrentCultureIgnoreCase);
        Entries = ParentOf(Path) is { } parent ? [PaneEntry.Parent(parent), .. sorted] : [.. sorted];
        OnPropertyChanged(nameof(StatusText));
    }

    [RelayCommand(CanExecute = nameof(CanGoUp))]
    private Task UpAsync() => ParentOf(Path) is { } parent ? GoToAsync(parent) : Task.CompletedTask;

    [RelayCommand]
    public Task RefreshAsync() => GoToAsync(Path);

    [RelayCommand]
    private Task GoAsync() => GoToAsync(PathInput == Path ? Path : FromInput(PathInput));

    [RelayCommand]
    private void SortBy(PaneSort sort)
    {
        IsDescending = Sort == sort && !IsDescending;
        Sort = sort;
        Mark(selected.Select(e => e.Path));
        Show();
    }
}

/// <summary>Files of this computer. The empty path is the list of drives on Windows.</summary>
public sealed class LocalPane() : FilePane(OperatingSystem.IsWindows() ? StringComparer.OrdinalIgnoreCase : StringComparer.Ordinal)
{
    private const string SettingsKey = "ftp.local";
    private static readonly EnumerationOptions Options = new() { IgnoreInaccessible = true, AttributesToSkip = FileAttributes.System };

    /// <summary>Shows the folder of the last time, or the download folder.</summary>
    public async Task ShowFirstAsync()
    {
        string? last = AppHost.Settings.Values.GetValueOrDefault(SettingsKey);
        // An old network path can take a while.
        bool exists = last is not null && await Task.Run(() => Directory.Exists(last));
        await GoToAsync(exists ? last! : AppHost.Settings.EffectiveDownloadFolder);
    }

    protected override Task<IReadOnlyList<PaneEntry>> ReadAsync(string path) => Task.Run<IReadOnlyList<PaneEntry>>(() =>
    {
        if (path.Length == 0) return [.. DriveInfo.GetDrives().Where(d => d.IsReady).Select(d => new PaneEntry(d.RootDirectory.FullName, d.Name, true, 0, default))];
        var folder = new DirectoryInfo(path);
        if (!folder.Exists) throw new UserException(T($"The folder {path} does not exist."));
        return [.. folder.EnumerateFileSystemInfos("*", Options).Select(i => new PaneEntry(i.FullName, i.Name, i is DirectoryInfo, i is FileInfo file ? file.Size : 0, i.LastWriteTime) { IsLink = i.Attributes.HasFlag(FileAttributes.ReparsePoint) && i.LinkTarget is not null })];
    });

    protected override string? ParentOf(string path)
    {
        if (path.Length == 0) return null;
        return System.IO.Path.GetDirectoryName(System.IO.Path.TrimEndingDirectorySeparator(path)) ?? (OperatingSystem.IsWindows() ? "" : null);
    }

    protected override string Clean(string path)
    {
        if (path.Length == 0) return OperatingSystem.IsWindows() ? "" : "/";
        if (!System.IO.Path.IsPathFullyQualified(path)) throw new UserException(T("Enter the full path of a folder."));
        return System.IO.Path.GetFullPath(path);
    }

    protected override string FromInput(string text) => FileNames.FromInput(text);

    protected override void OnShown()
    {
        if (Path.Length > 0 && AppHost.Settings.Values.GetValueOrDefault(SettingsKey) != Path) AppHost.SettingsStore.Update(s => s.Values[SettingsKey] = Path);
    }
}

/// <summary>Files of the console.</summary>
public sealed class RemotePane() : FilePane(StringComparer.Ordinal)
{
    private ConsoleFtp? connection;

    /// <summary>Shows the files of a connection, or nothing after it was closed.</summary>
    public void Attach(ConsoleFtp? ftp)
    {
        connection = ftp;
        if (ftp is null) Empty();
    }

    protected override async Task<IReadOnlyList<PaneEntry>> ReadAsync(string path)
    {
        if (connection is not { } ftp) throw new UserException(T("Connect to the console first."));
        var entries = await Task.Run(() => ftp.ListAsync(path, CancellationToken.None, withRights: true));
        return [.. entries.Select(e => new PaneEntry(e.Path, e.Name, e.IsFolder, e.Size, e.Modified) { IsLink = e.IsLink, Permissions = e.Mode is { } mode ? mode.ToString("000", CultureInfo.InvariantCulture) : "", Owner = e.Owner })];
    }

    /// <summary>Only the server knows it. The list of a file is refused, or it holds just this file.</summary>
    protected override async Task<bool> LeadsToFolderAsync(PaneEntry link)
    {
        try { return await ReadAsync(link.Path) is not [{ IsFolder: false } only] || only.Name != link.Name; }
        catch (UserException) { return false; }
    }

    protected override string? ParentOf(string path) => connection is null || RemotePath.Clean(path) == "/" ? null : RemotePath.FolderOf(path);

    protected override string Clean(string path) => RemotePath.Clean(path);
}
