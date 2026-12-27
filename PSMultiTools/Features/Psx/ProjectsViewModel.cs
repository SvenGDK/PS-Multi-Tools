using System.Collections.ObjectModel;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Psx;
using PSMultiTools.Core.Psx.Drives;
using PSMultiTools.Core.Psx.Projects;
using PSMultiTools.Services;

namespace PSMultiTools.Features.Psx;

/// <summary>A filter button above the list of projects.</summary>
public sealed partial class ProjectFilter(string label, Func<ProjectEntry, bool> matches) : ObservableObject
{
    public string Label => label;

    public bool Matches(ProjectEntry entry) => matches(entry);

    [ObservableProperty]
    public partial bool IsSelected { get; set; }
}

/// <summary>The first tab of the PSX page: the connected drive and all projects.</summary>
public sealed partial class ProjectsViewModel : ObservableObject
{
    private IReadOnlyList<ProjectEntry> all = [];
    private IReadOnlyList<BrokenProject> broken = [];
    private bool isLoaded;
    private int loadNumber;

    public ProjectsViewModel()
    {
        Filter = Filters[0];
        Filter.IsSelected = true;
        PsxProjects.Changed.Listen(this, static (page, changed) => { if (page.isLoaded) _ = page.ReloadAsync(); });
        Session.Listen(this, static (page, name) =>
        {
            if (name == nameof(PsxSession.Table)) foreach (var entry in page.all) entry.Update(page.Session.Table);
            page.NotifyCommands();
        });
    }

    public PsxSession Session => PsxSession.Current;

    public IReadOnlyList<ProjectFilter> Filters { get; } =
    [
        new(T("All"), _ => true), new(T("Homebrew"), e => e.Project.Kind == PsxProjectKind.Homebrew), new(T("PS1 games"), e => e.Project.Kind == PsxProjectKind.Ps1Game),
        new(T("PS2 games"), e => e.Project.Kind == PsxProjectKind.Ps2Game), new(T("Prepared", "several projects"), e => e.IsPrepared),
    ];

    public ObservableCollection<ProjectEntry> Visible { get; } = [];

    [ObservableProperty]
    public partial ProjectFilter Filter { get; private set; }

