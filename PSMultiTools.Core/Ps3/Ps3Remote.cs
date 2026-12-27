using System.Text;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Net;

namespace PSMultiTools.Core.Ps3;

/// <summary>A file or folder on a PS3 or on one of its network servers.</summary>
/// <param name="Name">Name as text.</param>
/// <param name="Path">Path on the console as text, for example "/net0/PS3ISO/Game.iso".</param>
/// <param name="WebPath">The same path for web addresses.</param>
/// <param name="IsFolder">True for folders.</param>
/// <param name="Size">Size in bytes, 0 for folders.</param>
public sealed record RemoteFile(string Name, string Path, string WebPath, bool IsFolder, long Size)
{
    /// <summary>Path on the ps3netsrv server, exactly as the server writes it.</summary>
    internal byte[] ServerPath { get; init; } = [];

    /// <summary>A file with a known name below this folder.</summary>
    internal RemoteFile Child(string relative)
        => new(relative[(relative.LastIndexOf('/') + 1)..], $"{Path}/{relative}", $"{WebPath}/{WebManPath.Escape(relative)}", IsFolder: false, 0)
    {
        ServerPath = [.. ServerPath, (byte)'/', .. Encoding.UTF8.GetBytes(relative)],
    };
}

/// <summary>Reaches the files of a PS3: over FTP, over webMAN MOD, or directly on the ps3netsrv server the console uses.</summary>
/// <param name="address">Address and login of the console.</param>
/// <param name="webPort">Port of webMAN MOD.</param>
/// <param name="server">Null for the drives of the console.</param>
public sealed class Ps3Remote(ConsoleAddress address, int webPort, WebManServer? server = null)
{
    public WebManServer? Server => server;

    /// <summary>Opens a connection. The caller closes it.</summary>
    internal async Task<RemoteSource> OpenAsync(CancellationToken token)
    {
        if (server is not null)
        {
            if (await NetIsoSource.TryOpenAsync(server, token).ConfigureAwait(false) is { } direct) return direct;
            return new WebSource(new WebManClient(address.Host, webPort));
        }
        try { return new FtpSource(await ConsoleFtp.ConnectAsync(address, token).ConfigureAwait(false), new WebManClient(address.Host, webPort)); }
        catch (UserException)
        {
            var web = new WebManClient(address.Host, webPort);
            if (await web.IsReachableAsync(token).ConfigureAwait(false)) return new WebSource(web);
            web.Dispose();
            throw;
        }
    }

    /// <summary>Reads one small file. Null when it does not exist or is too large.</summary>
    internal async Task<byte[]?> ReadAsync(RemoteFile file, int maxSize, CancellationToken token)
    {
        await using var source = await OpenAsync(token).ConfigureAwait(false);
        return await source.ReadAsync(file, maxSize, token).ConfigureAwait(false);
    }

    /// <summary>Copies a file or folder to this computer. The parts of a split image and the sheet of a CD image come along.</summary>
    /// <returns>The new file or folder.</returns>
    public async Task<string> DownloadAsync(RemoteFile file, string targetFolder, Operation operation)
    {
        Folders.Create(targetFolder);
        string target = Path.Combine(targetFolder, FileNames.Clean(file.Name));
        if (server is null && await ConnectAsync(operation.Token).ConfigureAwait(false) is { } ftp)
        {
            await using (ftp.ConfigureAwait(false))
            {
                if (file.IsFolder)
                {
                    await ftp.DownloadFolderAsync(file.Path, target, operation).ConfigureAwait(false);
                    return target;
                }
                var names = new List<(string Path, string Name, long Size)> { (file.Path, file.Name, file.Size) };
                if (SplitFiles.IsPart(file.Name) || HasSheet(file.Name))
                {
                    var neighbors = await ftp.ListAsync(RemotePath.FolderOf(file.Path), operation.Token).ConfigureAwait(false);
                    names = [.. neighbors.Where(e => !e.IsFolder && BelongsTo(file.Name, e.Name)).Select(e => (e.Path, e.Name, e.Size))];
                }
                long all = Math.Max(1, names.Sum(n => n.Size)), done = 0;
                foreach (var (path, name, size) in names)
                {
                    await ftp.DownloadFileAsync(path, Path.Combine(targetFolder, FileNames.Clean(name)),
                        operation.Part((double)done / all, (double)(done + size) / all)).ConfigureAwait(false);
                    done += size;
                }
                return target;
            }
        }

        await using var source = await OpenAsync(operation.Token).ConfigureAwait(false);
        var files = new List<(RemoteFile File, string Target)>();
        if (file.IsFolder) await CollectAsync(source, file, target, files, 0, operation.Token).ConfigureAwait(false);
        else if (SplitFiles.IsPart(file.Name) || HasSheet(file.Name))
        {
            var folder = new RemoteFile("", RemotePath.FolderOf(file.Path), file.WebPath[..file.WebPath.LastIndexOf('/')], IsFolder: true, 0)
            {
                ServerPath = file.ServerPath[..Math.Max(0, file.ServerPath.AsSpan().LastIndexOf((byte)'/'))],
            };
            foreach (var entry in await source.ListAsync(folder, operation.Token).ConfigureAwait(false) ?? [])
                if (!entry.IsFolder && BelongsTo(file.Name, entry.Name)) files.Add((entry, Path.Combine(targetFolder, FileNames.Clean(entry.Name))));
        }
        if (files.Count == 0 && !file.IsFolder) files.Add((file, target));

        long total = files.Sum(f => f.File.Size), copied = 0;
        DiskSpace.Require(targetFolder, total);
        foreach (var (entry, place) in files)
        {
            operation.ThrowIfCancelled();
            await using var data = await source.OpenAsync(entry, operation.Token).ConfigureAwait(false) ?? throw new UserException(T($"{entry.Path} could not be read."));
            Folders.Create(Path.GetDirectoryName(place)!);
            using var output = new OutputFile(place, data.Length);
            data.CopyBytesTo(output.Stream, data.Length, operation, copied, Math.Max(total, copied + data.Length), T($"Copying {entry.Name}"));
            output.Commit();
            copied += data.Length;
        }
        if (file.IsFolder) Folders.Create(target);
        return target;
    }

