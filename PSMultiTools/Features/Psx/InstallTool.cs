using System.Collections.ObjectModel;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Psx;
using PSMultiTools.Core.Psx.Drives;
using PSMultiTools.Core.Psx.Projects;
using PSMultiTools.Tools;
using PSMultiTools.Services;

namespace PSMultiTools.Features.Psx;

/// <summary>A partition the installation creates or has created.</summary>
public sealed record PlanRow(string Name, string Size, string Purpose);

/// <summary>Installs a prepared project on the drive of the console, updates or removes it.</summary>
public sealed partial class InstallTool : ToolViewModel
{
    private InstallPlan? plan;
    private string? wanted;
    private int planNumber;
    private bool isLoaded;
    private int loads;

    public InstallTool()
    {
        PsxProjects.Changed.Listen(this, static (page, changed) => { if (page is { isLoaded: true, IsIdle: true }) _ = page.ReloadAsync(); });
        Session.Listen(this, static (page, name) =>
        {
            if (name == nameof(PsxSession.Table)) page.UpdateState();
            page.NotifyCommands();
        });
        PropertyChanged += (_, e) => { if (e.PropertyName == nameof(IsBusy)) NotifyCommands(); };
    }

    public PsxSession Session => PsxSession.Current;

    /// <summary>All prepared projects.</summary>
    public ObservableCollection<ProjectEntry> Projects { get; } = [];

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasSelection))]
    public partial ProjectEntry? Selected { get; set; }

    public bool HasSelection => Selected is not null;

    [ObservableProperty]
    public partial bool HasNoProjects { get; private set; }

    /// <summary>Name of the partition for the menu.</summary>
    [ObservableProperty]
    public partial string Partition { get; set; } = "";

    /// <summary>The names of PS2 games follow from ID and title, because the launcher finds the game by them.</summary>
    public bool CanRename => Selected is { IsInstalled: false, Project.Kind: not PsxProjectKind.Ps2Game };

    public bool HasFixedName => Selected is { IsInstalled: false, Project.Kind: PsxProjectKind.Ps2Game };

    public ObservableCollection<PlanRow> Rows { get; } = [];

    /// <summary>Why the project cannot be installed, or null.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasProblem))]
    [NotifyCanExecuteChangedFor(nameof(InstallCommand))]
    public partial string? Problem { get; private set; }

    public bool HasProblem => Problem is not null;

    /// <summary>Needed and free space.</summary>
    [ObservableProperty]
    public partial string Space { get; private set; } = "";

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(CanInstallNew))]
    public partial bool IsInstalled { get; private set; }

    public bool CanInstallNew => HasSelection && !IsInstalled;

    /// <summary>Only a part of the project is on the drive, for example after an interrupted installation.</summary>
    public bool IsIncomplete => Selected?.IsIncomplete == true;

    public bool CanUpdate => Selected?.IsUsable == true;

    /// <summary>Also writes discs of PS1 games again that have the same size as before.</summary>
    [ObservableProperty]
    public partial bool WithDiscs { get; set; }

    public bool HasDiscs => Selected is { IsUsable: true, Project.Kind: PsxProjectKind.Ps1Game };

    /// <summary>Selects a project, for example after it was prepared.</summary>
    public void Show(string projectFile)
    {
        wanted = projectFile;
        Result = null;
        // Nothing can be installed before the wanted project is on the page.
        if (Selected?.Project.File != projectFile) Selected = null;
        _ = ReloadAsync();
    }

    public override void OnShown()
    {
        if (!isLoaded) _ = ReloadAsync();
    }

    public override void UseFiles(IReadOnlyList<string> files) => Show(files[0]);

    partial void OnSelectedChanged(ProjectEntry? value) => UpdateState();

    partial void OnPartitionChanged(string value) => _ = PlanAsync();

    [RelayCommand]
    private async Task ReloadAsync()
    {
        isLoaded = true;
        int load = ++loads;
        var entries = await Task.Run(() => PsxProjects.Store.Load().Projects.Where(ProjectPreparer.IsPrepared).Select(ProjectEntry.Create).ToList());
        // A newer request decides what the page shows.
        if (load != loads) return;
        string? file = wanted ?? Selected?.Project.File;
        wanted = null;
        Projects.Clear();
        foreach (var entry in entries) { entry.Update(Session.Table); Projects.Add(entry); }
        HasNoProjects = entries.Count == 0;
        Selected = entries.FirstOrDefault(e => e.Project.File == file) ?? entries.FirstOrDefault();
    }

    private bool CanStartInstall => IsIdle && Session.CanWork && plan is not null && Problem is null && !IsInstalled;

    [RelayCommand(CanExecute = nameof(CanStartInstall))]
    private async Task InstallAsync()
    {
        if (Selected is not { } entry || plan is not { } current || Session.Drive is not { } drive) return;
        string text = Rows.Count == 1 ? T($"Install {entry.Name} on the drive {drive.Label}? A new partition will be created. Everything else on the drive stays as it is.")
            : T($"Install {entry.Name} on the drive {drive.Label}? Two new partitions will be created. Everything else on the drive stays as it is.");
        if (!await AppHost.Dialogs.ConfirmAsync(T("Install project"), text, T("Install"), details: string.Join("\n", Rows.Select(r => $"{r.Name}  {r.Size}")))) return;
        await RunOnDriveAsync(T($"Install {entry.Name}"), async (installer, operation) =>
        {
            await installer.InstallAsync(current, operation).ConfigureAwait(false);
            return T($"{entry.Name} was installed as {current.Partition}.");
        });
        // Games start with programs that are not part of the project.
        if (Result is { IsSuccess: true } done && entry.Project.Kind != PsxProjectKind.Homebrew)
            Result = done with { Actions = [new ResultAction(entry.Project.Kind == PsxProjectKind.Ps1Game ? T("Check files for POPS") : T("Check files for OPL"), () => AppHost.Navigator.OpenTool("psx.partitions", page => ((PartitionsTool)page).Section = 2))] };
    }

    private bool CanChangeInstalled => IsIdle && Session.CanWork && IsInstalled;

    private bool CanStartUpdate => CanChangeInstalled && CanUpdate;

    [RelayCommand(CanExecute = nameof(CanStartUpdate))]
    private async Task UpdateAsync()
    {
        if (Selected is not { Partition: { } partition } entry || Session.Drive is not { } drive) return;
        if (!await AppHost.Dialogs.ConfirmAsync(T("Update project"), T($"Write the texts, pictures and program of {entry.Name} to {partition} on the drive {drive.Label} again? Files that are no longer part of the project will be deleted there."), T("Update", "button"))) return;
        bool withDiscs = WithDiscs && HasDiscs;
        await RunOnDriveAsync(T($"Update {entry.Name}"), async (installer, operation) =>
        {
            await installer.UpdateAsync(entry.Project, partition, withDiscs, operation).ConfigureAwait(false);
            return T($"{entry.Name} is up to date on the drive.");
        });
    }

    [RelayCommand(CanExecute = nameof(CanChangeInstalled))]
    private async Task RemoveAsync()
    {
        if (Selected is not { Partition: { } partition } entry || Session.Drive is not { } drive || Session.Table is not { } table) return;
        var names = PsxInstaller.PartitionsOf(table, partition);
        if (!await DriveConfirmDialog.DeleteAsync(drive, [.. names.Select(table.Find).OfType<ApaPartition>()])) return;
        await RunOnDriveAsync(T($"Remove {entry.Name}"), async (installer, operation) =>
        {
            await installer.RemoveAsync(names, operation).ConfigureAwait(false);
            return T($"{entry.Name} was removed from the drive. The project is still there.");
        });
    }

    /// <summary>Runs a job of the installer. Partitions that stay incomplete after an error can be deleted with one click.</summary>
    private async Task RunOnDriveAsync(string jobTitle, Func<PsxInstaller, Operation, Task<string>> work)
    {
        PsxInstaller? installer = null;
        var result = await RunJobAsync(jobTitle, async operation => new ToolResult(await Session.UseAsync(jobTitle, changes: true, (host, drive, _) => work(installer = new PsxInstaller(host, drive), operation)).ConfigureAwait(false)));
        if (result is null && installer?.Created is { Count: > 0 } created && Result is { } failed)
        {
            string text = failed.IsError ? failed.Message : T("Canceled.");
            Result = failed with
            {
                Message = Sentences(text, T($"Incomplete on the drive: {ListOf(created)}.")),
                Actions = [new ResultAction(created.Count == 1 ? T("Delete incomplete partition") : T("Delete incomplete partitions"), () => _ = CleanUpAsync(created))],
            };
        }
        else if (result is null && Result is { IsError: false }) Result = new ToolResult(T("Canceled. The drive was not changed.")) { IsWarning = true };
        // This page listens, too, and reads the projects again.
        PsxProjects.NotifyChanged();
    }

    private async Task CleanUpAsync(IReadOnlyList<string> names)
    {
        if (Session.Drive is not { } drive || Session.Table is not { } table) { Result = new ToolResult(T("Connect the drive again first.")) { IsError = true }; return; }
        if (!await DriveConfirmDialog.DeleteAsync(drive, [.. names.Select(table.Find).OfType<ApaPartition>()])) return;
        await RunOnDriveAsync(T("Delete incomplete partitions", "name of a running job"), async (installer, operation) =>
        {
            await installer.RemoveAsync(names, operation).ConfigureAwait(false);
            return T("The incomplete partitions were deleted.");
        });
    }

    /// <summary>Shows what is on the drive or what would be created.</summary>
    private void UpdateState()
    {
        foreach (var entry in Projects) entry.Update(Session.Table);
        IsInstalled = Selected?.IsInstalled == true;
        foreach (string property in (string[])[nameof(CanRename), nameof(HasFixedName), nameof(HasDiscs), nameof(CanInstallNew), nameof(IsIncomplete), nameof(CanUpdate)]) OnPropertyChanged(property);
        string suggestion = Selected is { IsInstalled: false } selected ? PsxInstaller.SuggestPartition(selected.Project, selected.Title.Length > 0 ? selected.Title : selected.Name, Session.Table) : "";
        if (Partition == suggestion) _ = PlanAsync();
        else Partition = suggestion;
    }

    private async Task PlanAsync()
    {
        int number = ++planNumber;
        plan = null;
        if (Selected is not { } entry) { Show([], null, ""); return; }
        if (Session.Table is not { } table) { Show([], null, ""); return; }
        if (entry.Partition is { } installed)
        {
            Show([.. PsxInstaller.PartitionsOf(table, installed).Select(table.Find).OfType<ApaPartition>().Select(p => new PlanRow(p.Name, ByteSize.Format(p.Size), p.Game is null ? T("Program, texts and pictures") : T("Game data, hidden from the menu")))], null, "");
            return;
        }
        string name = Partition.Trim();
        try
        {
            var current = await Task.Run(() => PsxInstaller.Plan(entry.Project, name, table));
            if (number != planNumber) return;
            plan = current;
            long menu = (long)current.SizeInMb << 20;
            List<PlanRow> rows = [new PlanRow(current.Partition, ByteSize.Format(menu), entry.Project.Kind == PsxProjectKind.Ps1Game ? T("Program, texts, pictures and discs") : T("Program, texts and pictures"))];
            if (current.GamePartition is { } game) rows.Add(new PlanRow(game, ByteSize.Format(current.NeededSpace - menu), T("Game data, hidden from the menu")));
            Show(rows, null, T($"{ByteSize.Format(current.NeededSpace)} needed, {ByteSize.Format(table.FreeSize)} free"));
        }
        catch (Exception ex) when (ex is UserException or IOException or UnauthorizedAccessException) { if (number == planNumber) Show([], UserException.Describe(ex), ""); }
    }

    private void Show(IReadOnlyList<PlanRow> rows, string? problem, string space)
    {
        Rows.Clear();
        foreach (var row in rows) Rows.Add(row);
        (Problem, Space) = (problem, space);
        NotifyCommands();
    }

    private void NotifyCommands()
    {
        InstallCommand.NotifyCanExecuteChanged();
        UpdateCommand.NotifyCanExecuteChanged();
        RemoveCommand.NotifyCanExecuteChanged();
    }
}
