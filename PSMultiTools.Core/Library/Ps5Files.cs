using PSMultiTools.Core.Common;
using PSMultiTools.Core.Net;

namespace PSMultiTools.Core.Library;

/// <summary>The small files of a backup, on the computer or on the console. Names are relative and use "/".</summary>
public abstract class Ps5Files
{
    public static Ps5Files On(string folder) => new LocalFiles(folder);

    public static Ps5Files On(ConsoleFtp ftp, string folder) => new ConsoleFiles(ftp, folder);

    /// <summary>Content of a file, null when it does not exist.</summary>
    public abstract Task<byte[]?> ReadAsync(string name, CancellationToken token);

    /// <summary>Writes a file. An existing one is replaced only by a complete one.</summary>
    public abstract Task WriteAsync(string name, byte[] data, CancellationToken token);

    private sealed class LocalFiles(string folder) : Ps5Files
    {
        public override async Task<byte[]?> ReadAsync(string name, CancellationToken token)
        {
            string path = FileNames.CombineInside(folder, name);
            return File.Exists(path) ? await File.ReadAllBytesAsync(path, token).ConfigureAwait(false) : null;
        }

        public override Task WriteAsync(string name, byte[] data, CancellationToken token)
        {
            OutputFile.WriteAllBytes(FileNames.CombineInside(folder, name), data);
            return Task.CompletedTask;
        }
    }

    private sealed class ConsoleFiles(ConsoleFtp ftp, string folder) : Ps5Files
    {
        public override Task<byte[]?> ReadAsync(string name, CancellationToken token) => ftp.ReadAsync(RemotePath.Combine(folder, name), token, 64 << 20);

        public override Task WriteAsync(string name, byte[] data, CancellationToken token) => ftp.WriteAsync(RemotePath.Combine(folder, name), data, token);
    }
}
