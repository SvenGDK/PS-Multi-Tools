using System.Collections.ObjectModel;
using System.Globalization;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using Microsoft.Data.Sqlite;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Net;
using PSMultiTools.Core.Ps5;
using PSMultiTools.Features.Shared;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Ps5Network;

/// <summary>A user of the console, or all of them.</summary>
public sealed record NotificationUser(long? Id)
{
    /// <summary>The console names its user folders with the hexadecimal number.</summary>
    public override string ToString() => Id is { } id ? T($"User {id.ToString("x8", CultureInfo.InvariantCulture)} ({id})") : T("All users");
}

/// <summary>A change that is written with the next upload.</summary>
public sealed record PendingChange(string Text, string Detail, bool IsRemoval)
{
    internal Action<SqliteConnection, SqliteTransaction> Apply { get; init; } = (_, _) => { };

    internal long? Entry { get; init; }

    public string Icon => IsRemoval ? "Icon.Trash" : "Icon.Plus";
}

/// <summary>Adds shortcuts to the notification list of a PS5 and removes notifications.</summary>
public sealed partial class NotificationsTool : ToolViewModel
{
    private readonly BackupChoice backups = new(NotificationDatabase.ToolId);
    private List<long> users = [];

    public NotificationsTool() => Pending.CollectionChanged += (_, _) => OnPropertyChanged(nameof(HasPending));

    public ConsoleAddressField Address { get; } = ConsoleAddressField.Ftp(ConsoleId.PS5);

    [ObservableProperty]
    public partial bool IsLoaded { get; private set; }

    public ObservableCollection<NotificationUser> Users { get; } = [];

    [ObservableProperty]
    public partial NotificationUser? User { get; set; }

    /// <summary>The notifications that are on the console.</summary>
    public ObservableCollection<NotificationEntry> Entries { get; } = [];

    [ObservableProperty]
    public partial string EntryCount { get; private set; } = "";

    public ObservableCollection<PendingChange> Pending { get; } = [];

    public bool HasPending => Pending.Count > 0;

    public static IReadOnlyList<NotificationBookmark> ReadyLinks => NotificationDatabase.ReadyLinks;

    [ObservableProperty]
    public partial string LinkName { get; set; } = "";