    /// <summary>True when a file next to a backup is a part of it.</summary>
    internal static bool BelongsTo(string backup, string file)
    {
        if (backup.Equals(file, StringComparison.OrdinalIgnoreCase)) return true;
        if (SplitFiles.IsPart(backup))
            return SplitFiles.IsPart(file) && Path.GetFileNameWithoutExtension(backup).Equals(Path.GetFileNameWithoutExtension(file), StringComparison.OrdinalIgnoreCase);
        return HasSheet(backup) && FileNames.HasExtension(file, ".cue", ".ccd", ".sub", ".mds")
            && Path.GetFileNameWithoutExtension(backup).Equals(Path.GetFileNameWithoutExtension(file), StringComparison.OrdinalIgnoreCase);
    }

    private static bool HasSheet(string name) => FileNames.HasExtension(name, ".bin", ".img", ".mdf");

    private async Task<ConsoleFtp?> ConnectAsync(CancellationToken token)
    {
        try { return await ConsoleFtp.ConnectAsync(address, token).ConfigureAwait(false); }
        catch (UserException ex)
        {
            AppLog.Error("No FTP connection, webMAN MOD is used instead", ex);
            return null;
        }
    }

    private static async Task CollectAsync(RemoteSource source, RemoteFile folder, string target, List<(RemoteFile, string)> files, int depth, CancellationToken token)
    {
        if (depth > 40) return;
        foreach (var entry in await source.ListAsync(folder, token).ConfigureAwait(false) ?? throw new UserException(T($"{folder.Path} could not be listed.")))
        {
            string place = Path.Combine(target, FileNames.Clean(entry.Name));
            if (entry.IsFolder) await CollectAsync(source, entry, place, files, depth + 1, token).ConfigureAwait(false);
            else files.Add((entry, place));
        }
    }
}

/// <summary>An open connection to the files of a PS3 or of a network server.</summary>
internal abstract class RemoteSource : IAsyncDisposable
{
    /// <summary>True when any part of a large file is read quickly.</summary>
    public virtual bool HasFastFiles => false;

    /// <summary>Content of a folder, or null when it does not exist.</summary>
    public abstract Task<IReadOnlyList<RemoteFile>?> ListAsync(RemoteFile folder, CancellationToken token);

    /// <summary>A small file, or null when it does not exist or is too large.</summary>
    public abstract Task<byte[]?> ReadAsync(RemoteFile file, int maxSize, CancellationToken token);

    /// <summary>A whole file to read it from the start to the end, or null when it does not exist.</summary>
    public abstract Task<Stream?> OpenAsync(RemoteFile file, CancellationToken token);

    /// <summary>A file of which only the start is needed, or null when it does not exist.</summary>
    public virtual Task<Stream?> OpenStartAsync(RemoteFile file, int maxSize, CancellationToken token) => OpenAsync(file, token);

    /// <summary>Size of all files in a folder, 0 when it is not known.</summary>
    public virtual Task<long> SizeOfAsync(RemoteFile folder, CancellationToken token) => Task.FromResult(0L);

    public abstract ValueTask DisposeAsync();
}

