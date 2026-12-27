using PSMultiTools.Core.Common;
using PSMultiTools.Core.Net;

namespace PSMultiTools.Core.Ps5;

/// <summary>
/// Copies the system libraries of a PS5. ftpsrv decrypts them while it sends them. The files are loaded one after the other, because many
/// requests at the same time can crash the console, and files that are complete are left out, so an interrupted run can be continued.
/// </summary>
public static class SystemLibraries
{
    private static readonly (string Remote, string Local)[] Folders = [("/system/common/lib", "common/lib"), ("/system/priv/lib", "priv/lib")];

    public static async Task<DumpResult> DownloadAsync(ConsoleFtp ftp, string target, Operation operation)
    {
        var files = new List<(FtpEntry Entry, string Local)>();
        foreach (var (remote, local) in Folders)
        {
            operation.Begin(T($"Reading {remote}"));
            foreach (var entry in await ftp.ListAsync(remote, operation.Token).ConfigureAwait(false))
                if (!entry.IsFolder && FileNames.HasExtension(entry.Name, ".sbin", ".sprx", ".self")) files.Add((entry, FileNames.CombineInside(target, $"{local}/{entry.Name}")));
        }
        if (files.Count == 0) throw new UserException(T("No libraries were found. The FTP server has no access to /system."));

        long total = Math.Max(1, files.Sum(f => f.Entry.Size)), before = 0;
        var result = DumpResult.Empty;
        int encrypted = 0;
        foreach (var (entry, local) in files)
        {
            operation.ThrowIfCancelled();
            double start = (double)before / total;
            before += entry.Size;
            if (IsComplete(local, entry.Size))
            {
                result = result with { Skipped = result.Skipped + 1 };
                operation.Log(T($"{entry.Name}: already complete"));
                continue;
            }
            try
            {
                await ftp.DownloadFileAsync(entry.Path, local, operation.Part(start, (double)before / total)).ConfigureAwait(false);
                result = result with { Files = result.Files + 1, Bytes = result.Bytes + ByteSize.OfFile(local) };
                bool isEncrypted = Signature(local) is 0x5414F5EE or 0x4F153D1D;
                if (isEncrypted) encrypted++;
                operation.Log($"{entry.Name}: {ByteSize.Format(ByteSize.OfFile(local))}{(isEncrypted ? $" ({T("still encrypted")})" : "")}");
            }
            catch (UserException ex)
            {
                if (!await ftp.IsAliveAsync(operation.Token).ConfigureAwait(false)) throw new UserException(T($"{ex.Message} Start again when the console is ready. Complete files are kept."), ex);
                result = result with { Failures = [.. result.Failures, new FtpFailure(entry.Path, ex.Message)] };
                operation.Log(Titled(entry.Name, ex.Message));
            }
        }
        operation.Report(1, 1);
        return encrypted == 0 ? result : result.WithNote(T(encrypted, $"{encrypted} file is still encrypted. Use the FTP payload ftpsrv, which decrypts it.", $"{encrypted} files are still encrypted. Use the FTP payload ftpsrv, which decrypts them."));
    }

    /// <summary>
    /// A file only gets its name when it is complete. A decrypted file can have another size than the list says, so its start counts as well.
    /// </summary>
    private static bool IsComplete(string local, long size) => new FileInfo(local) is { Exists: true, Size: > 0 } file && (file.Size == size || Signature(local) == 0x7F454C46);

    private static uint Signature(string file)
    {
        using var stream = File.OpenRead(file);
        var head = stream.ReadUpTo(0, 4).Bytes;
        return head.Length == 4 ? head.U32Be(0) : 0;
    }
}
