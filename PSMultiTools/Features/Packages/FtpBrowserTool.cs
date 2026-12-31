using System.Globalization;
using Avalonia.Controls;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Net;
using PSMultiTools.Dialogs;
using PSMultiTools.Services;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Packages;

/// <summary>File manager for the FTP server of a console, with the files of the computer next to it.</summary>
public sealed partial class FtpBrowserTool : ToolViewModel
{
    private const string LocalKey = "ftp.show-local", CommandKey = "ftp.command", TargetKey = "ftp.target";
    private ConsoleFtp? connection;
    private CancellationTokenSource? connecting;
    private string? origin;

    public FtpBrowserTool()
    {
        ShowLocal = AppHost.Settings.Values.GetValueOrDefault(LocalKey) != "0";
        Target = Targets.FirstOrDefault(t => t.Console.Id.ToString() == AppHost.Settings.Values.GetValueOrDefault(TargetKey)) ?? Targets[2];
        Local.Failed += ShowError;
        Remote.Failed += ShowError;
        Local.SelectionChanged += NotifyCommands;
        Remote.SelectionChanged += NotifyCommands;
        PropertyChanged += (_, e) => { if (e.PropertyName == nameof(IsBusy)) { OnPropertyChanged(nameof(CanWork)); NotifyCommands(); } };
    }

    public IReadOnlyList<FtpTarget> Targets => FtpTarget.All;

    public LocalPane Local { get; } = new();

