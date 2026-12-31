using System.Buffers;
using System.Globalization;
using System.Net.Sockets;
using System.Text;
using FluentFTP;
using FluentFTP.Exceptions;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Net;

/// <summary>A file or folder on a console.</summary>
public sealed record FtpEntry(string Path, string Name, bool IsFolder, bool IsLink, long Size, DateTime Modified)
{
    /// <summary>Permissions as octal number such as 755, or null when the server does not send them.</summary>
    public int? Mode { get; init; }

    /// <summary>Owner of the file, "" when the server does not send it.</summary>
    public string Owner { get; init; } = "";
}

/// <summary>A file or folder that could not be transferred.</summary>
public sealed record FtpFailure(string Path, string Reason);

/// <summary>What a folder transfer has done.</summary>
public sealed record FtpFolderResult(int Files, long Bytes, int Skipped, IReadOnlyList<FtpFailure> Failures);

/// <summary>
/// FTP connection to a console. Plain FTP, passive, UTF-8. Commands of several callers run one after the other.
/// Works with ftpsrv, etaHEN, FTPS5, GoldHEN and webMAN MOD: it only uses commands that all of them know, and it asks for sizes
/// with a folder list, because some of these servers answer SIZE in a wrong format.
/// </summary>
public sealed class ConsoleFtp : IAsyncDisposable
{
    private const int BufferSize = 1 << 18;
    private const int MaxAttempts = 4;
    private const int MaxDepth = 60;

    /// <summary>Time limits for answers in milliseconds: simple commands, answers that need work on the console, and the answer after a broken transfer.</summary>
    private const int CommandTime = 20_000, SlowTime = 120_000, BrokenTime = 1500;
    private readonly SemaphoreSlim gate = new(1, 1);
    private readonly string user;
    private readonly string password;
    private ExactClient? client;
    private bool disposed;

    private ConsoleFtp(ConsoleAddress address, int port) => (Host, Port, user, password) = (address.Host.Trim(), port, address.FtpUser, address.FtpPassword);

    public string Host { get; }

    public int Port { get; }

    /// <summary>Connects and logs in.</summary>
    public static async Task<ConsoleFtp> ConnectAsync(ConsoleAddress address, CancellationToken token)
    {
        CheckAddress(address);
        if (!HostNames.IsValidPort(address.FtpPort)) throw new UserException(T("Enter an FTP port from 1 to 65535."));
        var connection = new ConsoleFtp(address, address.FtpPort);
        try
        {
            await connection.OpenAsync(token).ConfigureAwait(false);
            return connection;
        }
        catch
        {
            await connection.DisposeAsync().ConfigureAwait(false);
            throw;
        }
    }

    /// <summary>Connects to the first FTP server that answers: the port of the settings, then the usual ports 2121 (ftpsrv, GoldHEN) and 1337 (etaHEN, FTPS5).</summary>
    public static async Task<ConsoleFtp> ConnectToAnyAsync(ConsoleAddress address, CancellationToken token)
    {
        CheckAddress(address);
        int[] ports = [.. new[] { address.FtpPort, 2121, 1337 }.Where(HostNames.IsValidPort).Distinct()];
        // All ports are asked at once. As soon as the first one of the list answers, the others do not matter.
        using var rest = CancellationTokenSource.CreateLinkedTokenSource(token);
        var answers = ports.Select(p => PayloadSender.IsOpenAsync(address.Host, p, TimeSpan.FromSeconds(3), rest.Token)).ToArray();
        int found = -1;
        for (int i = 0; i < ports.Length && found < 0; i++) if (await answers[i].ConfigureAwait(false)) found = i;
        await rest.CancelAsync().ConfigureAwait(false);
        if (found < 0) throw new UserException(T($"No FTP server answers at {address.Host}, ports {ListOf(ports.Select(p => p.ToString(CultureInfo.InvariantCulture)))}. Start the FTP payload on the console and check the address."));
        return await ConnectAsync(new ConsoleAddress { Host = address.Host, FtpPort = ports[found], FtpUser = address.FtpUser, FtpPassword = address.FtpPassword }, token).ConfigureAwait(false);
    }

    /// <summary>Files and folders of a folder, folders first, sorted by name. Fails when the folder does not exist.</summary>
    /// <param name="withRights">Asks a second time for permissions and owners when the first list has none.</param>
    public Task<IReadOnlyList<FtpEntry>> ListAsync(string folder, CancellationToken token, bool withRights = false)
        => RunAsync(T($"{folder} could not be listed."), c => ListCoreAsync(c, RemotePath.Clean(folder), token, withRights), token);

    /// <summary>The entry of a path, or null when it does not exist.</summary>
    public Task<FtpEntry?> FindAsync(string path, CancellationToken token) => RunAsync(T($"{path} could not be checked."), c => FindCoreAsync(c, RemotePath.Clean(path), token), token);

    public async Task<bool> ExistsAsync(string path, CancellationToken token) => await FindAsync(path, token).ConfigureAwait(false) is not null;

