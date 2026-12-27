using System.Collections.ObjectModel;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Ps3;
using PSMultiTools.Services;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Ps3;

/// <summary>A folder in a list.</summary>
public sealed record NetFolder(string Path)
{
    public bool IsMissing { get; } = !Directory.Exists(Path);
}

/// <summary>One of the lists: folders whose content appears as one folder on the PS3.</summary>
public sealed partial class NetFolderList(NetServerContent content) : ObservableObject
{
    public string Name => content.Name;

    public override string ToString() => Name;

    public string Description => content.Description;

    public ObservableCollection<NetFolder> Folders { get; } = [];

    public string CountText => Folders.Count == 0 ? "" : Folders.Count.ToString(System.Globalization.CultureInfo.CurrentCulture);

    public bool IsEmpty => Folders.Count == 0;

    internal void Show(IReadOnlyList<string> folders)
    {
        Folders.Clear();
        foreach (string folder in folders) Folders.Add(new NetFolder(folder));
        OnPropertyChanged(nameof(CountText));
        OnPropertyChanged(nameof(IsEmpty));
    }
}

/// <summary>Edits the folder lists of ps3netsrv.</summary>
public sealed partial class Ps3NetFoldersTool : ToolViewModel
{
    private readonly NetServerFolders files = NetServerFolders.OpenDefault();

    public Ps3NetFoldersTool()
    {
        Lists = [.. NetServerFolders.Contents.Select(c => new NetFolderList(c))];
        Selected = Lists[1];
    }

    public IReadOnlyList<NetFolderList> Lists { get; }

    [ObservableProperty]
    public partial NetFolderList Selected { get; set; }

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasFolder))]
    public partial NetFolder? SelectedFolder { get; set; }

    public bool HasFolder => SelectedFolder is not null;

    public override void OnShown()
    {
        foreach (var list in Lists)
        {
            try { list.Show(files.Load(list.Name)); }
            catch (Exception ex) { ShowError(ex); }
        }
    }

    /// <summary>Adds dropped folders to the selected list.</summary>
    public override void UseFiles(IReadOnlyList<string> paths)
    {
        foreach (string folder in paths.Where(Directory.Exists)) Add(folder);
    }

    [RelayCommand]
    private async Task AddAsync()
    {
        if (await AppHost.Files.OpenFolderAsync(T($"Folder for {Selected.Name}"), $"ps3.folders.{Selected.Name}") is { } folder) Add(folder);
    }

    [RelayCommand]
    private void Remove()
    {
        if (SelectedFolder is { } folder) Save([.. Selected.Folders.Where(f => f != folder).Select(f => f.Path)]);
    }

    [RelayCommand]
    private void Open()
    {
        if (SelectedFolder is not { } folder) return;
        if (Directory.Exists(folder.Path)) SystemOpen.Folder(folder.Path);
        else ShowError(new UserException(T($"{folder.Path} does not exist, or its drive is not connected.")));
    }

    [RelayCommand]
    private static void Share() => AppHost.Navigator.OpenTool("ps3.netsrv", tool => ((Ps3NetServerTool)tool).UseLists());

    private void Add(string folder)
    {
        folder = Path.TrimEndingDirectorySeparator(Path.GetFullPath(folder));
        var comparison = OperatingSystem.IsLinux() ? StringComparison.Ordinal : StringComparison.OrdinalIgnoreCase;
        if (Selected.Folders.Any(f => f.Path.Equals(folder, comparison)))
        {
            AppHost.Toasts.Info(T($"{folder} is already on the list."));
            return;
        }
        Save([.. Selected.Folders.Select(f => f.Path), folder]);
    }

    private void Save(IReadOnlyList<string> folders)
    {
        Result = null;
        try
        {
            files.Save(Selected.Name, folders);
            Selected.Show(folders);
        }
        catch (Exception ex) { ShowError(ex); }
    }
}
