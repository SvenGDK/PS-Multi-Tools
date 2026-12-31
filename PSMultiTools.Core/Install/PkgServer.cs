using System.Collections.Concurrent;
using System.Diagnostics;
using System.Globalization;
using System.Net;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Install;

/// <summary>A package that the server offers.</summary>
public sealed class SharedFile
{
    private const int BlockSize = 1 << 20;
    private readonly bool[] sent;
    private int count;
    private long lastRequest;

    internal SharedFile(SendPackage content)
    {
        Content = content;
        // The address depends on the content, so a paused download on the console never continues with another file.
        Id = PkgServer.IdOf($"{content.Key}|{content.Size}");
        sent = new bool[(content.Size + BlockSize - 1) / BlockSize];
    }

    public string Id { get; }

    public SendPackage Content { get; }

    public string Name => Content.FileName;

    public long Size => Content.Size;

    /// <summary>Time of the last sent block (<see cref="Stopwatch.GetTimestamp"/>), 0 when the console has not loaded anything.</summary>
    public long LastRequest => Volatile.Read(ref lastRequest);

    /// <summary>Part of the file that a client has loaded, 0 to 1. Repeated requests do not count twice.</summary>
    public double Progress => sent.Length == 0 ? 1 : (double)Volatile.Read(ref count) / sent.Length;

    public long Loaded => (long)(Size * Progress);

    /// <summary>Forgets the time of the last block, so a new try can wait for the console again.</summary>
    internal void Restart() => Volatile.Write(ref lastRequest, 0);

    internal void MarkSent(long offset, int length)
    {
        Volatile.Write(ref lastRequest, Stopwatch.GetTimestamp());
        long end = offset + length;
        // A block counts when its last byte was sent.
        for (long block = offset / BlockSize; block < sent.Length && Math.Min(Size, (block + 1) * BlockSize) <= end; block++)
            if (!Interlocked.Exchange(ref sent[block], true)) Interlocked.Increment(ref count);
    }
}

/// <summary>
/// A small web server that offers PKG files to a console. It uses a plain TCP socket, so it needs no administrator rights,
/// and supports ranges, because the console loads a package in parts and continues interrupted downloads.
/// </summary>
public sealed class PkgServer : IDisposable
{
    public const int DefaultPort = 19397;
    private const int MaxHeader = 16 << 10;
    private static readonly TimeSpan IdleTime = TimeSpan.FromSeconds(60);

    private readonly TcpListener listener;
    private readonly CancellationTokenSource stop = new();
    private readonly ConcurrentDictionary<string, SharedFile> files = new();
    private readonly ConcurrentDictionary<string, string> manifests = new();
    private readonly Action<string> log;

    private PkgServer(TcpListener listener, Action<string> log) => (this.listener, this.log) = (listener, log);

    public int Port => ((IPEndPoint)listener.LocalEndpoint).Port;

    public IReadOnlyList<SharedFile> Files => [.. files.Values];

    /// <summary>Starts the server. The log gets one line per request, from worker threads. Port 0 takes any free port.</summary>
    public static PkgServer Start(int port, Action<string> log)
    {
        var listener = new TcpListener(IPAddress.Any, port);
        try { listener.Start(); }
        catch (SocketException ex)
        {
            throw new UserException(ex.SocketErrorCode == SocketError.AddressAlreadyInUse
                ? T($"Port {port} is in use by another program. Choose another port.") : T($"The web server could not start on port {port}. {ex.Message}"), ex);
        }
        var server = new PkgServer(listener, log);
        _ = Task.Run(server.AcceptAsync);
        return server;
    }

    /// <summary>Offers a package and returns its entry. A second try keeps the parts that the console has already, except when it had the whole package.</summary>
    public SharedFile Share(SendPackage content)
    {
        var file = new SharedFile(content);
        if (files.TryGetValue(file.Id, out var known) && known.Loaded < known.Size) file = known;
        file.Restart();
        return files[file.Id] = file;
    }

    /// <summary>Ends the offer. A console that loads the package at this moment gets no more data.</summary>
    public void Remove(SharedFile file) => files.TryRemove(file.Id, out _);

    /// <summary>The address of a package for a client that reaches this computer under <paramref name="host"/>.</summary>
    public Uri AddressOf(SharedFile file, string host) => AddressOf(host, $"{file.Id}.pkg");

