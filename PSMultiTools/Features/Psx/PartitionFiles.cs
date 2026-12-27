using System.Collections.ObjectModel;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Psx;
using PSMultiTools.Core.Psx.Drives;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Psx;

/// <summary>A file or folder of a partition.</summary>
public sealed record PfsRow(PfsEntry Entry)
{
    public string Name => Entry.Name;

    public override string ToString() => Name;

    public bool IsFolder => Entry.IsFolder;

    public string Size => Entry.IsFolder ? "" : ByteSize.Format(Entry.Size);

    public string Modified => Entry.Modified is { } date ? $"{date:g}" : "";
}

/// <summary>The files of a partition: copy in both directions, rename, delete.</summary>
public sealed partial class PartitionFiles(PartitionsTool page, ApaPartition partition) : ObservableObject
{
    private bool isSystemConfirmed;

    public string Partition => partition.Name;

    /// <summary>The partition belongs to the console.</summary>
    public bool IsSystem => partition.IsSystem;

    [ObservableProperty]
    [NotifyCanExecuteChangedFor(nameof(UpCommand))]
    public partial string Folder { get; private set; } = "/";

    public ObservableCollection<PfsRow> Entries { get; } = [];

    /// <summary>Rows that are selected in the list. Set by the view.</summary>
    public IReadOnlyList<PfsRow> Selection { get; private set; } = [];

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsEmpty))]
    public partial bool IsLoading { get; private set; }

    [ObservableProperty]
    public partial string? Problem { get; private set; }

    public bool IsEmpty => !IsLoading && Entries.Count == 0 && Problem is null;

    public void Select(IReadOnlyList<PfsRow> rows)
    {
        Selection = rows;
        NotifyCommands();
    }

    /// <summary>Reads a folder.</summary>
    public async Task LoadAsync(string folder)
    {
        if (IsLoading) return;
        IsLoading = true;
        Problem = null;
        try
        {
            var entries = await PsxSession.Current.UseAsync(T($"Read {Partition}"), changes: false, (host, drive, _) => new PfsFiles(host, drive, Partition).ListAsync(folder, Operation.None));
            Folder = folder;
            Entries.Clear();
            foreach (var entry in entries.OrderByDescending(e => e.IsFolder).ThenBy(e => e.Name, StringComparer.OrdinalIgnoreCase)) Entries.Add(new PfsRow(entry));
        }
        catch (Exception ex)
        {
            AppLog.Error($"{Partition}{folder}", ex);
            Problem = UserException.Describe(ex);
        }
        finally
        {
            IsLoading = false;
            Select([]);
        }
    }

    public void NotifyCommands()
    {
        foreach (var command in (IRelayCommand[])[UpCommand, ReloadCommand, AddFilesCommand, AddFolderCommand, SaveCommand, NewFolderCommand, RenameCommand, DeleteCommand]) command.NotifyCanExecuteChanged();
    }

    /// <summary>Opens a folder of the list.</summary>
    public void Open(PfsRow row)
    {
        if (row.IsFolder && CanWork) _ = LoadAsync(PfsPath.Join(Folder, row.Name));
    }

    private bool CanWork => page.IsIdle && PsxSession.Current.CanWork && !IsLoading;

    private bool CanGoUp => CanWork && Folder != "/";

    private bool CanUseSelection => CanWork && Selection.Count > 0;

    private bool CanRename => CanWork && Selection.Count == 1;

    [RelayCommand(CanExecute = nameof(CanGoUp))]
    private Task UpAsync() => LoadAsync(PfsPath.Parent(Folder));

    [RelayCommand(CanExecute = nameof(CanWork))]
    private Task ReloadAsync() => LoadAsync(Folder);

    [RelayCommand(CanExecute = nameof(CanWork))]
    private async Task AddFilesAsync()
    {
        if (await AppHost.Files.OpenFilesAsync(T($"Copy to {Partition}"), "psx.partition") is { Count: > 0 } files) await AddAsync(files);
    }

    [RelayCommand(CanExecute = nameof(CanWork))]
    private async Task AddFolderAsync()
    {
        if (await AppHost.Files.OpenFolderAsync(T($"Copy to {Partition}"), "psx.partition") is { } folder) await AddAsync([folder]);
    }

    /// <summary>Copies files and folders into the shown folder, also from drag and drop.</summary>
    public async Task AddAsync(IReadOnlyList<string> sources)
    {
        if (!CanWork || !await ConfirmSystemAsync()) return;
        var existing = sources.Select(s => Path.GetFileName(s)).Where(n => Entries.Any(e => e.Name.Equals(n, StringComparison.Ordinal))).ToList();
        string text = Sentences(T(sources.Count, $"Copy {sources.Count} entry into {PlaceOnDrive}?", $"Copy {sources.Count} entries into {PlaceOnDrive}?"), existing.Count == 0 ? null : T($"Files with the same name will be replaced: {FirstOf(existing, 6)}."));
        if (!await AppHost.Dialogs.ConfirmAsync(T("Copy to the drive"), text, existing.Count == 0 ? T("Copy") : T("Replace and copy"))) return;
        await RunAsync(T($"Copying to {Partition}"), async (files, operation) =>
        {
            await files.UploadAsync(sources, Folder, operation).ConfigureAwait(false);
            return new ToolResult(T(sources.Count, $"{sources.Count} entry was copied to {Place}.", $"{sources.Count} entries were copied to {Place}."));
        });
    }

    /// <summary>Copies the selected files and folders to the computer.</summary>
    [RelayCommand(CanExecute = nameof(CanUseSelection))]
    private async Task SaveAsync()
    {
        var entries = Selection.Select(r => r.Entry).ToList();
        if (await AppHost.Files.OpenFolderAsync(T("Copy to folder"), "psx.partition.target") is not { } target) return;
        string folder = Path.Combine(target, FileNames.Clean(Partition, "partition"));
        if (Directory.Exists(folder) && !await AppHost.Dialogs.ConfirmAsync(T("Folder already exists"), T($"{folder} already exists. Files with the same name will be replaced."), T("Copy"))) return;
        await RunAsync(T($"Copy files from {Partition}"), async (files, operation) =>
        {
            string first = await files.DownloadAsync(Folder, entries, folder, operation).ConfigureAwait(false);
            return new ToolResult(T(entries.Count, $"{entries.Count} entry was copied to the computer.", $"{entries.Count} entries were copied to the computer.")) { OutputPath = first };
        }, reload: false);
    }

    [RelayCommand(CanExecute = nameof(CanWork))]
    private async Task NewFolderAsync()
    {
        if (!await ConfirmSystemAsync() || await AppHost.Dialogs.AskTextAsync(T("New folder"), T($"Name of the new folder in {PlaceOnDrive}"), confirm: T("Create"), validate: CheckNew) is not { } name) return;
        await RunAsync(T($"Creating {name}"), async (files, operation) =>
        {
            await files.CreateFolderAsync(Folder, name, operation).ConfigureAwait(false);
            return new ToolResult(T($"The folder {name} was created."));
        });
    }

    [RelayCommand(CanExecute = nameof(CanRename))]
    private async Task RenameAsync()
    {
        string old = Selection[0].Name;
        if (!await ConfirmSystemAsync() || await AppHost.Dialogs.AskTextAsync(T("Rename"), T($"New name for {old} in {PlaceOnDrive}"), old, T("Rename"), validate: CheckNew) is not { } name) return;
        await RunAsync(T($"Rename {old}"), async (files, operation) =>
        {
            await files.RenameAsync(Folder, old, name, operation).ConfigureAwait(false);
            return new ToolResult(T($"{old} is now {name}."));
        });
    }

    [RelayCommand(CanExecute = nameof(CanUseSelection))]
    private async Task DeleteAsync()
    {
        if (PsxSession.Current.Drive is not { } drive) return;
        var entries = Selection.Select(r => r.Entry).ToList();
        if (!await AppHost.Dialogs.ShowAsync(new DriveConfirmDialog
        {
            Title = T("Delete files"),
            Text = IsSystem ? T("These files belong to the system of the console. Without them the PSX may not start anymore.") : T("The listed files will be deleted from the drive. Folders are deleted with everything in them. This cannot be undone."),
            Drive = ListOf([drive.Label, Place]),
            Items = [.. entries.Select(e => e.IsFolder ? $"{e.Name}/" : e.Name)],
            Consent = T(entries.Count, $"Delete {entries.Count} entry from {Partition}", $"Delete {entries.Count} entries from {Partition}"),
            Expected = IsSystem ? Partition : null,
            ConfirmLabel = T("Delete"),
        })) return;
        await RunAsync(T($"Delete in {Partition}"), async (files, operation) =>
        {
            await files.DeleteAsync(Folder, entries, operation).ConfigureAwait(false);
            return new ToolResult(T(entries.Count, $"{entries.Count} entry was deleted.", $"{entries.Count} entries were deleted."));
        });
    }

    private string Place => Folder == "/" ? Partition : $"{Partition}{Folder}";

    private string PlaceOnDrive => T($"{Place} on the drive {PsxSession.Current.Drive?.Label}");


    private string? CheckNew(string name) => PfsFiles.CheckName(name) ?? (Entries.Any(e => e.Name == name) ? T("There is already an entry with this name.") : null);

    /// <summary>Asks once before the first change of a partition of the console.</summary>
    private async Task<bool> ConfirmSystemAsync() => !IsSystem || isSystemConfirmed || (isSystemConfirmed = await page.ConfirmSystemAsync(Partition));

    private async Task RunAsync(string title, Func<PfsFiles, Operation, Task<ToolResult>> work, bool reload = true)
    {
        await page.RunOnDriveAsync(title, (_, access, operation) => work(new PfsFiles(access.Host, access.Drive, Partition, partition.Size), operation), changes: false);
        if (reload && PsxSession.Current.CanWork) await LoadAsync(Folder);
        NotifyCommands();
    }
}

/// <summary>Paths inside of a partition always use a slash.</summary>
internal static class PfsPath
{
    public static string Join(string folder, string name) => folder == "/" ? "/" + name : $"{folder}/{name}";

    public static string Parent(string path) => path.LastIndexOf('/') is > 0 and var cut ? path[..cut] : "/";
}