    /// <summary>A small file in memory, or null when it does not exist.</summary>
    public Task<byte[]?> ReadAsync(string path, CancellationToken token, int maxSize = 32 << 20)
    {
        path = RemotePath.Clean(path);
        return RunAsync(T($"{path} could not be read."), async c =>
        {
            using var data = new MemoryStream();
            try
            {
                await ReceiveAsync(c, path, data, 0, _ => { if (data.Length > maxSize) throw new UserException(T($"{path} is larger than {ByteSize.Format(maxSize)}.")); }, token).ConfigureAwait(false);
                return data.ToArray();
            }
            catch (FtpCommandException ex) when (IsRefusal(ex) && ex.CompletionCode.StartsWith('5'))
            {
                if (SaysMissing(ex.Message) || await FindCoreAsync(c, path, token).ConfigureAwait(false) is null) return null;
                throw;
            }
        }, token);
    }

    /// <summary>
    /// Writes a small file directly under its name, so an existing file keeps its owner and permissions. Creates missing folders and checks the size afterwards.
    /// </summary>
    public Task WriteAsync(string path, ReadOnlyMemory<byte> data, CancellationToken token)
    {
        path = RemotePath.Clean(path);
        return RunAsync(T($"{path} could not be written."), async c =>
        {
            using var source = new MemoryStream(data.ToArray(), writable: false);
            await StoreWithFolderAsync(c, path, source, null, token).ConfigureAwait(false);
            await CheckSizeAsync(c, path, data.Length, IsSelf(data.Span), token).ConfigureAwait(false);
            return true;
        }, token);
    }

    /// <summary>Downloads one file. A broken connection is continued where it stopped.</summary>
    public async Task DownloadFileAsync(string remote, string local, Operation operation)
    {
        var entry = await FindAsync(remote, operation.Token).ConfigureAwait(false) ?? throw new UserException(T($"{remote} does not exist on the console."));
        if (entry.IsFolder) throw new UserException(T($"{remote} is a folder, not a file."));
        operation.Report(0, Math.Max(1, entry.Size), T($"Downloading {entry.Name}"));
        await DownloadAsync(entry, local, new TransferStatus(operation, entry.Size), entry.Name).ConfigureAwait(false);
        operation.Report(1, 1);
    }

    /// <summary>
    /// Downloads the content of a folder into a local folder. All files are tried. Files that failed end up in the result when <paramref name="keepGoing"/> is set,
    /// otherwise an error names them at the end. Links are left out.
    /// </summary>
    /// <param name="filter">Returns false for files and folders to leave out.</param>
    /// <param name="skipComplete">Leaves out files that exist on the computer with the same size, to continue an earlier download.</param>
    public async Task<FtpFolderResult> DownloadFolderAsync(string remote, string local, Operation operation, Func<FtpEntry, bool>? filter = null, bool keepGoing = false, bool skipComplete = false)
    {
        string root = RemotePath.Clean(remote);
        var entries = await ListTreeAsync(root, operation, filter).ConfigureAwait(false);
        var files = entries.Where(e => !e.IsFolder && !e.IsLink).ToList();
        foreach (var link in entries.Where(e => e.IsLink)) operation.Log(T($"{link.Path} is a link and was left out."));
        long total = files.Sum(f => f.Size), copied = 0;
        Folders.Create(local);
        DiskSpace.Require(local, total);
        foreach (var folder in entries.Where(e => e.IsFolder)) Folders.Create(FileNames.CombineInside(local, RemotePath.Relative(root, folder.Path)));
        var targets = FileNames.Distinct(files.Select(f => FileNames.CombineInside(local, RemotePath.Relative(root, f.Path))));

        var status = new TransferStatus(operation, total);
        var failures = new List<FtpFailure>();
        int count = 0, skipped = 0;
        for (int i = 0; i < files.Count; i++)
        {
            var file = files[i];
            operation.ThrowIfCancelled();
            string target = targets[i];
            if (skipComplete && new FileInfo(target) is { Exists: true } existing && existing.Size == file.Size)
            {
                skipped++;
                status.Add(file.Size, counts: false);
                continue;
            }
            long before = status.Done;
            try
            {
                await DownloadAsync(file, target, status, T($"{file.Name} ({i + 1} of {files.Count})")).ConfigureAwait(false);
                count++;
                copied += file.Size;
            }
            catch (UserException ex)
            {
                if (!await IsAliveAsync(operation.Token).ConfigureAwait(false)) throw;
                failures.Add(new FtpFailure(file.Path, ex.Message));
                operation.Log(Titled(file.Path, ex.Message));
            }
            status.Set(before + file.Size);
        }
        if (failures.Count > 0 && !keepGoing) throw new UserException(Summary(failures, T(failures.Count, $"{failures.Count} of {files.Count} files could not be downloaded.", $"{failures.Count} of {files.Count} files could not be downloaded.")));
        operation.Report(1, 1);
        return new FtpFolderResult(count, copied, skipped, failures);
    }

    /// <summary>
    /// Uploads one file. While it runs the data is in "name.part", so an existing file is only replaced by a complete one. Creates missing folders.
    /// </summary>
    public async Task UploadFileAsync(string local, string remote, Operation operation)
    {
        remote = RemotePath.Clean(remote);
        var info = new FileInfo(local);
        if (!info.Exists) throw new UserException(T($"The file {local} does not exist."));
        string name = RemotePath.NameOf(remote);
        operation.Report(0, Math.Max(1, info.Size), T($"Uploading {name}"));
        await UploadAsync(local, remote, new TransferStatus(operation, info.Size), name).ConfigureAwait(false);
        operation.Report(1, 1);
    }

