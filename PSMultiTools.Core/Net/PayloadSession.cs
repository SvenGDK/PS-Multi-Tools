using System.Net.Sockets;
using System.Text;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Net;

/// <summary>Sends a payload to a console and passes on everything it prints until it closes the connection.</summary>
public static class PayloadSession
{
    private static readonly TimeSpan ConnectTime = TimeSpan.FromSeconds(8);

    /// <param name="onLine">Called for every complete line of the payload, on a worker thread.</param>
    /// <returns>The complete text.</returns>
    public static async Task<string> RunAsync(string host, int port, string payload, Action<string> onLine, Operation operation)
    {
        byte[] data = await File.ReadAllBytesAsync(payload, operation.Token).ConfigureAwait(false);
        if (data.Length == 0) throw new UserException(T($"{Path.GetFileName(payload)} is empty."));
        using var client = new TcpClient();
        operation.Begin(T($"Connecting to {host}"));
        try { await client.ConnectAsync(host, port, operation.Token).AsTask().WaitAsync(ConnectTime, operation.Token).ConfigureAwait(false); }
        catch (Exception ex) when (ex is SocketException or TimeoutException) { throw new UserException(T($"No connection to {host}:{port}. Start the payload loader on the console first."), ex); }

        var stream = client.GetStream();
        for (int sent = 0; sent < data.Length;)
        {
            int size = Math.Min(1 << 16, data.Length - sent);
            await stream.WriteAsync(data.AsMemory(sent, size), operation.Token).ConfigureAwait(false);
            operation.Report(sent += size, data.Length, T($"Sending {Path.GetFileName(payload)}"));
        }
        client.Client.Shutdown(SocketShutdown.Send);
        operation.Begin(T("Waiting for the payload"));

        var all = new StringBuilder();
        var line = new StringBuilder();
        var decoder = Encoding.UTF8.GetDecoder();
        byte[] buffer = new byte[8192];
        char[] text = new char[8192];
        try
        {
            for (int read; (read = await stream.ReadAsync(buffer, operation.Token).ConfigureAwait(false)) > 0;)
            {
                int count = decoder.GetChars(buffer, 0, read, text, 0);
                all.Append(text, 0, count);
                foreach (char c in text.AsSpan(0, count))
                {
                    if (c == '\n') { onLine(line.ToString().TrimEnd('\r')); line.Clear(); }
                    else if (c != '\0') line.Append(c);
                }
            }
        }
        catch (IOException ex) when (ex.InnerException is SocketException { SocketErrorCode: SocketError.ConnectionReset }) { /* Some payloads end without closing the connection. */ }
        if (line.Length > 0) onLine(line.ToString());
        return all.ToString();
    }
}
