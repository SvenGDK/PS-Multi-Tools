using System.Globalization;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Ps5;

/// <summary>A file that the server offers.</summary>
public sealed class SharedFile
{
    private const int BlockSize = 1 << 20;
    private readonly bool[] sent;
    private int count;

    internal SharedFile(string path)
    {
        var info = new FileInfo(path);
        (Path, Name, Size) = (info.FullName, info.Name, info.Size);
        Modified = info.LastWriteTimeUtc;
        // The address depends on the content, so a paused download on the console never continues with another file.
        Id = Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes($"{info.FullName}|{Size}|{Modified.Ticks}")))[..12].ToLowerInvariant();
        sent = new bool[(Size + BlockSize - 1) / BlockSize];
    }

    public string Id { get; }

    public string Path { get; }

    public string Name { get; }

    public long Size { get; }

    internal DateTime Modified { get; }

    /// <summary>Part of the file that a client has loaded, 0 to 1. Repeated requests do not count twice.</summary>
    public double Progress => sent.Length == 0 ? 1 : (double)Volatile.Read(ref count) / sent.Length;

    internal void MarkSent(long offset, int length)
    {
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
    private readonly Dictionary<string, SharedFile> files = [];
    private readonly Action<string> log;

    private PkgServer(TcpListener listener, Action<string> log) => (this.listener, this.log) = (listener, log);

    public int Port => ((IPEndPoint)listener.LocalEndpoint).Port;

    public IReadOnlyList<SharedFile> Files { get { lock (files) return [.. files.Values]; } }

    /// <summary>Starts the server. The log gets one line per request, from worker threads.</summary>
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

    /// <summary>Offers a file and returns its entry.</summary>
    public SharedFile Share(string path)
    {
        if (!File.Exists(path)) throw new UserException(T($"The file {path} does not exist."));
        var file = new SharedFile(path);
        lock (files)
        {
            if (files.TryGetValue(file.Id, out var known)) return known;
            files[file.Id] = file;
        }
        return file;
    }

    /// <summary>The address of a file for a client that reaches this computer under <paramref name="host"/>.</summary>
    public Uri AddressOf(SharedFile file, string host) => new($"http://{host}:{Port}/pkg/{file.Id}.pkg");

    /// <summary>The own address on the way to a console. Nothing is sent, the system only looks up its routes. Null when there is no way.</summary>
    public static string? AddressTowards(string host)
    {
        try
        {
            using var socket = new Socket(AddressFamily.InterNetwork, SocketType.Dgram, ProtocolType.Udp);
            socket.Connect(host.Trim(), 9);
            return ((IPEndPoint)socket.LocalEndPoint!).Address.ToString();
        }
        catch (Exception ex) when (ex is SocketException or ArgumentException) { return null; }
    }

    /// <summary>All IPv4 addresses of this computer with the name of their network adapter.</summary>
    public static IReadOnlyList<(string Address, string Adapter)> OwnAddresses()
    {
        try
        {
            return [.. NetworkInterface.GetAllNetworkInterfaces().Where(n => n.OperationalStatus == OperationalStatus.Up && n.NetworkInterfaceType != NetworkInterfaceType.Loopback)
                .SelectMany(n => n.GetIPProperties().UnicastAddresses.Where(a => a.Address.AddressFamily == AddressFamily.InterNetwork).Select(a => (a.Address.ToString(), n.Name)))];
        }
        catch (NetworkInformationException ex) { AppLog.Error("The network adapters could not be read", ex); return []; }
    }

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
            catch (SocketException ex) { AppLog.Error("The web server could not take a connection", ex); continue; }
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

        SharedFile? file;
        lock (files) file = request.Path.StartsWith("/pkg/", StringComparison.Ordinal) && request.Path.EndsWith(".pkg", StringComparison.Ordinal) ? files.GetValueOrDefault(request.Path[5..^4]) : null;
        if (file is null || !File.Exists(file.Path))
        {
            log(T($"{client}: {request.Path} does not exist"));
            await RespondAsync(stream, 404, Page("404", $"<p>{T("There is nothing here.")}</p>"), keep, head).ConfigureAwait(false);
            return keep;
        }

        await using var source = new FileStream(file.Path, FileMode.Open, FileAccess.Read, FileShare.Read, 1, FileOptions.Asynchronous | FileOptions.SequentialScan);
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
            .Append($"Content-Disposition: attachment; filename*=UTF-8''{Uri.EscapeDataString(file.Name)}\r\n").Append($"ETag: {tag}\r\n").Append(CultureInfo.InvariantCulture, $"Last-Modified: {file.Modified:R}\r\n");
        if (state == RangeState.Partial) header.Append(CultureInfo.InvariantCulture, $"Content-Range: bytes {from}-{to}/{file.Size}\r\n");
        header.Append(keep ? "Connection: keep-alive\r\n\r\n" : "Connection: close\r\n\r\n");
        await stream.WriteAsync(Encoding.Latin1.GetBytes(header.ToString()), stop.Token).ConfigureAwait(false);
        if (head) return keep;

        source.Position = from;
        byte[] buffer = new byte[1 << 18];
        for (long done = 0; done < length;)
        {
            int read = await source.ReadAsync(buffer.AsMemory(0, (int)Math.Min(buffer.Length, length - done)), stop.Token).ConfigureAwait(false);
            if (read == 0) return false;
            await stream.WriteAsync(buffer.AsMemory(0, read), stop.Token).ConfigureAwait(false);
            file.MarkSent(from + done, read);
            done += read;
        }
        return keep;
    }

    private enum RangeState { None, Partial, Invalid }

    /// <summary>One range: "bytes=0-99", "bytes=100-" or "bytes=-500". Several ranges and other units are ignored, which HTTP allows.</summary>
    private static (long From, long To, RangeState State) ParseRange(string? text, long size)
    {
        var all = (0L, size - 1, RangeState.None);
        if (text is null || !text.StartsWith("bytes=", StringComparison.OrdinalIgnoreCase) || text.Contains(',')) return all;
        string[] parts = text[6..].Split('-', 2);
        if (parts.Length != 2) return all;
        bool hasFrom = long.TryParse(parts[0].Trim(), NumberStyles.None, CultureInfo.InvariantCulture, out long from);
        bool hasTo = long.TryParse(parts[1].Trim(), NumberStyles.None, CultureInfo.InvariantCulture, out long to);
        if (!hasFrom && !hasTo) return all;
        if (!hasFrom) return to == 0 || size == 0 ? (0, 0, RangeState.Invalid) : (Math.Max(0, size - to), size - 1, RangeState.Partial);
        if (!hasTo || to >= size) to = size - 1;
        return from >= size || from > to ? (0, 0, RangeState.Invalid) : (from, to, RangeState.Partial);
    }

    private async Task RespondAsync(NetworkStream stream, int status, string html, bool keepAlive, bool headOnly, string moreHeaders = "")
    {
        byte[] body = Encoding.UTF8.GetBytes(html);
        string reason = status switch { 200 => "OK", 400 => "Bad Request", 404 => "Not Found", 405 => "Method Not Allowed", 416 => "Range Not Satisfiable", _ => "Error" };
        string header = string.Create(CultureInfo.InvariantCulture, $"HTTP/1.1 {status} {reason}\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: {body.Length}\r\n{moreHeaders}Connection: {(keepAlive ? "keep-alive" : "close")}\r\n\r\n");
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