    /// <summary>Uploads the content of a local folder into a folder on the console, which is created when it is missing. Existing files are replaced.</summary>
    public async Task<FtpFolderResult> UploadFolderAsync(string local, string remote, Operation operation, bool keepGoing = false)
    {
        string root = RemotePath.Clean(remote);
        if (!Directory.Exists(local)) throw new UserException(T($"The folder {local} does not exist."));
        operation.Begin(T($"Reading {Path.GetFileName(Path.TrimEndingDirectorySeparator(local))}"));
        var files = FolderTree.Files(local).Select(f => (Local: f.FullName, Remote: RemotePath.Combine(root, Path.GetRelativePath(local, f.FullName)), f.Size)).ToList();
        string[] folders = [root, .. FolderTree.Folders(local).Select(d => RemotePath.Combine(root, Path.GetRelativePath(local, d))).Order(StringComparer.Ordinal)];
        foreach (string folder in folders)
        {
            operation.ThrowIfCancelled();
            await CreateFolderAsync(folder, operation.Token).ConfigureAwait(false);
        }

        var status = new TransferStatus(operation, files.Sum(f => f.Size));
        var failures = new List<FtpFailure>();
        long copied = 0;
        for (int i = 0; i < files.Count; i++)
        {
            var (source, target, length) = files[i];
            operation.ThrowIfCancelled();
            long before = status.Done;
            try
            {
                await UploadAsync(source, target, status, T($"{RemotePath.NameOf(target)} ({i + 1} of {files.Count})")).ConfigureAwait(false);
                copied += length;
            }
            catch (UserException ex)
            {
                if (!await IsAliveAsync(operation.Token).ConfigureAwait(false)) throw;
                failures.Add(new FtpFailure(target, ex.Message));
                operation.Log(Titled(target, ex.Message));
            }
            status.Set(before + length);
        }
        if (failures.Count > 0 && !keepGoing) throw new UserException(Summary(failures, T(failures.Count, $"{failures.Count} of {files.Count} files could not be uploaded.", $"{failures.Count} of {files.Count} files could not be uploaded.")));
        operation.Report(1, 1);
        return new FtpFolderResult(files.Count - failures.Count, copied, 0, failures);
    }

    /// <summary>Creates a folder with all missing parents. An existing folder is fine.</summary>
    public Task CreateFolderAsync(string path, CancellationToken token)
        => RunAsync(T($"The folder {path} could not be created."), async c => { await CreateFolderCoreAsync(c, RemotePath.Clean(path), token).ConfigureAwait(false); return true; }, token);

    /// <summary>Renames or moves a file or folder. An existing file with the new name is replaced.</summary>
    public Task RenameAsync(string from, string to, CancellationToken token)
        => RunAsync(T($"{from} could not be renamed."), async c => { await RenameCoreAsync(c, RemotePath.Clean(from), RemotePath.Clean(to), token).ConfigureAwait(false); return true; }, token);

    public Task DeleteFileAsync(string path, CancellationToken token)
        => RunAsync(T($"{path} could not be deleted."), async c => { await CommandAsync(c, "DELE " + RemotePath.Clean(path), token).ConfigureAwait(false); return true; }, token);

    /// <summary>
    /// Deletes a folder with everything in it. Links are removed, the files behind them stay.
    /// </summary>
    public async Task DeleteFolderAsync(string path, Operation operation)
    {
        path = RemotePath.Clean(path);
        if (path == "/") throw new UserException(T("The root folder of the console cannot be deleted."));
        operation.Begin(T($"Deleting {RemotePath.NameOf(path)}"));
        int count = 0;
        await DeleteAsync(path, 0).ConfigureAwait(false);

        async Task DeleteAsync(string folder, int depth)
        {
            operation.ThrowIfCancelled();
            // The servers list a link to a folder like a real folder. DELE removes such a link and fails for a folder with content, so nothing behind a link is touched.
            if (await RunAsync(T($"{folder} could not be deleted."), c => TryAsync(c, "DELE " + folder, operation.Token), operation.Token).ConfigureAwait(false)) return;
            if (depth > MaxDepth) throw new UserException(T($"{folder} is nested too deeply."));
            foreach (var entry in await ListAsync(folder, operation.Token).ConfigureAwait(false))
            {
                if (entry.IsFolder) { await DeleteAsync(entry.Path, depth + 1).ConfigureAwait(false); continue; }
                await DeleteFileAsync(entry.Path, operation.Token).ConfigureAwait(false);
                if (++count % 10 == 0) operation.Begin(T(count, $"Deleting {RemotePath.NameOf(path)}, {count} file deleted", $"Deleting {RemotePath.NameOf(path)}, {count} files deleted"));
            }
            await RunAsync(T($"{folder} could not be deleted."), c => CommandAsync(c, "RMD " + folder, operation.Token), operation.Token).ConfigureAwait(false);
        }
    }