    public Uri? IconOf(SharedFile file, string host) => file.Content.Icon is null ? null : AddressOf(host, $"{file.Id}.png");

    /// <summary>Offers the description that the installer of GoldHEN loads first, and returns its address.</summary>
    public Uri ManifestOf(SendPackage content, Uri address, string host)
    {
        string id = IdOf($"manifest|{address.AbsoluteUri}|{content.Size}");
        manifests[id] = string.Create(CultureInfo.InvariantCulture, $"{{\"originalFileSize\":{content.Size},\"packageDigest\":\"{content.Digest}\",\"numberOfSplitFiles\":1,")
            + string.Create(CultureInfo.InvariantCulture, $"\"pieces\":[{{\"url\":{ConsoleRequest.Quote(address.AbsoluteUri)},\"fileOffset\":0,\"fileSize\":{content.Size},\"hashValue\":\"{new string('0', 40)}\"}}]}}");
        return AddressOf(host, $"{id}.json");
    }

    internal static string IdOf(string text) => Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(text)))[..12].ToLowerInvariant();

    private Uri AddressOf(string host, string name) => new($"http://{host}:{Port}/pkg/{name}");

    public void Dispose()
    {
        if (stop.IsCancellationRequested) return;
        stop.Cancel();
        listener.Dispose();
    }

    private async Task AcceptAsync()
    {
        while (!stop.IsCancellationRequested)
        {
            TcpClient client;
            try { client = await listener.AcceptTcpClientAsync(stop.Token).ConfigureAwait(false); }
            catch (Exception ex) when (ex is OperationCanceledException or ObjectDisposedException) { return; }
            catch (SocketException ex)
            {
                AppLog.Error("The web server could not take a connection", ex);
                await Task.Delay(200).ConfigureAwait(false);
                continue;
            }
            _ = Task.Run(() => ServeAsync(client));
        }
    }

    private async Task ServeAsync(TcpClient client)
    {
        using (client)
        {
            try
            {
                client.NoDelay = true;
                var stream = client.GetStream();
                byte[] buffer = new byte[MaxHeader];
                int filled = 0;
                while (true)
                {
                    int end;
                    while ((end = buffer.AsSpan(0, filled).IndexOf("\r\n\r\n"u8)) < 0)
                    {
                        if (filled == buffer.Length) { await RespondAsync(stream, 431, "Request header too large", false, false).ConfigureAwait(false); return; }
                        using var idle = CancellationTokenSource.CreateLinkedTokenSource(stop.Token);
                        idle.CancelAfter(IdleTime);
                        int read = await stream.ReadAsync(buffer.AsMemory(filled), idle.Token).ConfigureAwait(false);
                        if (read == 0) return;
                        filled += read;
                    }
                    var request = Request.Parse(Encoding.Latin1.GetString(buffer, 0, end));
                    filled -= end + 4;
                    buffer.AsSpan(end + 4, filled).CopyTo(buffer);
                    if (request is null) { await RespondAsync(stream, 400, "Bad request", false, false).ConfigureAwait(false); return; }
                    if (!await AnswerAsync(stream, request, client.Client.RemoteEndPoint).ConfigureAwait(false)) return;
                }
            }
            catch (Exception ex) when (ex is IOException or SocketException or OperationCanceledException or ObjectDisposedException) { /* The console closes connections at any time. */ }
            catch (Exception ex) when (ex is HttpRequestException or UserException or TimeoutException) { log(UserException.Describe(ex)); }
        }
    }

    /// <returns>False when the connection has to be closed.</returns>
    private async Task<bool> AnswerAsync(NetworkStream stream, Request request, EndPoint? client)
    {
        bool head = request.Method == "HEAD", keep = request.KeepAlive;
        if (!head && request.Method != "GET")
        {
            await RespondAsync(stream, 405, "Only GET and HEAD are allowed.", false, false, "Allow: GET, HEAD\r\n").ConfigureAwait(false);
            return false;
        }
        if (request.Path == "/") { await RespondAsync(stream, 200, IndexPage(), keep, head).ConfigureAwait(false); return keep; }

        string name = request.Path.StartsWith("/pkg/", StringComparison.Ordinal) ? request.Path[5..] : "", id = Path.GetFileNameWithoutExtension(name);
        var file = files.GetValueOrDefault(id);
        switch (Path.GetExtension(name))
        {
            case ".png" when file?.Content.Icon is { } icon: await RespondAsync(stream, 200, icon, "image/png", keep, head).ConfigureAwait(false); return keep;
            case ".json" when manifests.TryGetValue(id, out string? manifest):
                log(T($"{client}: description of the package"));
                await RespondAsync(stream, 200, Encoding.UTF8.GetBytes(manifest), "application/json", keep, head).ConfigureAwait(false);
                return keep;
        }
        if (file?.Content.OpenAsync is not { } open || !name.EndsWith(".pkg", StringComparison.Ordinal))
        {
            log(T($"{client}: {request.Path} does not exist"));
            await RespondAsync(stream, 404, Page("404", $"<p>{T("There is nothing here.")}</p>"), keep, head).ConfigureAwait(false);
            return keep;
        }

        Stream opened;
        try { opened = await open(stop.Token).ConfigureAwait(false); }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or HttpRequestException or UserException)
        {
            log($"{client}: {UserException.Describe(ex)}");
            await RespondAsync(stream, 404, "", keep, head).ConfigureAwait(false);
            return keep;
        }
        await using var source = opened;
        string tag = $"\"{file.Id}\"";
        var (from, to, state) = request.IfRange is { } condition && condition != tag ? (0L, file.Size - 1, RangeState.None) : ParseRange(request.Range, file.Size);
        if (state == RangeState.Invalid || source.Length != file.Size)
        {
            log(T($"{client}: {file.Name}, the range {request.Range} is not possible"));
            await RespondAsync(stream, 416, "", keep, head, $"Content-Range: bytes */{file.Size}\r\n").ConfigureAwait(false);
            return keep;
        }
        long length = file.Size == 0 ? 0 : to - from + 1;
        log(state == RangeState.Partial ? T($"{client}: {file.Name}, bytes {from} to {to}") : head ? T($"{client}: {file.Name}, header only") : $"{client}: {file.Name}");
        var header = new StringBuilder().Append(state == RangeState.Partial ? "HTTP/1.1 206 Partial Content\r\n" : "HTTP/1.1 200 OK\r\n")
            .Append("Content-Type: application/octet-stream\r\n").Append(CultureInfo.InvariantCulture, $"Content-Length: {length}\r\n").Append("Accept-Ranges: bytes\r\n")
            .Append($"Content-Disposition: attachment; filename*=UTF-8''{Uri.EscapeDataString(file.Name)}\r\n").Append($"ETag: {tag}\r\n");
        if (state == RangeState.Partial) header.Append(CultureInfo.InvariantCulture, $"Content-Range: bytes {from}-{to}/{file.Size}\r\n");
        header.Append(keep ? "Connection: keep-alive\r\n\r\n" : "Connection: close\r\n\r\n");
        await stream.WriteAsync(Encoding.Latin1.GetBytes(header.ToString()), stop.Token).ConfigureAwait(false);
        if (head) return keep;

        source.Position = from;
        byte[] buffer = new byte[1 << 18];
        for (long done = 0; done < length;)
        {
            int read;
            try { read = await source.ReadAsync(buffer.AsMemory(0, (int)Math.Min(buffer.Length, length - done)), stop.Token).ConfigureAwait(false); }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
            {
                log($"{file.Name}: {UserException.Describe(ex)}");
                return false;
            }
            if (read == 0 || !files.ContainsKey(file.Id)) return false;
            await stream.WriteAsync(buffer.AsMemory(0, read), stop.Token).ConfigureAwait(false);
            file.MarkSent(from + done, read);
            done += read;
        }
        return keep;
    }

    private enum RangeState { None, Partial, Invalid }

    /// <summary>One range: "bytes=0-99", "bytes=100-" or "bytes=-500". Several ranges, other units and everything that is no range are ignored, as HTTP wants it.</summary>
    private static (long From, long To, RangeState State) ParseRange(string? text, long size)
    {
        var all = (0L, size - 1, RangeState.None);
        if (text is null || !text.StartsWith("bytes=", StringComparison.OrdinalIgnoreCase)) return all;
        string[] parts = text[6..].Split('-', 2, StringSplitOptions.TrimEntries);
        if (parts.Length != 2) return all;
        if (parts[0].Length == 0)
        {
            if (Number(parts[1]) is not { } count) return all;
            return count == 0 || size == 0 ? (0, 0, RangeState.Invalid) : (Math.Max(0, size - count), size - 1, RangeState.Partial);
        }
        if (Number(parts[0]) is not { } from || (parts[1].Length == 0 ? long.MaxValue : Number(parts[1])) is not { } last) return all;
        long to = Math.Min(last, size - 1);
        return from > to ? (0, 0, RangeState.Invalid) : (from, to, RangeState.Partial);

        // Null when the text has other signs than digits. A number that is too large stands behind the end of every file.
        static long? Number(string text)
            => text.Length == 0 || !text.All(char.IsAsciiDigit) ? null : long.TryParse(text, NumberStyles.None, CultureInfo.InvariantCulture, out long number) ? number : long.MaxValue;
    }

    private Task RespondAsync(NetworkStream stream, int status, string html, bool keepAlive, bool headOnly, string moreHeaders = "")
        => RespondAsync(stream, status, Encoding.UTF8.GetBytes(html), "text/html; charset=utf-8", keepAlive, headOnly, moreHeaders);

    private async Task RespondAsync(NetworkStream stream, int status, byte[] body, string type, bool keepAlive, bool headOnly, string moreHeaders = "")
    {
        string reason = status switch { 200 => "OK", 400 => "Bad Request", 404 => "Not Found", 405 => "Method Not Allowed", 416 => "Range Not Satisfiable", _ => "Error" };
        string header = string.Create(CultureInfo.InvariantCulture, $"HTTP/1.1 {status} {reason}\r\nContent-Type: {type}\r\nContent-Length: {body.Length}\r\n{moreHeaders}Connection: {(keepAlive ? "keep-alive" : "close")}\r\n\r\n");
        await stream.WriteAsync(Encoding.Latin1.GetBytes(header), stop.Token).ConfigureAwait(false);
        if (!headOnly) await stream.WriteAsync(body, stop.Token).ConfigureAwait(false);
    }

    private string IndexPage()
    {
        var list = new StringBuilder();
        foreach (var file in Files) list.Append(CultureInfo.InvariantCulture, $"<li><a href=\"/pkg/{file.Id}.pkg\">{WebUtility.HtmlEncode(file.Name)}</a> ({ByteSize.Format(file.Size)})</li>");
        return Page($"PS Multi Tools {AppInfo.VersionText}", list.Length > 0 ? $"<p>{T("PKG web server")}</p><ul>{list}</ul>" : $"<p>{T("PKG web server")}. {T("No file is offered.")}</p>");
    }

    private static string Page(string title, string body) => $"<!DOCTYPE html><html lang=\"{Texts.Current.Code}\" dir=\"{(Texts.Current.IsRightToLeft ? "rtl" : "ltr")}\"><head><meta charset=\"utf-8\"><title>{title}</title></head><body style=\"font-family:sans-serif\"><h1>{title}</h1>{body}</body></html>";

    private sealed record Request(string Method, string Path, string? Range, string? IfRange, bool KeepAlive)
    {
        public static Request? Parse(string text)
        {
            string[] lines = text.Split("\r\n");
            string[] first = lines[0].Split(' ');
            if (first.Length != 3 || !first[2].StartsWith("HTTP/1.", StringComparison.Ordinal) || first[1].Length == 0) return null;
            var headers = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            foreach (string line in lines.Skip(1)) if (line.IndexOf(':') is > 0 and var colon) headers[line[..colon].Trim()] = line[(colon + 1)..].Trim();
            // A proxy sends the complete address instead of the path.
            string path = first[1].StartsWith('/') ? first[1] : Uri.TryCreate(first[1], UriKind.Absolute, out var uri) ? uri.AbsolutePath : "";
            int query = path.IndexOfAny(['?', '#']);
            if (query >= 0) path = path[..query];
            string connection = headers.GetValueOrDefault("Connection") ?? "";
            bool keep = first[2] == "HTTP/1.1" ? !connection.Contains("close", StringComparison.OrdinalIgnoreCase) : connection.Contains("keep-alive", StringComparison.OrdinalIgnoreCase);
            return new Request(first[0], Uri.UnescapeDataString(path), headers.GetValueOrDefault("Range"), headers.GetValueOrDefault("If-Range"), keep);
        }
    }
}