/// <summary>The drives of the console over FTP. Parts of large files come from webMAN MOD.</summary>
internal sealed class FtpSource(ConsoleFtp ftp, WebManClient? web) : RemoteSource
{
    public override async Task<IReadOnlyList<RemoteFile>?> ListAsync(RemoteFile folder, CancellationToken token)
    {
        var list = await ftp.ListAsync(folder.Path, token).ConfigureAwait(false);
        return [.. list.Select(e => new RemoteFile(e.Name, e.Path, WebManPath.Escape(e.Path), e.IsFolder, e.IsFolder ? 0 : e.Size))];
    }

    public override Task<byte[]?> ReadAsync(RemoteFile file, int maxSize, CancellationToken token) => ftp.ReadAsync(file.Path, token, maxSize);

    public override Task<Stream?> OpenAsync(RemoteFile file, CancellationToken token) => throw new NotSupportedException();

    public override Task<Stream?> OpenStartAsync(RemoteFile file, int maxSize, CancellationToken token)
        => web?.OpenStartAsync(file.WebPath, maxSize, token) ?? Task.FromResult<Stream?>(null);

    public override async Task<long> SizeOfAsync(RemoteFile folder, CancellationToken token)
        => (await ftp.ListTreeAsync(folder.Path, new Operation(token: token)).ConfigureAwait(false)).Sum(e => e.IsFolder ? 0 : e.Size);

    public override async ValueTask DisposeAsync()
    {
        web?.Dispose();
        await ftp.DisposeAsync().ConfigureAwait(false);
    }
}

/// <summary>Drives and network folders over the web server of webMAN MOD.</summary>
internal sealed class WebSource(WebManClient web) : RemoteSource
{
    public override async Task<IReadOnlyList<RemoteFile>?> ListAsync(RemoteFile folder, CancellationToken token)
        => await web.ListAsync(folder.WebPath, token).ConfigureAwait(false) is { } list
            ? [.. list.Select(e => new RemoteFile(e.Name, $"{folder.Path.TrimEnd('/')}/{e.Name}", e.Path, e.IsFolder, e.Size))] : null;

    public override Task<byte[]?> ReadAsync(RemoteFile file, int maxSize, CancellationToken token) => web.GetAsync(file.WebPath, maxSize, token);

    public override Task<Stream?> OpenAsync(RemoteFile file, CancellationToken token) => web.OpenAsync(file.WebPath, token);

    public override Task<Stream?> OpenStartAsync(RemoteFile file, int maxSize, CancellationToken token) => web.OpenStartAsync(file.WebPath, maxSize, token);

    public override ValueTask DisposeAsync()
    {
        web.Dispose();
        return ValueTask.CompletedTask;
    }
}

/// <summary>The files of a ps3netsrv server, read directly from it.</summary>
internal sealed class NetIsoSource(NetIsoClient client, string mountPoint) : RemoteSource
{
    public override bool HasFastFiles => true;

    /// <summary>Null when the server cannot be reached from this computer or does not accept it.</summary>
    public static async Task<NetIsoSource?> TryOpenAsync(WebManServer server, CancellationToken token)
    {
        try
        {
            var client = await NetIsoClient.ConnectAsync(server.Host, server.Port, token).ConfigureAwait(false);
            try { client.List("/"); }
            catch (UserException) { client.Dispose(); throw; }
            return new NetIsoSource(client, server.Name);
        }
        catch (UserException ex)
        {
            AppLog.Info($"{server.Name}: {ex.Message} The list of the console is used.");
            return null;
        }
    }

    public override Task<IReadOnlyList<RemoteFile>?> ListAsync(RemoteFile folder, CancellationToken token)
    {
        token.ThrowIfCancellationRequested();
        var list = client.List(folder.ServerPath.Length == 0 ? "/"u8 : folder.ServerPath);
        return Task.FromResult<IReadOnlyList<RemoteFile>?>(list is null ? null : [.. list.Select(ToFile)]);

        RemoteFile ToFile(NetIsoEntry entry)
            => new(entry.Name, $"{folder.Path}/{entry.Name}", $"/{mountPoint}{WebManPath.Escape(entry.Path)}", entry.IsFolder, entry.Size) { ServerPath = entry.Path };
    }

    public override Task<byte[]?> ReadAsync(RemoteFile file, int maxSize, CancellationToken token)
    {
        token.ThrowIfCancellationRequested();
        return Task.FromResult(client.ReadFile(file.ServerPath, maxSize));
    }

    public override Task<Stream?> OpenAsync(RemoteFile file, CancellationToken token) => Task.FromResult(client.OpenFile(file.ServerPath));

    public override Task<long> SizeOfAsync(RemoteFile folder, CancellationToken token) => Task.FromResult(client.SizeOfFolder(folder.ServerPath));

    public override ValueTask DisposeAsync()
    {
        client.Dispose();
        return ValueTask.CompletedTask;
    }
}
