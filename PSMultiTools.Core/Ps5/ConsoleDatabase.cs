using Microsoft.Data.Sqlite;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Net;

namespace PSMultiTools.Core.Ps5;

/// <summary>
/// Changes an SQLite file that the running console has open. The file and its journal are downloaded into a dated backup folder that is never changed.
/// The work happens in a copy, which is checked before and after. The upload is tried under a temporary name first, then the existing file is
/// overwritten in place, so it keeps its owner and permissions, and read back. When it differs, the backup is written back.
/// </summary>
/// <remarks>
/// What FTP cannot prevent: everything the console writes to the file between the download and its restart can be lost or mixed with the new data.
/// </remarks>
public sealed class ConsoleDatabase : IDisposable
{
    private const string Journal = "-wal", SharedMemory = "-shm";
    private readonly string remotePath;
    private readonly string workFolder;
    private readonly string original;
    private readonly IReadOnlyList<FtpEntry>? before;

    private ConsoleDatabase(string remotePath, string workFolder, string original, IReadOnlyList<FtpEntry>? before)
        => (this.remotePath, this.workFolder, this.original, this.before) = (remotePath, workFolder, original, before);

    /// <summary>The copy that is changed.</summary>
    public string WorkFile => Path.Combine(workFolder, RemotePath.NameOf(remotePath));

    /// <summary>Downloads the database with its journal files into a backup and checks it. Several databases can share one backup.</summary>
    public static async Task<ConsoleDatabase> DownloadAsync(ConsoleFtp ftp, string remotePath, ConsoleBackup backup, Operation operation)
    {
        string backupFolder = backup.Folder;
        string name = RemotePath.NameOf(remotePath);
        for (int attempt = 1; ; attempt++)
        {
            var files = await FilesAsync(ftp, remotePath, operation.Token).ConfigureAwait(false);
            if (files.Count == 0) throw new UserException(T($"{remotePath} does not exist on the console."));
            foreach (var file in files) await ftp.DownloadFileAsync(file.Path, Path.Combine(backupFolder, file.Name), operation).ConfigureAwait(false);
            if (Compared(await FilesAsync(ftp, remotePath, operation.Token).ConfigureAwait(false)).SequenceEqual(Compared(files)) && Compared(files).All(f => ByteSize.OfFile(Path.Combine(backupFolder, f.Name)) == f.Size))
            {
                backup.Register(name, remotePath, isDatabase: true);
                operation.Log(T($"The original was saved in {backupFolder} ({ListOf(files.Select(f => f.Name))})."));
                return Open(remotePath, Path.Combine(backupFolder, name), files);
            }
            foreach (string suffix in new[] { "", Journal, SharedMemory }) File.Delete(Path.Combine(backupFolder, name + suffix));
            if (attempt == 3) throw new UserException(T($"The console changes {name} all the time. Open the Settings on the console, stay there and try again."));
            operation.Log(T($"{name} changed during the download. Downloading it again."));
            await Task.Delay(1000, operation.Token).ConfigureAwait(false);
        }
    }

    /// <summary>Opens a backup, to write it back to the console.</summary>
    public static ConsoleDatabase FromBackup(ConsoleBackup backup, BackupFile file) => Open(file.RemotePath, backup.PathOf(file.Name), null);

    /// <summary>Runs changes in one transaction. When the action fails, nothing is changed.</summary>
    public void Change(Action<SqliteConnection, SqliteTransaction> change) => Change(WorkFile, change);

    /// <summary>Changes a database on the computer: one transaction, checks before and after, no open file at the end.</summary>
    public static void Change(string file, Action<SqliteConnection, SqliteTransaction> change)
    {
        Use(file, connection =>
        {
            CheckIntegrity(connection, file);
            using (var transaction = connection.BeginTransaction())
            {
                change(connection, transaction);
                transaction.Commit();
            }
            Execute(connection, "PRAGMA wal_checkpoint(TRUNCATE)");
            CheckIntegrity(connection, file);
        });
    }

