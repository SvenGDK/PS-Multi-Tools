using System.Net.Sockets;
using System.Text;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Net;

/// <summary>Sends files to a TCP service on a console, such as an ELF loader. One connection per file, no header, the end of the connection is the end of the file.</summary>
public static class PayloadSender
{
    private const int BlockSize = 1 << 16;
    private const int MaxAnswer = 1 << 20;
    private static readonly TimeSpan ConnectTime = TimeSpan.FromSeconds(6);
    private static readonly TimeSpan StallTime = TimeSpan.FromSeconds(30);

    /// <summary>How long an answer is waited for when the caller does not say it.</summary>
    public static readonly TimeSpan DefaultWait = TimeSpan.FromSeconds(2);

    /// <summary>
    /// Sends a file with progress and returns what the service answers within the wait time, "" when nothing. The wait ends early when the service closes the connection.
    /// </summary>
    /// <param name="header">Bytes that a service expects in front of the file.</param>
    public static async Task<string> SendFileAsync(string host, int port, string file, Operation operation, TimeSpan? waitForAnswer = null, ReadOnlyMemory<byte> header = default)
    {
        await using var source = new FileStream(file, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 20, FileOptions.Asynchronous | FileOptions.SequentialScan);
        if (source.Length == 0) throw new UserException(T($"{Path.GetFileName(file)} is empty."));
        return await SendAsync(host, port, header, source, Path.GetFileName(file), operation, waitForAnswer ?? DefaultWait).ConfigureAwait(false);
    }

    /// <summary>Sends data from memory. See <see cref="SendFileAsync"/>.</summary>
    /// <param name="name">Name for the messages.</param>
    public static async Task<string> SendAsync(string host, int port, ReadOnlyMemory<byte> data, Operation operation, TimeSpan? waitForAnswer = null, string name = "data")
    {
        using var source = new MemoryStream(data.ToArray(), writable: false);
        return await SendAsync(host, port, default, source, name, operation, waitForAnswer ?? DefaultWait).ConfigureAwait(false);
    }

    /// <summary>True when a service accepts connections. Never throws for an address that does not answer.</summary>
    public static async Task<bool> IsOpenAsync(string host, int port, TimeSpan timeout, CancellationToken token)
    {
        if (!HostNames.IsValidPort(port) || string.IsNullOrWhiteSpace(host)) return false;
        using var limit = CancellationTokenSource.CreateLinkedTokenSource(token);
        limit.CancelAfter(timeout);
        using var client = new TcpClient();
        try { await client.ConnectAsync(host.Trim(), port, limit.Token).ConfigureAwait(false); return true; }
        catch (Exception ex) when (ex is SocketException or OperationCanceledException or ArgumentException)
        {
            token.ThrowIfCancellationRequested();
            return false;
        }
    }

    private static async Task<string> SendAsync(string host, int port, ReadOnlyMemory<byte> header, Stream source, string name, Operation operation, TimeSpan wait)
    {
        host = host.Trim();
        if (host.Length == 0) throw new UserException(T("Enter the IP address of the console first."));
        if (!HostNames.IsValid(host)) throw new UserException(T($"{host} is not a valid IP address."));
        if (!HostNames.IsValidPort(port)) throw new UserException(T("Enter a port from 1 to 65535."));
        var token = operation.Token;
        operation.Begin(T($"Connecting to {host}:{port}"));
        using var client = new TcpClient { NoDelay = true };
        using (var limit = CancellationTokenSource.CreateLinkedTokenSource(token))
        {
            limit.CancelAfter(ConnectTime);
            try { await client.ConnectAsync(host, port, limit.Token).ConfigureAwait(false); }
            catch (Exception ex) when (ex is SocketException or OperationCanceledException)
            {
                token.ThrowIfCancellationRequested();
                throw new UserException(T($"No connection to {host}:{port}. Check the address and that the service on the console is running."), ex);
            }
        }

        var stream = client.GetStream();
        long total = source.Length;
        long sent = 0;
        try
        {
            if (!header.IsEmpty) await stream.WriteAsync(header, token).ConfigureAwait(false);
            byte[] buffer = new byte[BlockSize];
            operation.Report(0, total, T($"Sending {name}"));
            for (int read; (read = await source.ReadAsync(buffer, token).ConfigureAwait(false)) > 0;)
            {
                using var stall = CancellationTokenSource.CreateLinkedTokenSource(token);
                stall.CancelAfter(StallTime);
                await stream.WriteAsync(buffer.AsMemory(0, read), stall.Token).ConfigureAwait(false);
                operation.Report(sent += read, total);
            }
            // The service sees the end of the file, but can still answer.
            client.Client.Shutdown(SocketShutdown.Send);
        }
        catch (Exception ex) when (ex is IOException or SocketException or OperationCanceledException)
        {
            token.ThrowIfCancellationRequested();
            string answer = await ReadAnswerAsync(stream, TimeSpan.FromMilliseconds(300), token).ConfigureAwait(false);
            throw new UserException(Sentences(T($"{host}:{port} ended the connection after {ByteSize.Format(sent)} of {ByteSize.Format(total)}."), answer.Length > 0 ? T($"Answer: {answer}") : null), ex);
        }
        if (wait <= TimeSpan.Zero) return "";
        operation.Begin(T("Waiting for an answer"));
        return await ReadAnswerAsync(stream, wait, token).ConfigureAwait(false);
    }

    private static async Task<string> ReadAnswerAsync(NetworkStream stream, TimeSpan wait, CancellationToken token)
    {
        using var limit = CancellationTokenSource.CreateLinkedTokenSource(token);
        limit.CancelAfter(wait);
        using var answer = new MemoryStream();
        byte[] buffer = new byte[BlockSize];
        try
        {
            for (int read; answer.Length < MaxAnswer && (read = await stream.ReadAsync(buffer, limit.Token).ConfigureAwait(false)) > 0;) answer.Write(buffer, 0, read);
        }
        catch (Exception ex) when (ex is IOException or SocketException or OperationCanceledException or ObjectDisposedException) { token.ThrowIfCancellationRequested(); }
        return Encoding.UTF8.GetString(answer.GetBuffer(), 0, (int)answer.Length).Replace("\0", "", StringComparison.Ordinal).Trim();
    }
}
