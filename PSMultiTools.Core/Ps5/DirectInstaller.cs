using System.Globalization;
using System.Net.Http.Headers;
using System.Net.Sockets;
using System.Text;
using System.Text.Encodings.Web;
using System.Text.Json;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Ps5;

/// <summary>Versions of the Direct PKG Installer of etaHEN.</summary>
public enum InstallerVersion
{
    /// <summary>Web form on port 12800.</summary>
    V2,

    /// <summary>JSON message on port 9090.</summary>
    V1,
}

/// <summary>Tells etaHEN to install a package from an address. The console loads the package itself.</summary>
public static class DirectInstaller
{
    private const string Boundary = "----DirectPackageInstallerBoundary";

    /// <summary>The console opens the package before it answers, which can take a while.</summary>
    private static readonly TimeSpan AnswerTime = TimeSpan.FromMinutes(2);

    private static readonly HttpClient Client = new(new SocketsHttpHandler { ConnectTimeout = TimeSpan.FromSeconds(6), UseProxy = false }) { Timeout = AnswerTime };

    public static int PortOf(InstallerVersion version) => version == InstallerVersion.V1 ? 9090 : 12800;

    /// <summary>Starts the installation and returns the answer of the console. Fails when the console refuses the package.</summary>
    public static Task<string> InstallAsync(string host, InstallerVersion version, Uri package, Operation operation, int? port = null)
    {
        operation.Begin(T("Asking the console to install the package"));
        return version == InstallerVersion.V1 ? InstallV1Async(host.Trim(), port ?? PortOf(version), package, operation) : InstallV2Async(host.Trim(), port ?? PortOf(version), package, operation);
    }

    /// <summary>
    /// The request as version 16 sent it. etaHEN takes the address from the field "url", the empty field "file" belongs to its form.
    /// </summary>
    internal static byte[] FormBody(Uri package) => Encoding.UTF8.GetBytes(
        $"--{Boundary}\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\"; filename*=utf-8''%22%22\r\n\r\n\r\n"
        + $"--{Boundary}\r\nContent-Disposition: form-data; name=\"url\"\r\n\r\n{package.AbsoluteUri}\r\n--{Boundary}--\r\n");

    private static async Task<string> InstallV2Async(string host, int port, Uri package, Operation operation)
    {
        using var content = new ByteArrayContent(FormBody(package));
        content.Headers.ContentType = MediaTypeHeaderValue.Parse($"multipart/form-data; boundary=\"{Boundary}\"");
        string answer;
        try
        {
            using var response = await Client.PostAsync(new UriBuilder("http", host, port, "/upload").Uri, content, operation.Token).ConfigureAwait(false);
            answer = (await response.Content.ReadAsStringAsync(operation.Token).ConfigureAwait(false)).Trim();
        }
        catch (HttpRequestException ex) { throw NoService(host, port, 2, ex); }
        catch (OperationCanceledException ex) when (!operation.Token.IsCancellationRequested) { throw new UserException(T("etaHEN did not answer in time. Look at the download list of the console."), ex); }
        operation.Log($"etaHEN: {answer}");
        if (answer.Contains("SUCCESS:", StringComparison.Ordinal)) return answer;
        throw new UserException(answer.Length > 0 ? T($"The console did not install the package. etaHEN: {answer}") : T("The console did not install the package and gave no reason."));
    }

    private static async Task<string> InstallV1Async(string host, int port, Uri package, Operation operation)
    {
        using var client = new TcpClient { NoDelay = true };
        try
        {
            using var limit = CancellationTokenSource.CreateLinkedTokenSource(operation.Token);
            limit.CancelAfter(TimeSpan.FromSeconds(6));
            await client.ConnectAsync(host, port, limit.Token).ConfigureAwait(false);
        }
        catch (Exception ex) when (ex is SocketException or OperationCanceledException)
        {
            operation.ThrowIfCancelled();
            throw NoService(host, port, 1, ex);
        }

        // etaHEN reads one block of at most 1024 bytes and closes the connection after its answer.
        byte[] message = Encoding.UTF8.GetBytes($"{{\"url\":\"{JavaScriptEncoder.UnsafeRelaxedJsonEscaping.Encode(package.AbsoluteUri)}\"}}");
        if (message.Length > 1000) throw new UserException(T("The address is too long for version 1 of the installer. Use version 2."));
        var stream = client.GetStream();
        byte[] buffer = new byte[1024];
        int filled = 0;
        try
        {
            await stream.WriteAsync(message, operation.Token).ConfigureAwait(false);
            operation.Log(T($"Sent: {Counts.Bytes(message.Length)}"));
            using var limit = CancellationTokenSource.CreateLinkedTokenSource(operation.Token);
            limit.CancelAfter(AnswerTime);
            while (filled < buffer.Length && buffer.AsSpan(0, filled).IndexOf((byte)'}') < 0)
            {
                int read = await stream.ReadAsync(buffer.AsMemory(filled), limit.Token).ConfigureAwait(false);
                if (read == 0) break;
                filled += read;
            }
        }
        catch (Exception ex) when (ex is IOException or SocketException or OperationCanceledException)
        {
            operation.ThrowIfCancelled();
            throw new UserException(T("etaHEN did not answer. Look at the messages on the console."), ex);
        }
        string answer = Encoding.UTF8.GetString(buffer, 0, filled).Trim('\0', ' ', '\r', '\n');
        operation.Log($"etaHEN: {answer}");
        return ReadResult(answer) switch
        {
            0 => answer,
            { } code => throw new UserException(T($"The console did not install the package, error {code} (0x{unchecked((uint)code).ToString("X8", CultureInfo.InvariantCulture)}).")),
            null => throw new UserException(answer.Length > 0 ? T($"etaHEN sent an unknown answer: {answer}") : T("etaHEN closed the connection without an answer. Look at the messages on the console.")),
        };
    }

    /// <summary>{"res":"0"} or {"res":0}</summary>
    internal static int? ReadResult(string answer)
    {
        try
        {
            using var json = JsonDocument.Parse(answer);
            if (json.RootElement.ValueKind != JsonValueKind.Object || !json.RootElement.TryGetProperty("res", out var result)) return null;
            return result.ValueKind switch
            {
                JsonValueKind.Number when result.TryGetInt64(out long number) => unchecked((int)number),
                JsonValueKind.String when long.TryParse(result.GetString(), NumberStyles.AllowLeadingSign, CultureInfo.InvariantCulture, out long number) => unchecked((int)number),
                _ => null,
            };
        }
        catch (JsonException) { return null; }
    }

    private static UserException NoService(string host, int port, int version, Exception inner)
        => new(version == 2 ? T($"No connection to {host}:{port}. Turn on the Direct Package Installer V2 in the etaHEN toolbox under Services.") : T($"No connection to {host}:{port}. Turn on the Direct Package Installer in the etaHEN toolbox under Services."), inner);
}