    /// <summary>Reads from a database on the computer.</summary>
    public static T Read<T>(string file, Func<SqliteConnection, T> read)
    {
        T result = default!;
        Use(file, connection => result = read(connection));
        return result;
    }

    /// <summary>
    /// Writes the copy to the console. Stops before the first change when the console has changed its file since the download.
    /// </summary>
    public async Task UploadAsync(ConsoleFtp ftp, Operation operation)
    {
        var token = operation.Token;
        string name = RemotePath.NameOf(remotePath), temporary = remotePath + ".psmt";
        byte[] data = await File.ReadAllBytesAsync(WorkFile, token).ConfigureAwait(false);
        var now = await FilesAsync(ftp, remotePath, token).ConfigureAwait(false);
        if (before is not null && !Compared(now).SequenceEqual(Compared(before)))
            throw new UserException(T($"The console has changed {name} since the download. Nothing was uploaded. Open the Settings on the console, stay there and try again."));

        // The trial proves that the connection holds and the disk has space before the file in use is touched.
        operation.Begin(T($"Testing the upload of {name}"));
        try
        {
            await ftp.WriteAsync(temporary, data, token).ConfigureAwait(false);
            await CompareAsync(temporary).ConfigureAwait(false);
        }
        finally { await RemoveAsync(ftp, temporary, operation).ConfigureAwait(false); }
        token.ThrowIfCancellationRequested();

        operation.Begin(T($"Writing {name}"));
        try
        {
            // From here on a cancelled job would leave a half written file, so the token is not used any more.
            await ftp.WriteAsync(remotePath, data, CancellationToken.None).ConfigureAwait(false);
            await CompareAsync(remotePath).ConfigureAwait(false);
        }
        catch (UserException ex) when (now.Count > 0)
        {
            throw await WriteBackAsync(ftp, operation, name, ex).ConfigureAwait(false);
        }
        // The journal belongs to the old file. The console would write its pages over the new one.
        foreach (var journal in now.Where(f => f.Name != name)) await ftp.DeleteFileAsync(journal.Path, CancellationToken.None).ConfigureAwait(false);
        operation.Log(T($"{name} was written to the console and checked."));

        async Task CompareAsync(string path)
        {
            byte[]? written = await ftp.ReadAsync(path, CancellationToken.None, Math.Max(data.Length + 1, 1 << 20)).ConfigureAwait(false);
            if (written is null || !written.AsSpan().SequenceEqual(data)) throw new UserException(T($"{RemotePath.NameOf(path)} arrived with errors."));
        }
    }

    public void Dispose()
    {
        try { Directory.Delete(workFolder, recursive: true); }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { AppLog.Error($"{workFolder} could not be deleted", ex); }
    }

    /// <summary>After a failed write the untouched original goes back to the console.</summary>
    private async Task<UserException> WriteBackAsync(ConsoleFtp ftp, Operation operation, string name, UserException error)
    {
        operation.Log(Sentences(error.Message, T("The original is being restored.")));
        try
        {
            byte[] data = await File.ReadAllBytesAsync(original).ConfigureAwait(false);
            await ftp.WriteAsync(remotePath, data, CancellationToken.None).ConfigureAwait(false);
            byte[]? written = await ftp.ReadAsync(remotePath, CancellationToken.None, data.Length + 1).ConfigureAwait(false);
            if (written is not null && written.AsSpan().SequenceEqual(data)) return new UserException(Sentences(T($"{name} could not be written."), error.Message, T("The original is back on the console.")), error);
        }
        catch (Exception ex) when (ex is UserException or IOException) { AppLog.Error($"{name} could not be written back", ex); }
        return new UserException(Sentences(T($"{name} could not be written, and the original could not be restored."), error.Message,
            T($"Do not restart the console. Check the connection and choose \"Restore a backup\". The original is {original}.")), error);
    }