    public RemotePane Remote { get; } = new();

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(CanRemount), nameof(RemoteTitle), nameof(ConnectHint))]
    public partial FtpTarget Target { get; set; }

    [ObservableProperty]
    public partial string Host { get; set; } = "";

    [ObservableProperty]
    public partial string Port { get; set; } = "";

    [ObservableProperty]
    public partial string User { get; set; } = "";

    [ObservableProperty]
    public partial string Password { get; set; } = "";

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsDisconnected), nameof(CanWork), nameof(CanRemount), nameof(RemoteTitle), nameof(ConnectLabel))]
    public partial bool IsConnected { get; private set; }

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(ConnectLabel), nameof(IsDisconnected))]
    public partial bool IsConnecting { get; private set; }

    public bool IsDisconnected => !IsConnected && !IsConnecting;

    public string ConnectLabel => IsConnecting ? T("Cancel") : IsConnected ? T("Disconnect") : T("Connect");

    /// <summary>True while files can be opened and changed. The lists are locked during a transfer.</summary>
    public bool CanWork => IsConnected && IsIdle;

    public bool CanRemount => IsConnected && Target.CanRemount;

    public string RemoteTitle => IsConnected ? $"{Target.Name} ({connection?.Host})" : Target.Name;

    public string ConnectHint => T($"Start {Target.Server} on the {Target.Name}, enter its IP address and connect.");

    /// <summary>Shows the files of this computer on the left side.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(LocalWidth))]
    public partial bool ShowLocal { get; set; }

    public GridLength LocalWidth => ShowLocal ? new GridLength(1, GridUnitType.Star) : new GridLength(0);

    public override void OnShown()
    {
        // Opened from the page of another console than before: the user wants to see this one.
        if (IsIdle && OpenedFrom != origin)
        {
            origin = OpenedFrom;
            if (Targets.FirstOrDefault(t => t.Console.Id.ToString() == origin) is { } target) Target = target;
        }
        if (!IsConnected && !IsConnecting) ReadSettings();
        if (Local.Entries.Count == 0) _ = Local.ShowFirstAsync();
    }

    /// <summary>Files dropped somewhere on the page go into the current folder of the console. Without a connection their folder is shown.</summary>
    public override void UseFiles(IReadOnlyList<string> files) => _ = CanWork ? UploadAsync(files, Remote.Path) : Local.GoToAsync(Path.GetDirectoryName(files[0]) ?? files[0]);

    /// <summary>Uploads files and folders into a folder of the console after asking about existing ones.</summary>
    public async Task UploadAsync(IReadOnlyList<string> sources, string folder)
    {
        if (!CanWork || sources.Count == 0) return;
        try
        {
            var ftp = connection!;
            var present = new Dictionary<string, FtpEntry>(StringComparer.Ordinal);
            foreach (var entry in await Task.Run(() => ftp.ListAsync(folder, CancellationToken.None))) present.TryAdd(entry.Name, entry);
            // A drive has no name of its own.
            var items = sources.Select(s => (Path: s, Name: Path.GetFileName(Path.TrimEndingDirectorySeparator(s)))).Where(s => s.Name.Length > 0).ToList();
            if (items.Count == 0) { await AppHost.Dialogs.MessageAsync(T("Choose files or folders"), T("A complete drive cannot be uploaded. Open it and choose what you need.")); return; }

            var files = items.Where(i => present.TryGetValue(i.Name, out var e) && !e.IsFolder).ToList();
            if (files.Count > 0)
            {
                string names = Names(files.Select(f => f.Name));
                string? answer = await AppHost.Dialogs.ChooseAsync(T("Files already exist"), T(files.Count, $"{names} is already in {folder} on the console.", $"{names} are already in {folder} on the console."), new("cancel", T("Cancel")), new("skip", T("Skip")), new("replace", T("Replace"), IsPrimary: true));
                if (answer is null or "cancel") return;
                if (answer == "skip") items.RemoveAll(files.Contains);
            }
            // A file cannot be merged with a folder, so it has to go first.
            var removed = files.Where(f => Directory.Exists(f.Path)).Select(f => f.Name).ToHashSet();
            var folders = items.Where(i => Directory.Exists(i.Path) && present.TryGetValue(i.Name, out var e) && e.IsFolder).ToList();
            if (folders.Count > 0)
            {
                string names = Names(folders.Select(f => f.Name));
                string? answer = await AppHost.Dialogs.ChooseAsync(T("Folders already exist"),
                    T(folders.Count, $"{names} is already in {folder} on the console. \"Merge\" adds the files and replaces those with the same name. \"Replace\" deletes the folder on the console first.",
                        $"{names} are already in {folder} on the console. \"Merge\" adds the files and replaces those with the same name. \"Replace\" deletes the folders on the console first."),
                    new("cancel", T("Cancel")), new("replace", T("Replace"), IsDangerous: true), new("merge", T("Merge"), IsPrimary: true));
                if (answer is null or "cancel") return;
                if (answer == "replace") removed.UnionWith(folders.Select(f => f.Name));
            }
            if (items.Count == 0) return;

            await RunJobAsync(T("Upload", "name of a running job"), operation => UploadItemsAsync(ftp, items, folder, removed, operation));
            await Remote.GoToAsync(Remote.Path, [.. items.Select(i => RemotePath.Combine(folder, i.Name))]);
        }
        catch (Exception ex) { ShowError(ex); }
    }

    /// <summary>Downloads files and folders of the console into a local folder after asking about existing ones.</summary>
    public async Task DownloadAsync(IReadOnlyList<PaneEntry> entries, string folder)
    {
        entries = [.. entries.Where(e => !e.IsParent)];
        if (!CanWork || entries.Count == 0) return;
        if (folder.Length == 0) { await AppHost.Dialogs.MessageAsync(T("Choose a folder"), T("Open a folder on this computer first. The list shows the drives now.")); return; }
        try
        {
            var ftp = connection!;
            var items = entries.Zip(FileNames.Distinct(entries.Select(e => FileNames.CombineInside(folder, e.Name))), (e, t) => (Entry: e, Target: t)).ToList();
            var existing = items.Where(i => File.Exists(i.Target) || Directory.Exists(i.Target)).ToList();
            bool skip = false;
            if (existing.Count > 0)
            {
                string names = Names(existing.Select(i => i.Entry.Name));
                string? answer = await AppHost.Dialogs.ChooseAsync(T("Files already exist"),
                    T(existing.Count, $"{names} is already in {folder}. \"Replace\" downloads everything again. \"Skip\" keeps files of the same size and downloads the rest.",
                        $"{names} are already in {folder}. \"Replace\" downloads everything again. \"Skip\" keeps files of the same size and downloads the rest."),
                    new("cancel", T("Cancel")), new("skip", T("Skip")), new("replace", T("Replace"), IsPrimary: true));
                if (answer is null or "cancel") return;
                skip = answer == "skip";
            }

            await RunJobAsync(T("Download", "name of a running job"), operation => DownloadItemsAsync(ftp, items, skip, operation));
            if (Local.Path == folder) await Local.GoToAsync(folder, [.. items.Select(i => i.Target)]);
        }
        catch (Exception ex) { ShowError(ex); }
    }

    /// <summary>Opens a line of the console list: folders are shown, files are downloaded after a question.</summary>
    public async Task OpenRemoteAsync(PaneEntry entry)
    {
        if (!CanWork || await Remote.OpenAsync(entry)) return;
        string folder = Local.Path;
        if (ShowLocal && folder.Length > 0)
        {
            if (await AppHost.Dialogs.ConfirmAsync(T("Download file"), T($"Download {entry.Name} ({entry.SizeText}) to {folder}?"), T("Download"))) await DownloadAsync([entry], folder);
        }
        else await DownloadToAsync([entry]);
    }

    /// <summary>Opens a line of the local list: folders are shown, files are uploaded after a question.</summary>
    public async Task OpenLocalAsync(PaneEntry entry)
    {
        if (IsBusy || await Local.OpenAsync(entry) || !CanWork) return;
        string folder = Remote.Path;
        if (await AppHost.Dialogs.ConfirmAsync(T("Upload file"), T($"Upload {entry.Name} ({entry.SizeText}) to {folder} on the console?"), T("Upload"))) await UploadAsync([entry.Path], folder);
    }

    partial void OnTargetChanged(FtpTarget value)
    {
        if (AppHost.Settings.Values.GetValueOrDefault(TargetKey) != value.Console.Id.ToString()) AppHost.SettingsStore.Update(s => s.Values[TargetKey] = value.Console.Id.ToString());
        _ = DisconnectAsync();
        ReadSettings();
    }

    partial void OnShowLocalChanged(bool value) => AppHost.SettingsStore.Update(s => s.Values[LocalKey] = value ? "1" : "0");

    private static async Task<ToolResult?> UploadItemsAsync(ConsoleFtp ftp, IReadOnlyList<(string Path, string Name)> items, string folder, HashSet<string> removed, Operation operation)
    {
        // Sizes give each item its fair part of the progress bar.
        var sizes = items.Select(i => 1.0 + (Directory.Exists(i.Path) ? ByteSize.OfFolder(i.Path, operation.Token) : ByteSize.OfFile(i.Path))).ToList();
        double total = sizes.Sum(), done = 0;
        int files = 0;
        var failures = new List<FtpFailure>();
        for (int i = 0; i < items.Count; i++)
        {
            var part = operation.Part(done / total, (done + sizes[i]) / total);
            done += sizes[i];
            string remote = RemotePath.Combine(folder, items[i].Name);
            if (Directory.Exists(items[i].Path))
            {
                if (removed.Contains(items[i].Name)) await ftp.DeleteFolderAsync(remote, part);
                var result = await ftp.UploadFolderAsync(items[i].Path, remote, part, keepGoing: true);
                files += result.Files;
                failures.AddRange(result.Failures);
            }
            else if (await TryAsync(ftp, remote, () => ftp.UploadFileAsync(items[i].Path, remote, part), failures, items.Count, operation)) files++;
        }
        return Summary(T(files, $"{files} file was uploaded.", $"{files} files were uploaded."), failures, null);
    }

    private static async Task<ToolResult?> DownloadItemsAsync(ConsoleFtp ftp, IReadOnlyList<(PaneEntry Entry, string Target)> items, bool skip, Operation operation)
    {
        int files = 0, skipped = 0;
        var failures = new List<FtpFailure>();
        for (int i = 0; i < items.Count; i++)
        {
            var (entry, target) = items[i];
            var part = operation.Part((double)i / items.Count, (i + 1.0) / items.Count);
            if (entry.IsFolder)
            {
                var result = await ftp.DownloadFolderAsync(entry.Path, target, part, keepGoing: true, skipComplete: skip);
                (files, skipped) = (files + result.Files, skipped + result.Skipped);
                failures.AddRange(result.Failures);
            }
            else if (skip && new FileInfo(target) is { Exists: true } present && present.Size == entry.Size) skipped++;
            else if (await TryAsync(ftp, entry.Path, () => ftp.DownloadFileAsync(entry.Path, target, part), failures, items.Count, operation)) files++;
        }
        string? output = items.Count == 1 ? items[0].Target : Path.GetDirectoryName(items[0].Target);
        return Summary(T(files, $"{files} file was downloaded.", $"{files} files were downloaded."), failures, output, skipped);
    }

    /// <summary>With several items one failure does not stop the rest, a lost connection does.</summary>
    private static async Task<bool> TryAsync(ConsoleFtp ftp, string path, Func<Task> transfer, List<FtpFailure> failures, int count, Operation operation)
    {
        try { await transfer(); return true; }
        catch (UserException ex) when (count > 1)
        {
            if (!await ftp.IsAliveAsync(operation.Token)) throw;
            failures.Add(new FtpFailure(path, ex.Message));
            operation.Log(Titled(path, ex.Message));
            return false;
        }
    }

    private static ToolResult Summary(string done, List<FtpFailure> failures, string? output, int skipped = 0)
    {
        string? left = skipped == 0 ? null : T(skipped, $"{skipped} complete file was skipped.", $"{skipped} complete files were skipped."), failed = null;
        if (failures.Count > 0)
        {
            string names = Names(failures.Select(f => RemotePath.NameOf(f.Path)));
            failed = T(failures.Count, $"{failures.Count} file failed: {names}. The log shows the reasons.", $"{failures.Count} files failed: {names}. The log shows the reasons.");
        }
        return new ToolResult(Sentences(done, left, failed)) { OutputPath = output, IsWarning = failures.Count > 0 };
    }

    /// <summary>"a, b and 3 more".</summary>
    private static string Names(IEnumerable<string> names) => FirstOf([.. names]);

    private static string? CheckName(string name, FilePane pane, string? own = null) => name switch
    {
        "" => T("Enter a name."),
        "." or ".." => T("This name is reserved."),
        _ when name.IndexOfAny(['/', '\r', '\n', '\0']) >= 0 => T("The name cannot contain a slash."),
        _ when name != own && pane.Contains(name) => T($"{name} already exists."),
        _ => null,
    };

    private void ReadSettings()
    {
        var address = Target.ReadAddress();
        (Host, Port, User, Password) = (address.Host, address.FtpPort.ToString(CultureInfo.InvariantCulture), address.FtpUser, address.FtpPassword);
    }

    private void NotifyCommands()
    {
        foreach (var command in new IRelayCommand[] { UploadSelectedCommand, DownloadSelectedCommand, DownloadSelectedToCommand, UploadFilesCommand, UploadFolderCommand, NewFolderCommand, RenameCommand, DeleteCommand, SetPermissionsCommand, CopyPathCommand, SendCommandCommand, RemountCommand, GoToPlaceCommand })
            command.NotifyCanExecuteChanged();
    }

    private async Task DisconnectAsync()
    {
        connecting?.Cancel();
        var old = connection;
        connection = null;
        IsConnected = false;
        Remote.Attach(null);
        NotifyCommands();
        if (old is not null) await old.DisposeAsync();
    }

    private bool CanUpload => CanWork && Local.Selected.Count > 0;

    private bool HasRemoteSelection => CanWork && Remote.Selected.Count > 0;

    private bool HasOneRemote => CanWork && Remote.Selected.Count == 1;

    [RelayCommand(AllowConcurrentExecutions = true)]
    private async Task ConnectAsync()
    {
        if (IsConnecting) { connecting?.Cancel(); return; }
        if (IsConnected) { if (IsIdle) await DisconnectAsync(); return; }
        Result = null;
        using var cancel = connecting = new CancellationTokenSource();
        IsConnecting = true;
        var target = Target;
        try
        {
            if (!int.TryParse(Port.Trim(), NumberStyles.None, CultureInfo.InvariantCulture, out int port) || !HostNames.IsValidPort(port)) throw new UserException(T("Enter an FTP port from 1 to 65535."));
            var address = new ConsoleAddress { Host = Host.Trim(), FtpPort = port, FtpUser = User.Trim().Length > 0 ? User.Trim() : "anonymous", FtpPassword = Password };
            var ftp = await Task.Run(() => ConsoleFtp.ConnectAsync(address, cancel.Token));
            if (cancel.IsCancellationRequested) { await ftp.DisposeAsync(); return; }
            target.SaveAddress(address);
            connection = ftp;
            Remote.Attach(ftp);
            bool isListed = await Remote.GoToAsync("/");
            // Another console was chosen while the first folder was read.
            if (!ReferenceEquals(connection, ftp)) return;
            if (isListed) IsConnected = true;
            else await DisconnectAsync();
        }
        catch (OperationCanceledException) { /* Stopped by the user. */ }
        catch (Exception ex) { ShowError(ex); }
        finally
        {
            connecting = null;
            IsConnecting = false;
            NotifyCommands();
        }
    }

    [RelayCommand(CanExecute = nameof(CanUpload))]
    private Task UploadSelectedAsync() => UploadAsync([.. Local.Selected.Select(e => e.Path)], Remote.Path);

    [RelayCommand(CanExecute = nameof(HasRemoteSelection))]
    private Task DownloadSelectedAsync() => ShowLocal ? DownloadAsync(Remote.Selected, Local.Path) : DownloadToAsync(Remote.Selected);

    [RelayCommand(CanExecute = nameof(HasRemoteSelection))]
    private Task DownloadSelectedToAsync() => DownloadToAsync(Remote.Selected);

    private async Task DownloadToAsync(IReadOnlyList<PaneEntry> entries)
    {
        var chosen = entries.ToList();
        if (await AppHost.Files.OpenFolderAsync(T("Download to"), "ftp.download") is { } folder) await DownloadAsync(chosen, folder);
    }

    [RelayCommand(CanExecute = nameof(CanWork))]
    private async Task UploadFilesAsync()
    {
        string folder = Remote.Path;
        await UploadAsync(await AppHost.Files.OpenFilesAsync(T("Upload files"), "ftp.upload"), folder);
    }

    [RelayCommand(CanExecute = nameof(CanWork))]
    private async Task UploadFolderAsync()
    {
        string target = Remote.Path;
        if (await AppHost.Files.OpenFolderAsync(T("Upload a folder"), "ftp.upload") is { } folder) await UploadAsync([folder], target);
    }

    [RelayCommand(CanExecute = nameof(CanWork))]
    private async Task NewFolderAsync()
    {
        string folder = Remote.Path;
        if (await AppHost.Dialogs.AskTextAsync(T("New folder"), T($"Name of the new folder in {folder}"), confirm: T("Create"), validate: n => CheckName(n, Remote)) is not { } name) return;
        string path = RemotePath.Combine(folder, name);
        await ChangeAsync(ftp => ftp.CreateFolderAsync(path, CancellationToken.None), path);
    }

    [RelayCommand(CanExecute = nameof(HasOneRemote))]
    private async Task RenameAsync()
    {
        var entry = Remote.Selected[0];
        if (await AppHost.Dialogs.AskTextAsync(T("Rename"), T($"New name of {entry.Name}"), entry.Name, T("Rename"), validate: n => CheckName(n, Remote, entry.Name)) is not { } name || name == entry.Name) return;
        string path = RemotePath.Combine(RemotePath.FolderOf(entry.Path), name);
        await ChangeAsync(async ftp =>
        {
            // The console can have made a file with this name since the folder was read. Renaming would replace it.
            if (!name.Equals(entry.Name, StringComparison.OrdinalIgnoreCase) && await ftp.ExistsAsync(path, CancellationToken.None)) throw new UserException(T($"{name} already exists."));
            await ftp.RenameAsync(entry.Path, path, CancellationToken.None);
        }, path);
    }

    [RelayCommand(CanExecute = nameof(HasRemoteSelection))]
    private async Task DeleteAsync()
    {
        var entries = Remote.Selected.ToList();
        bool folders = entries.Exists(e => e.IsFolder);
        string text = entries.Count == 1 ? T($"Delete {entries[0].Path} on the console?") : T(entries.Count, $"Delete {entries.Count} entry of {Remote.Path} on the console?", $"Delete {entries.Count} entries of {Remote.Path} on the console?");
        if (!await AppHost.Dialogs.ConfirmAsync(T("Delete on the console"), Sentences(text, folders ? T("Folders are deleted with everything in them.") : null, T("This cannot be undone.")), T("Delete"), dangerous: true, details: entries.Count > 1 ? string.Join('\n', entries.Select(e => e.Name)) : null)) return;
        var ftp = connection!;
        await RunJobAsync(T("Delete", "name of a running job"), async operation =>
        {
            for (int i = 0; i < entries.Count; i++)
            {
                operation.ThrowIfCancelled();
                operation.Begin(T($"Deleting {entries[i].Name}"));
                if (entries[i] is { IsFolder: true, IsLink: false }) await ftp.DeleteFolderAsync(entries[i].Path, operation);
                else await ftp.DeleteFileAsync(entries[i].Path, operation.Token);
            }
            return new ToolResult(entries.Count == 1 ? T($"{entries[0].Name} was deleted.") : T(entries.Count, $"{entries.Count} entry was deleted.", $"{entries.Count} entries were deleted."));
        });
        await Remote.RefreshAsync();
    }

    [RelayCommand(CanExecute = nameof(HasRemoteSelection))]
    private async Task SetPermissionsAsync()
    {
        var entries = Remote.Selected.ToList();
        string? mode = await AppHost.Dialogs.AskTextAsync(T("Change permissions"), T($"New permissions of {Names(entries.Select(e => e.Name))} as an octal number: 777 allows everything, 755 lets only the owner write."),
            entries[0].Permissions is { Length: > 0 } present ? present : "777", T("Change"), validate: t => t.Length is 3 or 4 && t.All(c => c is >= '0' and <= '7') ? null : T("Enter three or four digits from 0 to 7."));
        if (mode is null) return;
        await ChangeAsync(async ftp => { foreach (var entry in entries) await ftp.SendCommandAsync($"SITE CHMOD {mode} {entry.Path}", CancellationToken.None); });
    }

    [RelayCommand(CanExecute = nameof(HasRemoteSelection))]
    private async Task CopyPathAsync()
    {
        if (await SystemClipboard.SetTextAsync(string.Join(Environment.NewLine, Remote.Selected.Select(e => e.Path)))) AppHost.Toasts.Info(Remote.Selected.Count == 1 ? T("Path copied.") : T("Paths copied."));
    }

    [RelayCommand(CanExecute = nameof(CanWork))]
    private Task GoToPlaceAsync(FtpPlace place) => Remote.GoToAsync(place.Path);

    /// <summary>System folders are read-only until the server mounts them again.</summary>
    [RelayCommand(CanExecute = nameof(CanWork))]
    private async Task RemountAsync()
    {
        if (!await AppHost.Dialogs.ConfirmAsync(T("Make system folders writable"), T("The FTP server mounts the system folders with write access (command MTRW). Wrong changes there can stop the console from starting."), T("Continue"), dangerous: true)) return;
        await AnswerAsync("MTRW");
    }

    [RelayCommand(CanExecute = nameof(CanWork))]
    private async Task SendCommandAsync()
    {
        string? command = await AppHost.Dialogs.AskTextAsync(T("Send FTP command"), T("For example \"SITE HELP\", \"FEAT\" or \"SITE CHMOD 777 /data/file\". The text is sent to the console as it is."), AppHost.Settings.Values.GetValueOrDefault(CommandKey, ""), T("Send"),
            validate: t => t.Length == 0 ? T("Enter a command.") : t.Split(' ')[0].ToUpperInvariant() is "USER" or "PASS" or "PORT" or "EPRT" or "PASV" or "EPSV" or "LIST" or "MLSD" or "NLST" or "RETR" or "STOR" or "STOU" or "APPE" or "REST" or "ABOR" or "REIN" or "QUIT" or "TYPE" or "MODE" or "STRU" or "AUTH" or "PROT" ? T("This command belongs to the connection. Use the buttons of the page instead.") : null);
        if (command is null) return;
        AppHost.SettingsStore.Update(s => s.Values[CommandKey] = command);
        await AnswerAsync(command);
    }

    [RelayCommand]
    private void ToggleLocal() => ShowLocal = !ShowLocal;

    [RelayCommand]
    private void ShowLocalFolder()
    {
        if (Local.Selected is [{ } entry]) SystemOpen.Reveal(entry.Path);
        else if (Local.Path.Length > 0) SystemOpen.Folder(Local.Path);
    }

    /// <summary>Runs a short command, reads the folder again and selects the changed entry.</summary>
    private async Task ChangeAsync(Func<ConsoleFtp, Task> change, params string[] mark)
    {
        if (connection is not { } ftp) return;
        Result = null;
        try { await Task.Run(() => change(ftp)); }
        catch (Exception ex)
        {
            ShowError(ex);
            // A part of several changes may be done.
            if (!await Task.Run(() => ftp.IsAliveAsync(CancellationToken.None))) return;
        }
        await Remote.GoToAsync(Remote.Path, mark);
    }

    private async Task AnswerAsync(string command)
    {
        if (connection is not { } ftp) return;
        try
        {
            var (accepted, answer) = await Task.Run(() => ftp.TryCommandAsync(command, CancellationToken.None));
            await AppHost.Dialogs.MessageAsync(accepted ? T("The console accepted the command") : T("The console refused the command"), command, answer.Length > 0 ? answer : T("No text in the answer."));
            await Remote.RefreshAsync();
        }
        catch (Exception ex) { ShowError(ex); }
    }
}