    /// <summary>All files and folders below a folder. Folders come before their content.</summary>
    /// <param name="filter">Returns false for files and folders to leave out.</param>
    public async Task<IReadOnlyList<FtpEntry>> ListTreeAsync(string folder, Operation operation, Func<FtpEntry, bool>? filter = null)
    {
        folder = RemotePath.Clean(folder);
        var found = new List<FtpEntry>();
        operation.Begin(T($"Reading {folder}"));
        await ReadAsync(folder, 0).ConfigureAwait(false);
        return found;

        async Task ReadAsync(string path, int depth)
        {
            foreach (var entry in await ListAsync(path, operation.Token).ConfigureAwait(false))
            {
                operation.ThrowIfCancelled();
                if (filter?.Invoke(entry) == false) continue;
                found.Add(entry);
                if (found.Count % 200 == 0) operation.Begin(ListOf([T($"Reading {folder}"), Counts.Entries(found.Count)]));
                if (!entry.IsFolder || entry.IsLink) continue;
                // Links that point to a parent folder would never end.
                if (depth >= MaxDepth) operation.Log(T($"{entry.Path} is nested too deeply and was left out."));
                else await ReadAsync(entry.Path, depth + 1).ConfigureAwait(false);
            }
        }
    }

    /// <summary>Sends a raw command such as "SITE CHMOD 755 /data/x" and returns the text of the answer. Fails when the console refuses it.</summary>
    public Task<string> SendCommandAsync(string command, CancellationToken token)
        => RunAsync(T($"The console refused the command {command.Split(' ')[0]}."), async c => TextOf(await CommandAsync(c, command, token).ConfigureAwait(false)), token);

    /// <summary>Sends a raw command. The first value tells whether the console accepted it.</summary>
    public Task<(bool Accepted, string Answer)> TryCommandAsync(string command, CancellationToken token) => RunAsync(T("The command failed."), async c =>
    {
        CheckText(command);
        var reply = await c.Execute(command, token).ConfigureAwait(false);
        return (reply.Success, TextOf(reply));
    }, token);

    public async ValueTask DisposeAsync()
    {
        if (disposed) return;
        disposed = true;
        if (client is { IsConnected: true } connected)
        {
            // A console that was switched off must not hold up the page.
            using var limit = new CancellationTokenSource(TimeSpan.FromSeconds(1));
            try { await connected.Disconnect(limit.Token).ConfigureAwait(false); }
            catch (Exception ex) when (IsConnectionError(ex) || ex is OperationCanceledException or FtpException) { /* The console is gone already. */ }
        }
        Drop();
    }

    private static void CheckAddress(ConsoleAddress address)
    {
        if (!address.HasHost) throw new UserException(T("Enter the IP address of the console first."));
        if (!HostNames.IsValid(address.Host.Trim())) throw new UserException(T($"{address.Host} is not a valid IP address."));
    }

    private ExactClient CreateClient() => new(Host, user, password, Port, new FtpConfig
    {
        EncryptionMode = FtpEncryptionMode.None,
        DataConnectionEncryption = false,
        // The address in the answer to PASV is ignored: it is wrong on consoles with LAN and WLAN.
        DataConnectionType = FtpDataConnectionType.PASVEX,
        ConnectTimeout = 5000,
        DataConnectionConnectTimeout = 8000,
        ReadTimeout = CommandTime,
        DataConnectionReadTimeout = 30000,
        SocketKeepAlive = true,
        SelfConnectMode = FtpSelfConnectMode.Never,
        ListingCulture = CultureInfo.InvariantCulture,
        // This would decode "%20" in file names. Control characters are refused in CheckText instead.
        SanitizeMode = FtpSanitize.Disabled,
    })
    { Encoding = Encoding.UTF8 };

    private async Task OpenAsync(CancellationToken token)
    {
        Drop();
        var fresh = client = CreateClient();
        try { await fresh.Connect(token).ConfigureAwait(false); }
        catch (Exception ex)
        {
            Drop();
            token.ThrowIfCancellationRequested();
            throw ex is FtpAuthenticationException
                ? new UserException(T($"The FTP server at {Host}:{Port} refused the user name or password."), ex)
                : new UserException(T($"No connection to {Host}:{Port}. Start the FTP payload on the console and check the address."), ex);
        }
    }

    private void Drop()
    {
        var old = client;
        client = null;
        if (old is null) return;
        // Without QUIT: the answer would be waited for although the connection is out of step.
        old.Config.DisconnectWithQuit = false;
        try { old.Dispose(); }
        catch (Exception ex) when (IsConnectionError(ex) || ex is FtpException or InvalidOperationException) { AppLog.Info($"FTP connection closed with an error: {ex.Message}"); }
    }