    private static ConsoleDatabase Open(string remotePath, string original, IReadOnlyList<FtpEntry>? files)
    {
        string name = RemotePath.NameOf(remotePath), work = AppPaths.CacheFolder("Databases", Guid.NewGuid().ToString("N"));
        var database = new ConsoleDatabase(remotePath, work, original, files);
        try
        {
            if (!File.Exists(original)) throw new UserException(T($"The backup {original} does not exist."));
            File.Copy(original, database.WorkFile);
            if (File.Exists(original + Journal)) File.Copy(original + Journal, database.WorkFile + Journal);
            // Opening the file takes over the changes that are still in the journal.
            Use(database.WorkFile, connection =>
            {
                CheckIntegrity(connection, database.WorkFile);
                Execute(connection, "PRAGMA wal_checkpoint(TRUNCATE)");
            });
            if (File.Exists(database.WorkFile + Journal) && ByteSize.OfFile(database.WorkFile + Journal) > 0) throw new UserException(T($"The journal of {name} could not be merged."));
            return database;
        }
        catch
        {
            database.Dispose();
            throw;
        }
    }

    private static async Task<IReadOnlyList<FtpEntry>> FilesAsync(ConsoleFtp ftp, string remotePath, CancellationToken token)
    {
        string name = RemotePath.NameOf(remotePath);
        var all = await ftp.ListAsync(RemotePath.FolderOf(remotePath), token).ConfigureAwait(false);
        if (!all.Any(f => f.Name == name && !f.IsFolder)) return [];
        return [.. all.Where(f => !f.IsFolder && (f.Name == name || f.Name == name + Journal || f.Name == name + SharedMemory)).OrderBy(f => f.Name, StringComparer.Ordinal)];
    }

    /// <summary>The files that show whether the console has written something. The shared memory file changes with every access and has no data of its own.</summary>
    private static IEnumerable<FtpEntry> Compared(IReadOnlyList<FtpEntry> files) => files.Where(f => !f.Name.EndsWith(SharedMemory, StringComparison.Ordinal));

    private static async Task RemoveAsync(ConsoleFtp ftp, string path, Operation operation)
    {
        try { if (await ftp.ExistsAsync(path, CancellationToken.None).ConfigureAwait(false)) await ftp.DeleteFileAsync(path, CancellationToken.None).ConfigureAwait(false); }
        catch (UserException ex) { operation.Log(T($"The test file {path} could not be deleted: {ex.Message}")); }
    }

    private static void Use(string file, Action<SqliteConnection> work)
    {
        if (!File.Exists(file)) throw new UserException(T($"The file {file} does not exist."));
        // Without pooling the file is closed at the end and can be copied.
        using var connection = new SqliteConnection(new SqliteConnectionStringBuilder { DataSource = file, Mode = SqliteOpenMode.ReadWrite, Pooling = false }.ToString());
        try
        {
            connection.Open();
            work(connection);
        }
        catch (SqliteException ex) { throw new UserException(Titled(Path.GetFileName(file), Explain(ex)), ex); }
    }

    private static string Explain(SqliteException error) => error.SqliteErrorCode switch
    {
        5 or 6 => T("The file is in use by another program."),
        8 => T("The file is write-protected."),
        11 => T("The database is damaged."),
        26 => T("This is not an SQLite database."),
        _ => error.Message,
    };

    private static void CheckIntegrity(SqliteConnection connection, string file)
    {
        using var command = connection.CreateCommand();
        command.CommandText = "PRAGMA integrity_check(5)";
        using var reader = command.ExecuteReader();
        var problems = new List<string>();
        while (reader.Read()) if (reader.GetString(0) is var text && text != "ok") problems.Add(text);
        if (problems.Count > 0) throw new UserException(T($"{Path.GetFileName(file)} is damaged: {string.Join("; ", problems)}"));
    }

    private static void Execute(SqliteConnection connection, string sql)
    {
        using var command = connection.CreateCommand();
        command.CommandText = sql;
        command.ExecuteNonQuery();
    }
}
