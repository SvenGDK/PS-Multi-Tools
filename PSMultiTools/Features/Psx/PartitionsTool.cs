using System.Collections.ObjectModel;
using System.Globalization;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Psx;
using PSMultiTools.Core.Psx.Drives;
using PSMultiTools.Dialogs;
using PSMultiTools.Services;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Psx;

/// <summary>A partition in the list.</summary>
public sealed record PartitionRow(ApaPartition Partition)
{
    public string Name => Partition.Name.Length > 0 ? Partition.Name : T("(no name)");

    public override string ToString() => Name;

    public string Title => Partition.Title;

    public string Type => Partition.TypeName;

    public string Size => ByteSize.Format(Partition.Size);

    public int Parts => Partition.Parts;

    public string Start => Partition.Start.ToString("X8", CultureInfo.InvariantCulture);

    public string Tip => string.Join('\n', new[]
    {
        Name, Partition.IsSystem ? T("Belongs to the console") : Partition.IsVisible ? T("Shown in the menu of the PSX") : Partition.IsHidden ? T("Hidden from the menu of the PSX") : T("Not shown in the menu of the PSX"),
        Partition.Created is { } date ? T($"Created {date:g}") : null,
    }.OfType<string>());

    public bool IsSystem => Partition.IsSystem;

    public bool IsVisible => Partition.IsVisible;
}

/// <summary>An installed PS2 game in the list.</summary>
public sealed record GameRowView(ApaPartition Partition)
{
    private HdlGame Game => Partition.Game!;

    public string Title => Game.Title;

    public override string ToString() => Title;

    public string Startup => Game.Startup;

    public string Disc => Game.IsDvd ? "DVD" : "CD";

    public string Size => ByteSize.Format(Game.ImageSize);

    public string Modes => Game.Flags == 0 ? T("None") : Game.FlagsText;

    public string Dma => HdlOptions.DmaName(Game.DmaText);

    public string Name => Partition.Name;
}

/// <summary>A file that POPSTARTER or the launcher of PS2 games needs.</summary>
public sealed record SupportRow(SupportFile File)
{
    public string Name => File.Name;

    public string Location => T($"in {File.Location}");

    public string Purpose => File.Purpose;

    public bool Exists => File.Exists;

    public bool IsMissing => !Exists && !File.IsOptional;

    public bool IsLeftOut => !Exists && File.IsOptional;

    public string State => File.Size is { } size ? ByteSize.Format(size) : File.IsOptional ? T("Not there, optional") : T("Missing");

    public string Action => File.Exists ? T("Replace") : T("Copy file");
}

/// <summary>Lists partitions and installed games of the drive, changes them and gives access to their files.</summary>
public sealed partial class PartitionsTool : ToolViewModel
{
    public PartitionsTool()
    {
        Session.Listen(this, static (page, name) =>
        {
            if (name == nameof(PsxSession.Table)) page.ShowTable();
            if (name == nameof(PsxSession.Drive) && !page.Session.IsConnected) (page.Browser, page.Support) = (null, []);
            page.NotifyCommands();
        });
        PropertyChanged += (_, e) => { if (e.PropertyName == nameof(IsBusy)) NotifyCommands(); };
        ShowTable();
    }

    public PsxSession Session => PsxSession.Current;

