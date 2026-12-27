using System.Net.Sockets;
using System.Text;
using System.Text.RegularExpressions;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Net;

namespace PSMultiTools.Core.Ps5;

/// <summary>What a dump has saved.</summary>
public sealed record DumpResult(int Files, long Bytes, int Skipped, IReadOnlyList<FtpFailure> Failures, IReadOnlyList<string> Notes)
{
    public static DumpResult Empty { get; } = new(0, 0, 0, [], []);

    public DumpResult With(FtpFolderResult more) => new(Files + more.Files, Bytes + more.Bytes, Skipped + more.Skipped, [.. Failures, .. more.Failures], Notes);

    public DumpResult WithNote(string note) => this with { Notes = [.. Notes, note] };
}

/// <summary>Copies games, discs and folders from a PS5 over FTP. The console shows a running game decrypted, so the game has to be open.</summary>
public static partial class GameDumper
{
    public const string MountFolder = "/mnt/sandbox/pfsmnt";
    public const string DiscFolder = "/mnt/disc";
    public const int ProgramPort = 9023;

    /// <summary>The mounted folder of the running game, for example "PPSA01650-app0", and its title ID.</summary>
    public static async Task<(string Folder, string TitleId)> FindRunningGameAsync(ConsoleFtp ftp, Operation operation)
    {
        var games = (await ftp.ListAsync(MountFolder, operation.Token).ConfigureAwait(false)).Where(e => e.IsFolder && e.Name.EndsWith("app0", StringComparison.Ordinal)).Select(e => e.Name).ToList();
        if (games.Count == 0) throw new UserException(T("No running game was found. Start the game on the PS5 and leave it open."));
        operation.Log(T($"Running game: {games[0]}"));
        if (games.Count > 1) operation.Log(T($"Also mounted: {ListOf(games.Skip(1))}. To dump one of them, enter {MountFolder}/{games[1]} as the custom folder."));
        return (games[0], games[0].Split('-')[0]);
    }

    /// <summary>Copies the running game, and its trophies, pictures and data when <paramref name="withMetadata"/> is set.</summary>
    public static async Task<DumpResult> DumpGameAsync(ConsoleFtp ftp, string target, bool withMetadata, bool skipComplete, Operation operation)
    {
        var (folder, titleId) = await FindRunningGameAsync(ftp, operation).ConfigureAwait(false);
        var files = await ftp.DownloadFolderAsync($"{MountFolder}/{folder}", target, withMetadata ? operation.Part(0, 0.97) : operation, keepGoing: true, skipComplete: skipComplete).ConfigureAwait(false);
        var result = DumpResult.Empty.With(files);
        if (!withMetadata) return result;
        try { return Join(result, await DumpMetadataAsync(ftp, titleId, target, operation.Part(0.97, 1)).ConfigureAwait(false)); }
        catch (UserException ex) { return result.WithNote(T($"The metadata could not be copied. {ex.Message}")); }
    }

    /// <summary>Copies only the metadata of the running game into the folder "sce_sys".</summary>
    public static async Task<DumpResult> DumpMetadataAsync(ConsoleFtp ftp, string target, Operation operation)
        => await DumpMetadataAsync(ftp, (await FindRunningGameAsync(ftp, operation).ConfigureAwait(false)).TitleId, target, operation).ConfigureAwait(false);

    public static async Task<DumpResult> DumpDiscAsync(ConsoleFtp ftp, string target, bool skipComplete, Operation operation)
    {
        if ((await ftp.ListAsync(DiscFolder, operation.Token).ConfigureAwait(false)).Count == 0) throw new UserException(T("There is no disc in the drive of the PS5."));
        return DumpResult.Empty.With(await ftp.DownloadFolderAsync(DiscFolder, target, operation, keepGoing: true, skipComplete: skipComplete).ConfigureAwait(false));
    }

    public static async Task<DumpResult> DumpFolderAsync(ConsoleFtp ftp, string remote, string target, bool skipComplete, Operation operation)
    {
        if ((await ftp.ListAsync(remote, operation.Token).ConfigureAwait(false)).Count == 0) throw new UserException(T($"The folder {remote} is empty."));
        return DumpResult.Empty.With(await ftp.DownloadFolderAsync(remote, target, operation, keepGoing: true, skipComplete: skipComplete).ConfigureAwait(false));
    }