    [ObservableProperty]
    public partial string Search { get; set; } = "";

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasSelection))]
    [NotifyCanExecuteChangedFor(nameof(PrepareCommand), nameof(InstallCommand), nameof(RemoveCommand))]
    public partial ProjectEntry? Selected { get; set; }

    public bool HasSelection => Selected is not null;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasNoHits))]
    public partial bool IsEmpty { get; private set; }

    public bool HasNoHits => !IsEmpty && isLoaded && Visible.Count == 0;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasBroken))]
    public partial string Broken { get; private set; } = "";

    public bool HasBroken => Broken.Length > 0;

    public string Folder => PsxProjects.Store.Folder;

    /// <summary>Reads the projects when the tab is shown for the first time.</summary>
    public void OnShown()
    {
        if (!isLoaded) _ = ReloadAsync();
    }

    partial void OnSearchChanged(string value) => ShowMatches();

    [RelayCommand]
    public async Task ReloadAsync()
    {
        int number = ++loadNumber;
        try
        {
            var store = PsxProjects.Store;
            var (entries, failed) = await Task.Run(() =>
            {
                var (projects, unreadable) = store.Load();
                return (projects.Select(ProjectEntry.Create).ToList(), unreadable);
            });
            // A newer call has the better result.
            if (number != loadNumber) return;
            foreach (var entry in entries) entry.Update(Session.Table);
            string? selected = Selected?.Project.File;
            (all, broken) = (entries, failed);
            isLoaded = true;
            Broken = failed.Count == 0 ? "" : T(failed.Count, $"{failed.Count} project file could not be read.", $"{failed.Count} project files could not be read.");
            IsEmpty = entries.Count == 0;
            ShowMatches(selected);
            OnPropertyChanged(nameof(Folder));
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { await AppHost.Dialogs.ErrorAsync(T("Projects not loaded"), ex); }
    }

    [RelayCommand]
    private void SelectFilter(ProjectFilter filter)
    {
        foreach (var option in Filters) option.IsSelected = ReferenceEquals(option, filter);
        Filter = filter;
        ShowMatches();
    }

    [RelayCommand]
    private static void NewProject(string kind) => AppHost.Navigator.OpenTool(PsxProjects.EditorOf(Enum.Parse<PsxProjectKind>(kind)), page => ((ProjectTool)page).StartNew());

    [RelayCommand]
    private void Edit() => PsxProjects.Edit(Selected!.Project);

    private bool CanPrepare => Selected is { HasProblem: false };

    [RelayCommand(CanExecute = nameof(CanPrepare))]
    private Task PrepareAsync() => PsxProjects.PrepareAsync(Selected!.Project);

    private bool CanInstall => Selected is { IsPrepared: true };

    [RelayCommand(CanExecute = nameof(CanInstall))]
    private void Install() => PsxProjects.OpenInstaller(Selected!.Project);

    private bool CanRemove => Selected is { IsInstalled: true } && Session.CanWork;

    /// <summary>Deletes the partitions of the project from the drive.</summary>
    [RelayCommand(CanExecute = nameof(CanRemove))]
    private async Task RemoveAsync()
    {
        if (Selected is { Partition: { } partition } entry) await DriveActions.RemoveProjectAsync(entry.Name, partition);
    }

    [RelayCommand]
    private Task DeleteAsync() => PsxProjects.DeleteAsync(Selected!.Project);

    [RelayCommand]
    private void OpenProjectFolder() => SystemOpen.Folder(Selected!.Project.Folder);

    [RelayCommand]
    private void OpenFolder() => SystemOpen.Folder(Folder);

    [RelayCommand]
    private static async Task ChangeFolderAsync()
    {
        if (await AppHost.Files.OpenFolderAsync(T("Folder for projects"), "psx.projects") is { } folder) PsxProjects.UseFolder(folder);
    }

    [RelayCommand]
    private Task ShowBrokenAsync() => AppHost.Dialogs.MessageAsync(T("Projects that could not be read"), T("These files are not complete projects. Delete them, or create the projects again."), string.Join("\n\n", broken.Select(b => $"{b.File}\n{b.Reason}")));

    private void ShowMatches(string? selectedFile = null)
    {
        selectedFile ??= Selected?.Project.File;
        string search = Search.Trim();
        var matches = all.Where(e => Filter.Matches(e) && (search.Length == 0 || Contains($"{e.Name} {e.Title} {e.Project.Id}", search))).ToList();
        Visible.Clear();
        foreach (var entry in matches) Visible.Add(entry);
        Selected = matches.FirstOrDefault(e => e.Project.File == selectedFile) ?? matches.FirstOrDefault();
        OnPropertyChanged(nameof(HasNoHits));
    }

    private void NotifyCommands()
    {
        InstallCommand.NotifyCanExecuteChanged();
        RemoveCommand.NotifyCanExecuteChanged();
    }
}

/// <summary>Jobs on the drive that several pages start.</summary>
internal static class DriveActions
{
    /// <summary>Asks and deletes the partitions of an installed project: the visible one and the hidden game.</summary>
    public static async Task<bool> RemoveProjectAsync(string name, string partition)
    {
        var session = PsxSession.Current;
        if (session.Drive is not { } drive || session.Table is not { } table) return false;
        var partitions = PsxInstaller.PartitionsOf(table, partition).Select(n => table.Find(n)).OfType<ApaPartition>().ToList();
        return partitions.Count > 0 && await DriveConfirmDialog.DeleteAsync(drive, partitions) && await DeleteAsync(T($"Remove {name}"), partitions);
    }

    /// <summary>Deletes partitions that the user has confirmed.</summary>
    public static async Task<bool> DeleteAsync(string title, IReadOnlyList<ApaPartition> partitions)
    {
        bool done = await RunAsync(title, "Icon.Trash", async (installer, operation) => await installer.RemoveAsync([.. partitions.Select(p => p.Name)], operation));
        if (done) AppHost.Toasts.Success(partitions.Count == 1 ? T($"{partitions[0].Name} was deleted.") : T(partitions.Count, $"{partitions.Count} partition was deleted.", $"{partitions.Count} partitions were deleted."));
        return done;
    }

    /// <summary>Runs a short job on the drive with a message when it fails.</summary>
    public static async Task<bool> RunAsync(string title, string icon, Func<PsxInstaller, Operation, Task> work)
    {
        var session = PsxSession.Current;
        var item = new ActivityItem { Title = title, Icon = icon, Detail = session.Drive?.Label ?? "" };
        bool done = await AppHost.Activity.RunAsync(item, operation => session.UseAsync<string?>(title, changes: true, async (host, drive, _) =>
        {
            await work(new PsxInstaller(host, drive), operation).ConfigureAwait(false);
            return null;
        }), notify: false);
        if (!done && item.IsFailed) await AppHost.Dialogs.MessageAsync(T($"{title}: failed"), item.Status);
        return done;
    }
}
