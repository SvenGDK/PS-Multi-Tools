using PSMultiTools.Core.Net;

namespace PSMultiTools.Core.Ps5;

/// <summary>The list of errors that the PS5 shows in its settings.</summary>
public static class ErrorHistory
{
    public const string RemoteFolder = "/system_data/priv/error/history";

    /// <summary>The files of the list. Folders are left alone.</summary>
    public static async Task<IReadOnlyList<FtpEntry>> ListAsync(ConsoleFtp ftp, CancellationToken token)
        => [.. (await ftp.ListAsync(RemoteFolder, token).ConfigureAwait(false)).Where(e => !e.IsFolder)];

    public static async Task<int> ClearAsync(ConsoleFtp ftp, CancellationToken token)
    {
        var files = await ListAsync(ftp, token).ConfigureAwait(false);
        foreach (var file in files) await ftp.DeleteFileAsync(file.Path, token).ConfigureAwait(false);
        return files.Count;
    }
}
