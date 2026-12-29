using System.Globalization;
using System.Net.Sockets;
using System.Text;
using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Install;

/// <summary>Requests to the small services on consoles.</summary>
internal static partial class ConsoleRequest
{
    /// <summary>No limit of its own, because every request has one.</summary>
    private static readonly HttpClient Client = new(new SocketsHttpHandler { ConnectTimeout = TimeSpan.FromSeconds(6), UseProxy = false }) { Timeout = Timeout.InfiniteTimeSpan };

    /// <summary>JSON text of a value. Letters stay as they are, because the parsers of the services only know simple escapes.</summary>
    public static string Quote(string text) => $"\"{JavaScriptEncoder.UnsafeRelaxedJsonEscaping.Encode(text)}\"";

    /// <summary>Text of an answer with any status. Throws <see cref="HttpRequestException"/> without a connection and <see cref="TimeoutException"/> without an answer.</summary>
    public static async Task<string> SendAsync(HttpMethod method, string host, int port, string path, HttpContent? content, TimeSpan time, CancellationToken token)
    {
        using var request = new HttpRequestMessage(method, new UriBuilder("http", host.Trim(), port, path).Uri) { Content = content };
        using var limit = CancellationTokenSource.CreateLinkedTokenSource(token);
        limit.CancelAfter(time);
        try
        {
            using var response = await Client.SendAsync(request, limit.Token).ConfigureAwait(false);
            return (await response.Content.ReadAsStringAsync(limit.Token).ConfigureAwait(false)).Trim();
        }
        catch (OperationCanceledException ex) when (!token.IsCancellationRequested) { throw new TimeoutException(null, ex); }
        catch (IOException ex) { throw new HttpRequestException(null, ex); }
    }

    public static Task<string> PostJsonAsync(string host, int port, string path, string json, TimeSpan time, CancellationToken token)
        => SendAsync(HttpMethod.Post, host, port, path, new StringContent(json, Encoding.UTF8, "application/json"), time, token);

    /// <summary>The Remote Package Installer writes error codes as 0x80990015 without quotes, which is no valid JSON.</summary>
    public static JsonObject? ReadObject(string text)
    {
        try { return JsonNode.Parse(HexNumber().Replace(text.Trim('\0'), "$1\"$2\"")) as JsonObject; }
        catch (JsonException) { return null; }
    }

    public static string Text(this JsonObject values, string name) => values[name] is JsonValue value ? value.ToString() : "";

    /// <summary>A number, also when it is written as text or in hex. Null when it is missing.</summary>
    public static long? Number(this JsonObject values, string name)
    {
        string text = values.Text(name).Trim();
        if (text.StartsWith("0x", StringComparison.OrdinalIgnoreCase)) return long.TryParse(text.AsSpan(2), NumberStyles.AllowHexSpecifier, CultureInfo.InvariantCulture, out long hex) ? hex : null;
        return long.TryParse(text, NumberStyles.AllowLeadingSign, CultureInfo.InvariantCulture, out long number) ? number : null;
    }

    /// <summary>Sends a message over a plain connection and reads until the service closes it or <paramref name="isComplete"/> is satisfied.</summary>
    public static async Task<string> ExchangeAsync(string host, int port, byte[] message, TimeSpan time, Func<string, bool> isComplete, Func<Exception, UserException> noService, Operation operation)
    {
        using var client = new TcpClient { NoDelay = true };
        try
        {
            using var limit = CancellationTokenSource.CreateLinkedTokenSource(operation.Token);
            limit.CancelAfter(TimeSpan.FromSeconds(6));
            await client.ConnectAsync(host.Trim(), port, limit.Token).ConfigureAwait(false);
        }
        catch (Exception ex) when (ex is SocketException or OperationCanceledException)
        {
            operation.ThrowIfCancelled();
            throw noService(ex);
        }

        byte[] buffer = new byte[4096];
        int filled = 0;
        try
        {
            var stream = client.GetStream();
            await stream.WriteAsync(message, operation.Token).ConfigureAwait(false);
            operation.Log(T($"Sent: {Counts.Bytes(message.Length)}"));
            using var limit = CancellationTokenSource.CreateLinkedTokenSource(operation.Token);
            limit.CancelAfter(time);
            while (filled < buffer.Length && !isComplete(Encoding.UTF8.GetString(buffer, 0, filled)))
            {
                int read = await stream.ReadAsync(buffer.AsMemory(filled), limit.Token).ConfigureAwait(false);
                if (read == 0) break;
                filled += read;
            }
        }
        catch (Exception ex) when (ex is IOException or SocketException or OperationCanceledException)
        {
            operation.ThrowIfCancelled();
            if (filled == 0) throw new UserException(T("The console did not answer. Look at its messages."), ex);
        }
        return Encoding.UTF8.GetString(buffer, 0, filled).Trim('\0', ' ', '\r', '\n');
    }

    [GeneratedRegex(@"(:\s*)(0[xX][0-9a-fA-F]+)", RegexOptions.CultureInvariant)]
    private static partial Regex HexNumber();
}