    /// <summary>
    /// Runs one command. Lost connections are opened again and the command is repeated once. After every other error than a refusal by the server
    /// the connection is dropped, because answers of the interrupted command may still be on the way.
    /// </summary>
    private async Task<TResult> RunAsync<TResult>(string failure, Func<ExactClient, Task<TResult>> command, CancellationToken token, bool repeat = true)
    {
        await gate.WaitAsync(token).ConfigureAwait(false);
        try
        {
            ObjectDisposedException.ThrowIf(disposed, this);
            for (int attempt = 1; ; attempt++)
            {
                if (client is not { IsConnected: true }) await OpenAsync(token).ConfigureAwait(false);
                try { return await command(client!).ConfigureAwait(false); }
                catch (FtpCommandException ex) when (IsRefusal(ex)) { throw new UserException(Sentences(failure, T($"The console answered: {Shorten(ex)}")), ex); }
                catch (Exception ex)
                {
                    // The library reports a closed connection with different errors, sometimes even as a missing object.
                    bool lost = ex is not UserException && (IsConnectionError(ex) || client is not { IsConnected: true });
                    Drop();
                    token.ThrowIfCancellationRequested();
                    if (ex is UserException) throw;
                    if (repeat && attempt == 1 && lost) continue;
                    throw new UserException(Sentences(failure, lost ? T($"The connection to {Host}:{Port} was lost.") : ex.Message), lost && !IsConnectionError(ex) ? new IOException(ex.Message, ex) : ex);
                }
            }
        }
        finally { gate.Release(); }
    }

    /// <summary>Tells a lost connection from an error with one file. Tries to connect again first.</summary>
    public async Task<bool> IsAliveAsync(CancellationToken token)
    {
        try { return await RunAsync("", c => Task.FromResult(c.IsConnected), token).ConfigureAwait(false); }
        catch (UserException) { return false; }
    }

    private static bool IsRefusal(FtpCommandException error) => error.CompletionCode is ['4' or '5', _, _] and not "421" and not "425" and not "426";

    private static bool IsConnectionError(Exception error) => error is IOException or SocketException or TimeoutException or ObjectDisposedException or FtpMissingSocketException
        || error is FtpCommandException { CompletionCode: null or "" or "421" or "425" or "426" } || (error is FtpException { InnerException: { } inner } && IsConnectionError(inner)) || error is OperationCanceledException;

    private static bool SaysMissing(string message) => message.Contains("no such", StringComparison.OrdinalIgnoreCase) || message.Contains("not found", StringComparison.OrdinalIgnoreCase) || message.Contains("exist", StringComparison.OrdinalIgnoreCase);

    /// <summary>"550 No such file". The library puts "Code: 550 Message: " in front of the text.</summary>
    private static string Shorten(FtpCommandException error)
    {
        const string Mark = "Message: ";
        int start = error.Message.StartsWith("Code: ", StringComparison.Ordinal) ? error.Message.IndexOf(Mark, StringComparison.Ordinal) : -1;
        return $"{error.CompletionCode} {(start < 0 ? error.Message : error.Message[(start + Mark.Length)..])}".Trim();
    }

    private static string TextOf(FtpReply reply) => string.Join('\n', $"{reply.InfoMessages}\n{reply.Message}".Split('\n').Select(l => l.Trim()).Where(l => l.Length > 0));

    private static string Summary(List<FtpFailure> failures, string text) => Sentences(text, Sentence(FirstOf([.. failures.Select(f => f.Path)], 6)), failures[0].Reason);

    /// <summary>A line break in a file name would start a second command.</summary>
    private static void CheckText(string text)
    {
        if (text.AsSpan().IndexOfAny('\r', '\n', '\0') >= 0) throw new UserException(T("Names with line breaks cannot be used on the console."));
    }

    private static async Task<FtpReply> CommandAsync(ExactClient c, string command, CancellationToken token)
    {
        CheckText(command);
        var reply = await c.Execute(command, token).ConfigureAwait(false);
        return reply.Success ? reply : throw new FtpCommandException(reply);
    }

    private static async Task<bool> TryAsync(ExactClient c, string command, CancellationToken token)
    {
        try { await CommandAsync(c, command, token).ConfigureAwait(false); return true; }
        catch (FtpCommandException ex) when (IsRefusal(ex)) { return false; }
    }

    private static async Task<IReadOnlyList<FtpEntry>> ListCoreAsync(ExactClient c, string folder, CancellationToken token, bool withRights = false)
    {
        // ftpsrv 0.23 ignores the folder in "MLSD folder" and lists the current one. Changing the current folder first works with all servers.
        await CommandAsync(c, "CWD " + folder, token).ConfigureAwait(false);
        var items = await ListItemsAsync(c, FtpListOption.Auto, token).ConfigureAwait(false);
        var rights = new Dictionary<string, FtpListItem>(StringComparer.Ordinal);
        // ftpsrv sends exact times with MLSD, but permissions and owners only with LIST, which has no years.
        if (withRights && items.Count > 0 && items.TrueForAll(i => i.Chmod == 0))
            foreach (var item in await ListItemsAsync(c, FtpListOption.ForceList, token).ConfigureAwait(false)) rights.TryAdd(item.Name, item);
        return [.. items.Select(i => (Item: i, Rights: rights.GetValueOrDefault(i.Name, i)))
            .Select(e => new FtpEntry(RemotePath.Combine(folder, e.Item.Name), e.Item.Name, e.Item.Type == FtpObjectType.Directory, e.Item.Type == FtpObjectType.Link, Math.Max(0, e.Item.Size), e.Item.Modified)
            {
                Mode = e.Rights.Chmod > 0 ? e.Rights.Chmod : null,
                Owner = e.Rights.RawOwner ?? "",
            })
            .OrderByDescending(e => e.IsFolder).ThenBy(e => e.Name, StringComparer.OrdinalIgnoreCase)];
    }