    [ObservableProperty]
    public partial string LinkAddress { get; set; } = "";

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasLinkError))]
    public partial string? LinkError { get; private set; }

    public bool HasLinkError => LinkError is not null;

    /// <summary>Filter of the list with the known addresses.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(KnownAddresses))]
    public partial string AddressFilter { get; set; } = "";

    public IReadOnlyList<string> KnownAddresses => [.. NotificationDatabase.Actions.Where(a => a.Contains(AddressFilter.Trim(), StringComparison.OrdinalIgnoreCase))];

    /// <summary>The pages that the notification with the web browser offers.</summary>
    public ObservableCollection<NotificationBookmark> Bookmarks { get; } = [new("Al-Azif", "https://ithaqua.exploit.menu/"), new("@SvenGDK", "https://twitter.com/SvenGDK")];

    [ObservableProperty]
    public partial string BookmarkName { get; set; } = "";

    [ObservableProperty]
    public partial string BookmarkAddress { get; set; } = "";

    public BackupChoiceView Backups => new(backups);

    public override void OnShown()
    {
        Address.Refresh();
        AddHostBookmark();
        RefreshBackups();
    }

    /// <summary>The console reads the list again when it is opened. This was tried with firmware 10.01.</summary>
    private static string LookText => T("Open the notifications on the PS5. If they have not changed, restart the console.");

    [RelayCommand]
    private async Task LoadAsync()
    {
        if (!Address.IsComplete()) return;
        IReadOnlyList<NotificationEntry>? entries = null;
        await RunJobAsync(T("Load the notifications"), async operation =>
        {
            await using var ftp = await ConsoleFtp.ConnectAsync(Address.Address, operation.Token);
            using var folder = new WorkFolder();
            string? file = await SaveCopyAsync(ftp, NotificationDatabase.RemotePath, folder, operation) ?? throw new UserException(T($"The console has no {NotificationDatabase.RemotePath}."));
            var found = NotificationDatabase.Users(file).ToList();
            if (found.Count == 0 && await SaveCopyAsync(ftp, NotificationDatabase.OldRemotePath, folder, operation) is { } old)
            {
                operation.Log(T("The new list has no users yet. They are read from notification.db."));
                found = [.. NotificationDatabase.Users(old)];
            }
            if (found.Count == 0) throw new UserException(T("No user has notifications yet. Take a screenshot on the console, which creates one, and load again."));
            users = found;
            entries = NotificationDatabase.List(file);
            return null;
        });
        if (entries is null) return;
        ShowEntries(entries);
        Users.Clear();
        Users.Add(new NotificationUser((long?)null));
        foreach (long user in users) Users.Add(new NotificationUser(user));
        User = Users[0];
        IsLoaded = true;
    }

    [RelayCommand]
    private void AddReady(NotificationBookmark link) => AddLink(link.Name, link.Url);

    [RelayCommand]
    private void AddOwn()
    {
        string name = LinkName.Trim(), address = LinkAddress.Trim();
        LinkError = name.Length == 0 || address.Length == 0 ? T("Enter a name and an address.")
            : !address.Contains(':') || address.Contains(' ') ? T("The address needs a scheme such as pssettings: or https:, and no spaces.")
            : address.EndsWith('=') ? T("This address needs a value at its end, for example a title ID.") : null;
        if (LinkError is not null) return;
        AddLink(name, address);
        (LinkName, LinkAddress) = ("", "");
    }

    [RelayCommand]
    private void AddBrowser()
    {
        if (User is not { } user || Bookmarks.Count == 0) return;
        var bookmarks = Bookmarks.ToList();
        var targets = Targets(user);
        Pending.Add(new PendingChange(T("Web browser"), Sentences(Sentence(ListOf(bookmarks.Select(b => b.Name))), user.ToString()), false) { Apply = (c, t) => NotificationDatabase.AddBrowser(c, t, targets, bookmarks) });
    }

    [RelayCommand]
    private void ChooseAddress(string address) => LinkAddress = address;

    [RelayCommand]
    private void AddBookmark()
    {
        string name = BookmarkName.Trim(), address = BookmarkAddress.Trim();
        if (name.Length == 0 || Checks.WebAddress(address) is not null) { AppHost.Toasts.Error(T("Enter a name and an address that starts with http:// or https://.")); return; }
        Bookmarks.Add(new NotificationBookmark(name, address));
        (BookmarkName, BookmarkAddress) = ("", "");
    }

    [RelayCommand]
    private void RemoveBookmark(NotificationBookmark bookmark) => Bookmarks.Remove(bookmark);

    /// <summary>Marks a notification of the console for removal.</summary>
    [RelayCommand]
    private void Remove(NotificationEntry entry)
    {
        if (Pending.Any(p => p.Entry == entry.Id)) return;
        Pending.Add(new PendingChange(entry.Text, Sentences(T("Will be removed."), new NotificationUser(entry.User).ToString()), true) { Entry = entry.Id, Apply = (c, t) => NotificationDatabase.Remove(c, t, entry.Id) });
    }

    [RelayCommand]
    private void TakeBack(PendingChange change) => Pending.Remove(change);

    /// <summary>Loads the file again, changes it and writes it back at once, so the console has as little time as possible to write to it.</summary>
    [RelayCommand]
    private async Task SaveAsync()
    {
        if (!Address.IsComplete() || Pending.Count == 0) return;
        if (!await AppHost.Dialogs.ConfirmAsync(T("Write the notifications"), T(Pending.Count, $"{Pending.Count} change will be written to the PS5 at {Address.Host}. Notifications that arrive at that moment can be lost.",
            $"{Pending.Count} changes will be written to the PS5 at {Address.Host}. Notifications that arrive at that moment can be lost."), T("Write"))) return;
        var changes = Pending.ToList();
        IReadOnlyList<NotificationEntry>? entries = null;
        await RunJobAsync(T("Write the notifications", "name of a running job"), async operation =>
        {
            await using var ftp = await ConsoleFtp.ConnectAsync(Address.Address, operation.Token);
            var backup = ConsoleBackup.Create(ftp.Host, NotificationDatabase.ToolId, T(changes.Count, $"{changes.Count} notification changed", $"{changes.Count} notifications changed"));
            using var database = await ConsoleDatabase.DownloadAsync(ftp, NotificationDatabase.RemotePath, backup, operation);
            var known = NotificationDatabase.List(database.WorkFile).Select(e => e.Id).ToHashSet();
            database.Change((connection, transaction) =>
            {
                foreach (var change in changes)
                {
                    if (change.Entry is { } id && !known.Contains(id)) { operation.Log(T($"{change.Text}: the notification is already gone.")); continue; }
                    change.Apply(connection, transaction);
                    operation.Log(change.IsRemoval ? T($"Removed: {change.Text}") : T($"Added: {change.Text}"));
                }
            });
            await database.UploadAsync(ftp, operation);
            entries = NotificationDatabase.List(database.WorkFile);
            return new ToolResult(Sentences(T("The notifications were written."), LookText)) { OutputPath = backup.Folder };
        });
        if (entries is null) return;
        foreach (var change in changes) Pending.Remove(change);
        ShowEntries(entries);
        RefreshBackups();
    }

    [RelayCommand]
    private async Task RestoreAsync()
    {
        if (backups.Backup is not { } backup || !Address.IsComplete()) return;
        string text = T($"The notifications from the backup \"{backup.Title}\" will be written to the PS5 at {Address.Host}. Newer ones will be lost.");
        if (!await AppHost.Dialogs.ConfirmAsync(T("Restore the notifications"), text, T("Restore"), dangerous: true)) return;
        await RunJobAsync(T("Restore the notifications", "name of a running job"), async operation =>
        {
            await using var ftp = await ConsoleFtp.ConnectAsync(Address.Address, operation.Token);
            await backup.RestoreAsync(ftp, operation);
            return new ToolResult(Sentences(T("The old notifications are back."), LookText));
        });
    }

    private void AddLink(string name, string address)
    {
        if (User is not { } user) return;
        var targets = Targets(user);
        Pending.Add(new PendingChange(name, Sentences(Sentence(address), user.ToString()), false) { Apply = (c, t) => NotificationDatabase.AddLink(c, t, targets, name, address) });
    }

    private IReadOnlyCollection<long> Targets(NotificationUser user) => user.Id is { } id ? [id] : [.. users];

    private void ShowEntries(IReadOnlyList<NotificationEntry> entries)
    {
        Entries.Clear();
        foreach (var entry in entries) Entries.Add(entry);
        EntryCount = T(entries.Count, $"{entries.Count} notification", $"{entries.Count} notifications");
    }

    private void RefreshBackups()
    {
        backups.Refresh();
        OnPropertyChanged(nameof(Backups));
    }

    /// <summary>The host page of the project is on its download server, whose address is not part of the source code.</summary>
    private void AddHostBookmark()
    {
        const string Name = "PS Multi Tools Host";
        if (DownloadServer.Address is { } server && Bookmarks.All(b => b.Name != Name)) Bookmarks.Insert(0, new NotificationBookmark(Name, server + "/ps5ex/"));
    }

    /// <summary>Copies a database with its journal for reading.</summary>
    private static async Task<string?> SaveCopyAsync(ConsoleFtp ftp, string remote, WorkFolder folder, Operation operation)
    {
        string local = Path.Combine(folder.Path, RemotePath.NameOf(remote));
        foreach (string suffix in new[] { "", "-wal" })
            if (await ftp.FindAsync(remote + suffix, operation.Token) is not null) await ftp.DownloadFileAsync(remote + suffix, local + suffix, operation);
        return File.Exists(local) ? local : null;
    }

    /// <summary>A folder in the cache for one job.</summary>
    private sealed class WorkFolder : IDisposable
    {
        public string Path { get; } = AppPaths.CacheFolder("Databases", Guid.NewGuid().ToString("N"));

        public void Dispose()
        {
            try { Directory.Delete(Path, recursive: true); }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { AppLog.Error($"{Path} could not be deleted", ex); }
        }
    }
}