    public IReadOnlyList<string> Sections { get; } = [T("Partitions"), T("PS2 games"), T("Files for POPS and OPL")];

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsPartitions), nameof(IsGames), nameof(IsSupport))]
    public partial int Section { get; set; }

    public bool IsPartitions => Section == 0 && Browser is null;

    public bool IsGames => Section == 1 && Browser is null;

    public bool IsSupport => Section == 2 && Browser is null;

    /// <summary>The lists are shown. False while the files of a partition are open.</summary>
    public bool HasLists => Session.IsConnected && Browser is null;

    public ObservableCollection<PartitionRow> Partitions { get; } = [];

    public ObservableCollection<GameRowView> Games { get; } = [];

    [ObservableProperty]
    public partial IReadOnlyList<SupportRow> Support { get; private set; } = [];

    [ObservableProperty]
    public partial PartitionRow? Selected { get; set; }

    [ObservableProperty]
    public partial GameRowView? SelectedGame { get; set; }

    public bool HasNoGames => Games.Count == 0;

    /// <summary>The files of a partition, or null when the lists are shown.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasBrowser), nameof(HasLists), nameof(IsPartitions), nameof(IsGames), nameof(IsSupport))]
    public partial PartitionFiles? Browser { get; private set; }

    public bool HasBrowser => Browser is not null;

    public string VisibleLabel => Selected is { IsVisible: false } ? T("Show in menu") : T("Hide from menu");

    partial void OnSelectedChanged(PartitionRow? value)
    {
        OnPropertyChanged(nameof(VisibleLabel));
        NotifyCommands();
    }

    partial void OnSelectedGameChanged(GameRowView? value) => NotifyCommands();

    partial void OnSectionChanged(int value)
    {
        if (value == 2 && Support.Count == 0 && CanWork) CheckSupportCommand.Execute(null);
    }

    private bool CanWork => IsIdle && Session.CanWork;

    private bool CanUsePartition => CanWork && Selected is not null;

    private bool CanChangePartition => CanUsePartition && !Selected!.IsSystem;

    private bool CanChangeVisible => CanUsePartition && (Selected!.Partition.IsVisible || Selected.Partition.IsHidden);

    private bool CanOpenFiles => CanUsePartition && Selected!.Partition.IsPfs;

    private bool CanUseGame => CanWork && SelectedGame is not null;

    // --- Partitions ---

    [RelayCommand(CanExecute = nameof(CanWork))]
    private async Task CreateAsync()
    {
        if (Session.Drive is not { } drive || Session.Table is not { } table) return;
        if (table.FreeSize < ApaTable.Chunk) { Result = new ToolResult(T("The drive has no free space for a new partition.")) { IsError = true }; return; }
        if (await AppHost.Dialogs.ShowAsync(new NewPartitionDialog(table) { Title = T("New partition") }) is not { } wanted) return;
        if (!await AppHost.Dialogs.ConfirmAsync(T("Create partition"), T($"Create the partition {wanted.Name} with {ByteSize.Format((long)wanted.SizeInMb << 20)} on the drive {drive.Label}?"), T("Create"))) return;
        await RunOnDriveAsync(T($"Creating {wanted.Name}"), async (installer, _, operation) =>
        {
            await installer.CreatePartitionAsync(wanted.Name, wanted.SizeInMb, operation).ConfigureAwait(false);
            return new ToolResult(T($"The partition {wanted.Name} was created."));
        });
        Selected = Partitions.FirstOrDefault(p => p.Name == wanted.Name) ?? Selected;
    }

    [RelayCommand(CanExecute = nameof(CanChangePartition))]
    private async Task DeleteAsync()
    {
        if (Selected is { } row) await DeleteAsync(row.Partition);
    }

    [RelayCommand(CanExecute = nameof(CanUseGame))]
    private async Task DeleteGameAsync()
    {
        if (SelectedGame is { } row) await DeleteAsync(row.Partition);
    }

    /// <summary>A game often has two partitions, which only make sense together.</summary>
    private async Task DeleteAsync(ApaPartition partition)
    {
        if (Session.Drive is not { } drive || Session.Table is not { } table) return;
        List<ApaPartition> partitions = [partition];
        var other = partition.IsVisible ? table.Find(PartitionNames.Hidden(partition.Name)) is { Game: not null } game ? game : null : partition.IsHidden ? table.Find(PartitionNames.Visible(partition.Name)) : null;
        if (other is not null)
        {
            switch (await AppHost.Dialogs.ChooseAsync(T("Two partitions belong together"), T($"{other.Name} belongs to {partition.Name}. The game only works with both partitions."), new DialogChoice("cancel", T("Cancel")), new DialogChoice("one", T("Delete only the selected one")), new DialogChoice("both", T("Delete both"), IsPrimary: true)))
            {
                case "both": partitions.Add(other); break;
                case "one": break;
                default: return;
            }
        }
        if (!await DriveConfirmDialog.DeleteAsync(drive, partitions)) return;
        await RunOnDriveAsync(T($"Delete {partition.Name}"), async (installer, _, operation) =>
        {
            await installer.RemoveAsync([.. partitions.Select(p => p.Name)], operation).ConfigureAwait(false);
            return new ToolResult(partitions.Count == 1 ? T($"{partition.Name} was deleted.") : T($"{partition.Name} and {other!.Name} were deleted."));
        });
        PsxProjects.NotifyChanged();
    }

    /// <summary>Changes only the first letters of the name.</summary>
    [RelayCommand(CanExecute = nameof(CanChangeVisible))]
    private async Task ChangeVisibleAsync()
    {
        if (Selected is not { Partition: { } partition } || Session.Drive is not { } drive) return;
        bool show = !partition.IsVisible;
        string target = show ? PartitionNames.Visible(partition.Name) : PartitionNames.Hidden(partition.Name);
        if (Session.Table?.Find(target) is not null) { Result = new ToolResult(T($"There is already a partition with the name {target}. Two partitions cannot have the same name.")) { IsError = true }; return; }
        if (!await AppHost.Dialogs.ConfirmAsync(show ? T("Show partition") : T("Hide partition"), show ? T($"Show {partition.Name} in the menu of the PSX? Its name will become {target} on the drive {drive.Label}.") : T($"Hide {partition.Name} from the menu of the PSX? Its name will become {target} on the drive {drive.Label}."), show ? T("Show", "partition") : T("Hide"))) return;
        await RunOnDriveAsync(T($"Rename {partition.Name}"), async (installer, _, operation) =>
        {
            await installer.SetVisibleAsync(partition, show, operation).ConfigureAwait(false);
            return new ToolResult(T($"{partition.Name} is now {target}."));
        });
        Selected = Partitions.FirstOrDefault(p => p.Name == target) ?? Selected;
        PsxProjects.NotifyChanged();
    }

    /// <summary>Saves the files of the header: system.cnf, icon.sys, list.ico, del.ico, boot.kelf.</summary>
    [RelayCommand(CanExecute = nameof(CanUsePartition))]
    private async Task SaveHeaderAsync()
    {
        if (Selected?.Partition is not { } partition || await AppHost.Files.OpenFolderAsync(T("Folder for the header files"), "psx.header") is not { } folder) return;
        if (await AppHost.Dialogs.ResolveTargetAsync(Path.Combine(folder, FileNames.Clean(partition.Name, "partition"))) is not { } target) return;
        await RunOnDriveAsync(T($"Save the header of {partition.Name}"), async (_, access, operation) =>
        {
            var files = await access.Host.ReadHeaderAsync(access.Drive, partition.Start, operation).ConfigureAwait(false);
            if (files.Count == 0) return new ToolResult(T($"The header of {partition.Name} has no files.")) { IsWarning = true };
            Folders.Create(target);
            foreach (var file in files) { OutputFile.WriteAllBytes(Path.Combine(target, file.Name), file.Data); operation.Log(T($"{file.Name}: {file.Data.Length} bytes")); }
            return new ToolResult(T(files.Count, $"{files.Count} file was saved: {ListOf(files.Select(f => f.Name))}.", $"{files.Count} files were saved: {ListOf(files.Select(f => f.Name))}.")) { OutputPath = target };
        }, changes: false);
    }

    // --- Games ---

    /// <summary>Changes title, compatibility modes and transfer mode.</summary>
    [RelayCommand(CanExecute = nameof(CanUseGame))]
    private async Task ChangeGameAsync()
    {
        if (SelectedGame?.Partition is not { Game: { } game } partition || Session.Table is not { } table || Session.Drive is not { } drive) return;
        bool hasMenu = partition.IsHidden && table.Find(PartitionNames.Visible(partition.Name)) is { IsPfs: true };
        if (await AppHost.Dialogs.ShowAsync(new GameSettingsDialog(partition, hasMenu)) is not { } wanted) return;
        var changes = new List<string>();
        if (wanted.Title != game.Title) changes.Add(T($"Title: {game.Title} becomes {wanted.Title}"));
        if (wanted.Flags != game.Flags) changes.Add(T($"Modes: {(wanted.Flags == 0 ? T("none") : HdlOptions.FlagsText(wanted.Flags))}"));
        if (wanted.Dma != game.DmaText) changes.Add(T($"Transfer mode: {HdlOptions.DmaName(wanted.Dma)}"));
        if (changes.Count == 0) { AppHost.Toasts.Info(T("Nothing was changed.")); return; }
        if (!await AppHost.Dialogs.ConfirmAsync(T("Edit game"), T($"Change {game.Title} on the drive {drive.Label}?"), T("Change"), details: string.Join("\n", changes))) return;
        string name = partition.Name;
        await RunOnDriveAsync(T($"Change {game.Title}"), async (installer, access, operation) =>
        {
            if (wanted.Flags != game.Flags || wanted.Dma != game.DmaText) await installer.ChangeGameAsync(partition.Name, wanted.Flags, wanted.Dma, operation).ConfigureAwait(false);
            if (wanted.Title == game.Title) return new ToolResult(T($"{game.Title} was changed."));
            string visible = await installer.ChangeTitleAsync(access.Table, partition, wanted.Title, wanted.ChangeMenu, operation).ConfigureAwait(false);
            name = partition.IsHidden ? PartitionNames.Hidden(visible) : visible;
            return new ToolResult(T($"{game.Title} is now {wanted.Title}."));
        });
        SelectedGame = Games.FirstOrDefault(g => g.Name == name) ?? SelectedGame;
        PsxProjects.NotifyChanged();
    }

    // --- Files ---

    [RelayCommand(CanExecute = nameof(CanOpenFiles))]
    private void OpenFiles()
    {
        if (Selected?.Partition is not { } partition) return;
        Result = null;
        Browser = new PartitionFiles(this, partition);
        _ = Browser.LoadAsync("/");
    }

    [RelayCommand]
    private void CloseFiles() => Browser = null;

    /// <summary>Shows a partition as a drive (Windows) or folder of the computer with pfsfuse.</summary>
    [RelayCommand(CanExecute = nameof(CanOpenFiles))]
    private async Task MountAsync()
    {
        if (Selected?.Partition is not { } partition) return;
        // The driver can have been installed since the page was opened.
        if (OperatingSystem.IsWindows() && !Session.Dokan.IsInstalled) await Session.RefreshDriversAsync();
        if (OperatingSystem.IsWindows() && !Session.Dokan.IsInstalled)
        {
            if (await AppHost.Dialogs.ConfirmAsync(T("Dokan is not installed"), T("Windows needs the Dokan driver to show the partition as a drive. Install it from its website, then open the partition again. The button \"Files\" works without it."), T("Open website"))) SystemOpen.Url(PartitionMount.DokanPage);
            return;
        }
        if (partition.IsSystem && !await ConfirmSystemAsync(partition.Name)) return;
        string target;
        if (OperatingSystem.IsWindows())
        {
            var letters = PartitionMount.FreeLetters();
            if (letters.Count == 0) { Result = new ToolResult(T("There is no free drive letter.")) { IsError = true }; return; }
            target = letters.Contains("P:") ? "P:" : letters[0];
        }
        else target = Directory.CreateDirectory(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "PSX", FileNames.Clean(partition.Name, "partition"))).FullName;
        await RunJobAsync(T($"Opening {partition.Name}"), async operation =>
        {
            await Session.OpenPartitionAsync(partition.Name, target, operation).ConfigureAwait(false);
            return new ToolResult(T($"{partition.Name} is open at {target}. Close it here when you are finished, so all changes reach the drive."));
        });
        if (Session.HasOpenPartition) SystemOpen.Folder(OperatingSystem.IsWindows() ? target + "\\" : target);
    }

    // --- Files for POPS and Open PS2 Loader ---

    [RelayCommand(CanExecute = nameof(CanWork))]
    private async Task CheckSupportAsync()
    {
        IReadOnlyList<SupportFile> files = [];
        if (await RunOnDriveAsync(T("Check the files"), async (_, access, operation) =>
        {
            files = await SupportFiles.ReadAsync(access.Host, access.Drive, access.Table, operation).ConfigureAwait(false);
            return new ToolResult("");
        }, changes: false) is null) return;
        Result = null;
        Log.Clear();
        Support = [.. files.Select(f => new SupportRow(f))];
    }

    [RelayCommand(CanExecute = nameof(CanWork))]
    private async Task CopySupportAsync(SupportRow row)
    {
        if (Session.Drive is not { } drive) return;
        if (await AppHost.Files.OpenFileAsync(T($"File for {row.Name}"), "psx.support", new FileType(row.Name, $"*{Path.GetExtension(row.Name)}", $"*{Path.GetExtension(row.Name).ToLowerInvariant()}")) is not { } source) return;
        string? effect = row.Exists ? T("The existing file will be replaced.") : Session.Table?.Find(row.File.Partition) is null ? T($"The partition {row.File.Partition} will be created first.") : null;
        if (!await AppHost.Dialogs.ConfirmAsync(T("Copy file"), Sentences(T($"Copy {Path.GetFileName(source)} as {row.Name} into {row.File.Location} on the drive {drive.Label}?"), effect), T("Copy"))) return;
        if (await RunOnDriveAsync(T($"Copy {row.Name}"), async (_, access, operation) =>
        {
            await SupportFiles.CopyAsync(access.Host, access.Drive, access.Table, row.File, source, operation).ConfigureAwait(false);
            return new ToolResult(T($"{row.Name} was copied."));
        }) is { } result) { await CheckSupportAsync(); Result ??= result; }
    }

    // --- Common ---

    /// <summary>What a job needs besides the installer.</summary>
    internal sealed record Access(IDriveHost Host, Ps2Drive Drive, ApaTable Table);

    /// <summary>Runs a job on the drive with progress, log and result on this page.</summary>
    internal Task<ToolResult?> RunOnDriveAsync(string title, Func<PsxInstaller, Access, Operation, Task<ToolResult>> work, bool changes = true)
        => RunJobAsync(title, async operation => await Session.UseAsync(title, changes, (host, drive, table) => work(new PsxInstaller(host, drive), new Access(host, drive, table), operation)).ConfigureAwait(false));

    /// <summary>The question before files of the console itself are changed.</summary>
    internal async Task<bool> ConfirmSystemAsync(string partition) => Session.Drive is { } drive && await AppHost.Dialogs.ShowAsync(new DriveConfirmDialog
    {
        Title = T("Files of the console"),
        Text = T("This partition belongs to the system of the console. Wrong or missing files can stop the PSX from starting. Copy the files to the computer first, so you can put them back."),
        Drive = drive.Label,
        Items = [partition],
        Consent = T("I have a copy of these files and want to change them"),
        ConfirmLabel = T("Continue"),
    });

    private void ShowTable()
    {
        (string? partition, string? game) = (Selected?.Name, SelectedGame?.Name);
        Partitions.Clear();
        Games.Clear();
        foreach (var entry in Session.Table?.Partitions ?? [])
        {
            Partitions.Add(new PartitionRow(entry));
            if (entry.Game is not null) Games.Add(new GameRowView(entry));
        }
        Selected = Partitions.FirstOrDefault(p => p.Name == partition) ?? Partitions.FirstOrDefault(p => !p.IsSystem) ?? Partitions.FirstOrDefault();
        SelectedGame = Games.FirstOrDefault(g => g.Name == game) ?? Games.FirstOrDefault();
        OnPropertyChanged(nameof(HasNoGames));
        OnPropertyChanged(nameof(HasLists));
    }

    private void NotifyCommands()
    {
        OnPropertyChanged(nameof(HasLists));
        foreach (var command in (IRelayCommand[])[CreateCommand, DeleteCommand, DeleteGameCommand, ChangeVisibleCommand, SaveHeaderCommand, ChangeGameCommand, OpenFilesCommand, MountCommand, CheckSupportCommand, CopySupportCommand]) command.NotifyCanExecuteChanged();
        Browser?.NotifyCommands();
    }
}