    /// <summary>The list of the current folder without the entries "." and "..".</summary>
    private static async Task<List<FtpListItem>> ListItemsAsync(ExactClient c, FtpListOption kind, CancellationToken token)
    {
        var items = await c.GetListing(null, kind | FtpListOption.NoPath, token).ConfigureAwait(false);
        // The library hides errors here: a list that was cut off looks like a short list.
        if (c.LastReply is { Success: false } or { Code: null } or { Code: ['1', ..] }) throw new FtpCommandException(c.LastReply);
        RestoreSpaces(items);
        return [.. items.Where(i => i.Name is not (null or "" or "." or ".."))];
    }

    /// <summary>
    /// The library cuts spaces off at both ends of the names in answers to LIST. A command would then hit another file, so they come back from the line of the
    /// server. Names in answers to MLSD are complete.
    /// </summary>
    private static void RestoreSpaces(IEnumerable<FtpListItem> items)
    {
        var lines = items.Where(i => i.Type != FtpObjectType.Link && i.Input is not null && i.Name is { Length: > 0 } && i.Input.TrimEnd().EndsWith(i.Name, StringComparison.Ordinal))
            .Select(i => (Item: i, Before: i.Input.TrimEnd()[..^i.Name.Length])).ToList();
        if (lines.Count == 0) return;
        // Every line has the same number of spaces between the date and the name.
        int between = lines.Min(l => l.Before.Length - l.Before.TrimEnd().Length);
        foreach (var (item, before) in lines) item.Name = item.Input[(before.TrimEnd().Length + between)..];
    }

    private static async Task<FtpEntry?> FindCoreAsync(ExactClient c, string path, CancellationToken token)
    {
        if (path == "/") return new FtpEntry("/", "/", true, false, 0, default);
        try { return (await ListCoreAsync(c, RemotePath.FolderOf(path), token).ConfigureAwait(false)).FirstOrDefault(e => e.Path == path); }
        catch (FtpCommandException ex) when (IsRefusal(ex)) { return null; }
    }

    private static async Task CreateFolderCoreAsync(ExactClient c, string path, CancellationToken token)
    {
        if (path == "/") return;
        try { await CommandAsync(c, "MKD " + path, token).ConfigureAwait(false); return; }
        catch (FtpCommandException ex) when (IsRefusal(ex))
        {
            if (await FindCoreAsync(c, path, token).ConfigureAwait(false) is { } existing)
            {
                if (existing.IsFolder || existing.IsLink) return;
                throw new UserException(T($"{path} is a file, not a folder."));
            }
            string parent = RemotePath.FolderOf(path);
            if (await FindCoreAsync(c, parent, token).ConfigureAwait(false) is not null) throw;
            await CreateFolderCoreAsync(c, parent, token).ConfigureAwait(false);
        }
        await CommandAsync(c, "MKD " + path, token).ConfigureAwait(false);
    }

    private async Task RenameCoreAsync(ExactClient c, string from, string to, CancellationToken token)
    {
        await CommandAsync(c, "RNFR " + from, token).ConfigureAwait(false);
        if (await TryRenameAsync().ConfigureAwait(false)) return;

        // Some file systems do not replace an existing file while they rename. FTPS5 also sends a second answer after the error, so a new connection is needed.
        await OpenAsync(token).ConfigureAwait(false);
        c = client!;
        if (await FindCoreAsync(c, to, token).ConfigureAwait(false) is not { IsFolder: false } || await FindCoreAsync(c, from, token).ConfigureAwait(false) is not { IsFolder: false })
            throw new UserException(T($"{from} could not be renamed to {RemotePath.NameOf(to)}. The console refused it."));
        await CommandAsync(c, "DELE " + to, token).ConfigureAwait(false);
        await CommandAsync(c, "RNFR " + from, token).ConfigureAwait(false);
        await CommandAsync(c, "RNTO " + to, token).ConfigureAwait(false);

        async Task<bool> TryRenameAsync() => await TryAsync(c, "RNTO " + to, token).ConfigureAwait(false);
    }

    /// <summary>Reads a file from an offset to its end and passes each block on. Returns the number of bytes.</summary>
    private static async Task<long> ReceiveAsync(ExactClient c, string path, Stream target, long offset, Action<int> onData, CancellationToken token)
    {
        long received = 0;
        // ftpsrv decrypts system files before it answers.
        await TransferAsync(c, path, () => c.OpenAsync("RETR " + path, offset, token), async (source, buffer) =>
        {
            for (int read; (read = await source.ReadAsync(buffer, token).ConfigureAwait(false)) > 0;)
            {
                try { await target.WriteAsync(buffer.AsMemory(0, read), token).ConfigureAwait(false); }
                catch (IOException ex) { throw LocalError(T("The file could not be saved."), ex); }
                received += read;
                onData(read);
            }
        }, token).ConfigureAwait(false);
        return received;
    }

    private static Task StoreAsync(ExactClient c, string path, Stream source, bool append, Action<int>? onData, CancellationToken token)
        => TransferAsync(c, path, () => c.OpenAsync((append ? "APPE " : "STOR ") + path, 0, token), async (target, buffer) =>
        {
            while (true)
            {
                int read;
                try { read = await source.ReadAsync(buffer, token).ConfigureAwait(false); }
                catch (IOException ex) { throw LocalError(T("The file could not be read."), ex); }
                if (read == 0) break;
                await target.WriteAsync(buffer.AsMemory(0, read), token).ConfigureAwait(false);
                onData?.Invoke(read);
            }
        }, token);

