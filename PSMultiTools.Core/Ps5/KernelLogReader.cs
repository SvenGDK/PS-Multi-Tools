using System.Net.Sockets;
using System.Text;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Ps5;

/// <summary>
/// Receives the log of a console over TCP: port 9081 (etaHEN) or 3232 (klogsrv). Only complete lines are passed on, so words and letters
/// that arrive in two blocks stay whole.
/// </summary>
public static class KernelLogReader
{
    public const int EtaHenPort = 9081;
    private const int MaxLineLength = 16 << 10;
    private static readonly TimeSpan FlushTime = TimeSpan.FromMilliseconds(400);

    /// <summary>Reads until the console closes the connection or the token is cancelled.</summary>
    /// <param name="onConnected">Called once when the connection is open.</param>
    /// <param name="onLines">Called on a worker thread with all lines of a block.</param>
    public static async Task ReadAsync(string host, int port, Action onConnected, Action<IReadOnlyList<string>> onLines, CancellationToken token)
    {
        using var client = new TcpClient();
        using (var limit = CancellationTokenSource.CreateLinkedTokenSource(token))
        {
            limit.CancelAfter(TimeSpan.FromSeconds(6));
            try { await client.ConnectAsync(host.Trim(), port, limit.Token).ConfigureAwait(false); }
            catch (Exception ex) when (ex is SocketException or OperationCanceledException)
            {
                token.ThrowIfCancellationRequested();
                throw new UserException(T($"No connection to {host}:{port}. Turn on the kernel log in etaHEN (port 9081) or send the klogsrv payload (port 3232)."), ex);
            }
        }
        // A console that is switched off sends nothing any more. The system notices it with these packets.
        client.Client.SetSocketOption(SocketOptionLevel.Socket, SocketOptionName.KeepAlive, true);
        onConnected();

        var stream = client.GetStream();
        var splitter = new LineSplitter();
        byte[] buffer = new byte[1 << 16];
        Task<int>? reading = null;
        try
        {
            while (true)
            {
                reading ??= stream.ReadAsync(buffer, token).AsTask();
                // An unfinished line is shown when nothing more arrives for a moment.
                if (splitter.HasRest && await Task.WhenAny(reading, Task.Delay(FlushTime, token)).ConfigureAwait(false) != reading)
                {
                    token.ThrowIfCancellationRequested();
                    onLines([splitter.TakeRest()]);
                    continue;
                }
                int read = await reading.ConfigureAwait(false);
                reading = null;
                if (read == 0) break;
                var lines = splitter.Add(buffer.AsSpan(0, read));
                if (lines.Count > 0) onLines(lines);
            }
        }
        catch (Exception ex) when (ex is IOException or SocketException)
        {
            token.ThrowIfCancellationRequested();
            throw new UserException(T("The console ended the connection."), ex);
        }
        finally
        {
            if (splitter.HasRest) onLines([splitter.TakeRest()]);
        }
    }

    /// <summary>Removes the priority number at the start of a line, for example "&lt;118&gt;".</summary>
    public static string WithoutPriority(string line)
    {
        if (line.Length < 3 || line[0] != '<') return line;
        int end = line.IndexOf('>');
        return end is > 1 and < 5 && line.AsSpan(1, end - 1).IndexOfAnyExceptInRange('0', '9') < 0 ? line[(end + 1)..] : line;
    }

    /// <summary>Collects bytes and returns complete lines.</summary>
    internal sealed class LineSplitter
    {
        private readonly List<byte> rest = [];

        public bool HasRest => rest.Count > 0;

        public List<string> Add(ReadOnlySpan<byte> data)
        {
            var lines = new List<string>();
            while (data.Length > 0)
            {
                int end = data.IndexOf((byte)'\n');
                int take = Math.Min(end < 0 ? data.Length : end, MaxLineLength - rest.Count);
                rest.AddRange(data[..take]);
                if (take == end) { lines.Add(TakeRest()); take++; }
                else if (rest.Count >= MaxLineLength) lines.Add(TakeRest());
                data = data[take..];
            }
            return lines;
        }

        public string TakeRest()
        {
            string text = Encoding.UTF8.GetString(System.Runtime.InteropServices.CollectionsMarshal.AsSpan(rest)).TrimEnd('\r').Replace("\0", "", StringComparison.Ordinal);
            rest.Clear();
            return text;
        }
    }
}