    /// <summary>
    /// Saves the TAR archive that a SELF dumper payload sends on port 9023. When the connection breaks, the received part is kept under another name.
    /// </summary>
    /// <returns>Path of the file and whether it is complete.</returns>
    public static async Task<(string File, bool IsComplete)> ReceiveProgramsAsync(string host, string folder, Operation operation, int port = ProgramPort)
    {
        operation.Begin(T($"Connecting to {host}:{port}"));
        using var client = new TcpClient();
        using (var limit = CancellationTokenSource.CreateLinkedTokenSource(operation.Token))
        {
            limit.CancelAfter(TimeSpan.FromSeconds(6));
            try { await client.ConnectAsync(host.Trim(), port, limit.Token).ConfigureAwait(false); }
            catch (Exception ex) when (ex is SocketException or OperationCanceledException)
            {
                operation.ThrowIfCancelled();
                throw new UserException(T($"No connection to {host}:{port}. Send a SELF dumper payload to the PS5 first."), ex);
            }
        }

        string target = Path.Combine(folder, "self-dump.tar");
        var stream = client.GetStream();
        byte[] buffer = new byte[1 << 18];
        long total = 0, lastTick = Environment.TickCount64, lastTotal = 0;
        bool broken = false;
        var output = new OutputFile(target);
        try
        {
            operation.Begin(T("Waiting for the first data"));
            while (true)
            {
                using var stall = CancellationTokenSource.CreateLinkedTokenSource(operation.Token);
                stall.CancelAfter(TimeSpan.FromMinutes(3));
                int read;
                try { read = await stream.ReadAsync(buffer, stall.Token).ConfigureAwait(false); }
                catch (Exception ex) when (ex is IOException or SocketException or OperationCanceledException && !operation.Token.IsCancellationRequested) { broken = true; break; }
                if (read == 0) break;
                await output.Stream.WriteAsync(buffer.AsMemory(0, read), operation.Token).ConfigureAwait(false);
                total += read;
                long now = Environment.TickCount64;
                if (now - lastTick < 500) continue;
                operation.Begin(T($"{ByteSize.Format(total)} received, {ByteSize.FormatSpeed((total - lastTotal) * 1000.0 / (now - lastTick))}"));
                (lastTick, lastTotal) = (now, total);
            }
            if (total == 0) throw new UserException(T("The payload on the PS5 ended the connection without data. Start it again."));
            // A TAR archive ends with two empty blocks, so an archive with this end is complete in any case.
            if (!broken || EndsWithZeros(output.Stream)) return (output.Commit(), true);
        }
        catch
        {
            output.Dispose();
            throw;
        }
        string incomplete = FileNames.MakeUnique(Path.Combine(folder, "self-dump (incomplete).tar"));
        string partial = output.Commit();
        File.Move(partial, incomplete);
        return (incomplete, false);
    }

    private static async Task<DumpResult> DumpMetadataAsync(ConsoleFtp ftp, string titleId, string target, Operation operation)
    {
        string userFolder = $"/user/appmeta/{titleId}", systemFolder = $"/system_data/priv/appmeta/{titleId}", system = Path.Combine(target, "sce_sys");
        bool hasUser = await ftp.ExistsAsync(userFolder, operation.Token).ConfigureAwait(false), hasSystem = await ftp.ExistsAsync(systemFolder, operation.Token).ConfigureAwait(false);
        if (!hasUser && !hasSystem) throw new UserException(T($"The console has no metadata for {titleId}."));

        var result = DumpResult.Empty;
        foreach (string id in FindTrophyIds(await ftp.ReadAsync($"{systemFolder}/trophy2/npbind.dat", operation.Token).ConfigureAwait(false)))
        {
            operation.Log(T($"Trophy ID: {id}"));
            result = await SaveAsync(result, $"/user/np_uds/nobackup/conf/{id}/uds.ucp", Path.Combine(system, "uds"), "uds00.ucp", "uds.ucp").ConfigureAwait(false);
            result = await SaveAsync(result, $"/user/trophy2/nobackup/conf/{id}/TROPHY.UCP", Path.Combine(system, "trophy2"), "trophy00.ucp", "TROPHY.UCP").ConfigureAwait(false);
        }
        foreach (string folder in new[] { hasUser ? userFolder : null, hasSystem ? systemFolder : null }.OfType<string>())
            result = result.With(await ftp.DownloadFolderAsync(folder, system, operation, keepGoing: true).ConfigureAwait(false));
        return result;

        // The names with 00 are the ones a package needs. A file of the game itself is not replaced.
        async Task<DumpResult> SaveAsync(DumpResult before, string remote, string folder, string name, string otherName)
        {
            if (await ftp.FindAsync(remote, operation.Token).ConfigureAwait(false) is not { IsFolder: false } file) return before;
            string local = Path.Combine(folder, File.Exists(Path.Combine(folder, name)) ? otherName : name);
            await ftp.DownloadFileAsync(remote, local, operation).ConfigureAwait(false);
            return before with { Files = before.Files + 1, Bytes = before.Bytes + file.Size };
        }
    }

    /// <summary>The trophy ids such as NPWR12345_00 in a npbind.dat.</summary>
    internal static IReadOnlyList<string> FindTrophyIds(byte[]? data) => data is null ? [] : [.. TrophyId().Matches(Encoding.Latin1.GetString(data)).Select(m => m.Value).Distinct()];

    private static DumpResult Join(DumpResult a, DumpResult b) => new(a.Files + b.Files, a.Bytes + b.Bytes, a.Skipped + b.Skipped, [.. a.Failures, .. b.Failures], [.. a.Notes, .. b.Notes]);

    private static bool EndsWithZeros(FileStream file)
    {
        const int End = 1024;
        file.Flush();
        return file.Length >= End && file.ReadAt(file.Length - End, End).AsSpan().IndexOfAnyExcept((byte)0) < 0;
    }

    [GeneratedRegex(@"NPWR\d{5}_\d{2}")]
    private static partial Regex TrophyId();
}