    /// <summary>Opens a data connection, moves the data and reads the final answer.</summary>
    private static async Task TransferAsync(ExactClient c, string path, Func<Task<Stream>> open, Func<Stream, byte[], Task> move, CancellationToken token)
    {
        CheckText(path);
        byte[] buffer = ArrayPool<byte>.Shared.Rent(BufferSize);
        bool opened = false;
        try
        {
            c.Config.ReadTimeout = SlowTime;
            var data = await open().ConfigureAwait(false);
            opened = true;
            // When the data connection breaks, the library waits this long for an answer on a control connection that is often gone as well.
            c.Config.ReadTimeout = BrokenTime;
            await using (data.ConfigureAwait(false)) await move(data, buffer).ConfigureAwait(false);
            c.Config.ReadTimeout = SlowTime;
            var reply = await c.GetReply(token).ConfigureAwait(false);
            if (!reply.Success) throw new FtpCommandException(reply);
        }
        catch (Exception ex) when (opened && ex is not (UserException or OperationCanceledException))
        {
            // The console often gives a reason, for example that its disk is full.
            if (c.LastReply.Code is ['1', ..] && c.IsConnected)
            {
                try { await c.GetReply(token).ConfigureAwait(false); }
                catch (Exception late) when (IsConnectionError(late) || late is FtpException or InvalidOperationException) { AppLog.Info($"{path}: no answer after a broken transfer"); }
            }
            if (c.LastReply.Code is ['4' or '5', ..]) throw new FtpCommandException(c.LastReply);
            throw;
        }
        finally
        {
            c.Config.ReadTimeout = CommandTime;
            ArrayPool<byte>.Shared.Return(buffer);
        }
    }

    /// <summary>Stores a file and creates its folder when the first attempt is refused.</summary>
    private static async Task StoreWithFolderAsync(ExactClient c, string path, Stream source, Action<int>? onData, CancellationToken token)
    {
        try { await StoreAsync(c, path, source, append: false, onData, token).ConfigureAwait(false); return; }
        catch (FtpCommandException ex) when (IsRefusal(ex) && source.Position == 0)
        {
            string folder = RemotePath.FolderOf(path);
            if (await FindCoreAsync(c, folder, token).ConfigureAwait(false) is not null) throw;
            await CreateFolderCoreAsync(c, folder, token).ConfigureAwait(false);
        }
        await StoreAsync(c, path, source, append: false, onData, token).ConfigureAwait(false);
    }

    private static async Task CheckSizeAsync(ExactClient c, string path, long size, bool isSelf, CancellationToken token)
    {
        // ftpsrv lists signed programs with the size of the program inside.
        if (isSelf) return;
        var entry = await FindCoreAsync(c, path, token).ConfigureAwait(false) ?? throw new UserException(T($"{path} is missing after the upload."));
        if (entry.Size != size) throw new UserException(T($"Only {entry.Size} of {size} bytes of {entry.Name} arrived. Check the free space on the console."));
    }

    /// <summary>An error of the disk. It carries no inner exception, because that would look like a lost connection and start the transfer again.</summary>
    private static UserException LocalError(string text, IOException error)
    {
        AppLog.Error(text, error);
        return new UserException(Sentences(text, UserException.Describe(error)));
    }

    private static bool IsSelf(ReadOnlySpan<byte> head) => head.Length >= 4 && head.U32Be(0) is 0x4F153D1D or 0x5414F5EE;

    private async Task DownloadAsync(FtpEntry file, string local, TransferStatus status, string label)
    {
        var token = status.Token;
        using var output = new OutputFile(local, file.Size);
        long start = status.Done;
        for (int attempt = 1; ; attempt++)
        {
            long before = output.Stream.Length;
            status.Set(start + before);
            try
            {
                await RunAsync(T($"{file.Name} could not be downloaded."), c => ReceiveAsync(c, file.Path, output.Stream, before, n => status.Add(n, label), token), token, repeat: false).ConfigureAwait(false);
                break;
            }
            catch (UserException ex) when (attempt < MaxAttempts && ex.InnerException is { } inner && (IsConnectionError(inner) || (before > 0 && inner is FtpCommandException)))
            {
                // FTPS5 does not know REST and refuses to continue, so the file starts again.
                if (inner is FtpCommandException refused && IsRefusal(refused)) output.Stream.SetLength(0);
                else if (output.Stream.Length > before) attempt = 1;
                output.Stream.Position = output.Stream.Length;
                AppLog.Info($"{file.Path}: transfer continues at {output.Stream.Length} after: {inner.Message}");
                await Task.Delay(TimeSpan.FromMilliseconds(400 * attempt), token).ConfigureAwait(false);
            }
        }
        // Files that change and system files that are decrypted while they are sent have another size than the list says.
        if (output.Stream.Length != file.Size && file.Size > 0) status.Operation.Log(T($"{file.Path}: {output.Stream.Length} bytes received, {file.Size} bytes listed."));
        output.Commit();
        if (file.Modified.Year > 1980) File.SetLastWriteTime(local, file.Modified);
    }

    private async Task UploadAsync(string local, string remote, TransferStatus status, string label)
    {
        var token = status.Token;
        FileStream source;
        try { source = new FileStream(local, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 20, FileOptions.Asynchronous | FileOptions.SequentialScan); }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { throw new UserException(T($"{Path.GetFileName(local)} could not be read. {UserException.Describe(ex)}"), ex); }
        await using var _ = source.ConfigureAwait(false);
        bool isSelf = IsSelf(source.ReadUpTo(0, 4));
        string name = RemotePath.NameOf(remote), folder = RemotePath.FolderOf(remote);
        string part = RemotePath.Combine(folder, Encoding.UTF8.GetByteCount(name) <= 245 ? name + ".part" : $"{Guid.NewGuid():N}.part");
        long start = status.Done;
        try
        {
            bool append = false;
            for (int attempt = 1; ; attempt++)
            {
                long before = source.Position = append ? source.Position : 0;
                status.Set(start + before);
                try
                {
                    await RunAsync(T($"{name} could not be uploaded."), async c =>
                    {
                        if (append) await StoreAsync(c, part, source, append: true, n => status.Add(n, label), token).ConfigureAwait(false);
                        else await StoreWithFolderAsync(c, part, source, n => status.Add(n, label), token).ConfigureAwait(false);
                        await CheckSizeAsync(c, part, source.Length, isSelf, token).ConfigureAwait(false);
                        return true;
                    }, token, repeat: false).ConfigureAwait(false);
                    break;
                }
                catch (UserException ex) when (attempt < MaxAttempts && ex.InnerException is { } inner && (IsConnectionError(inner) || (append && inner is FtpCommandException)))
                {
                    await Task.Delay(TimeSpan.FromMilliseconds(400 * attempt), token).ConfigureAwait(false);
                    // What the console has stored is kept. Servers without APPE start again.
                    bool restart = isSelf || (append && inner is FtpCommandException refused && IsRefusal(refused));
                    long stored = restart ? 0 : (await FindAsync(part, token).ConfigureAwait(false))?.Size ?? 0;
                    append = stored > 0 && stored <= source.Position;
                    if (append && stored > before) attempt = 1;
                    source.Position = append ? stored : 0;
                    AppLog.Info($"{remote}: transfer continues at {source.Position} after: {inner.Message}");
                }
            }
            await RenameAsync(part, remote, token).ConfigureAwait(false);
        }
        catch
        {
            await RemoveQuietlyAsync(part).ConfigureAwait(false);
            throw;
        }
    }

    /// <summary>Deletes a partial file after an error or a cancelled upload.</summary>
    private async Task RemoveQuietlyAsync(string path)
    {
        using var limit = new CancellationTokenSource(TimeSpan.FromSeconds(6));
        try { await RunAsync("", c => TryAsync(c, "DELE " + path, limit.Token), limit.Token, repeat: false).ConfigureAwait(false); }
        catch (Exception ex) when (ex is UserException or OperationCanceledException) { AppLog.Info($"{path} could not be deleted on the console: {ex.Message}"); }
    }

    /// <summary>The library cuts spaces off at both ends of a path before it opens a transfer. Here the command goes to the server as it is.</summary>
    private sealed class ExactClient(string host, string user, string password, int port, FtpConfig config) : AsyncFtpClient(host, user, password, port, config)
    {
        /// <summary>Opens the data connection for a command such as "RETR /data/x". The final answer of the server has to be read afterwards.</summary>
        public async Task<Stream> OpenAsync(string command, long offset, CancellationToken token)
        {
            await SetDataTypeAsync(FtpDataType.Binary, token).ConfigureAwait(false);
            var data = await OpenDataStreamAsync(command, offset, token).ConfigureAwait(false);
            // The library does the same behind its own transfers.
            Status.IgnoreStaleData = true;
            return data;
        }
    }
}

/// <summary>Progress of a transfer with speed and remaining time. The text changes twice per second.</summary>
internal sealed class TransferStatus(Operation operation, long total)
{
    private long lastTick = Environment.TickCount64;
    private long window;
    private double speed;

    public Operation Operation => operation;

    public CancellationToken Token => operation.Token;

    public long Done { get; private set; }

    /// <summary>Counts finished bytes. <paramref name="counts"/> is false for skipped files, so they do not change the speed.</summary>
    public void Add(long bytes, string? label = null, bool counts = true)
    {
        Done += bytes;
        if (counts) window += bytes;
        long now = Environment.TickCount64;
        string? text = null;
        if (now - lastTick >= 500 && label is not null)
        {
            double current = window * 1000.0 / (now - lastTick);
            speed = speed <= 0 ? current : (speed * 0.7) + (current * 0.3);
            (lastTick, window) = (now, 0);
            text = ListOf([label, ByteSize.FormatSpeed(speed), total > Done && speed > 1 ? T($"{ByteSize.FormatTime(TimeSpan.FromSeconds((total - Done) / speed))} left") : ""]);
        }
        operation.Report(Math.Min(Done, total), Math.Max(1, total), text);
    }

    public void Set(long done) => Done = done;
}
