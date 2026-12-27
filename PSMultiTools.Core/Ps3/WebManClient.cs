using System.Globalization;
using System.Net;
using System.Text.RegularExpressions;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Ps3;

/// <summary>Answer of webMAN MOD to a command.</summary>
public sealed record WebManReply(bool Accepted, string Text);

/// <summary>A file or folder in a list of webMAN MOD.</summary>
/// <param name="Name">Name as text.</param>
/// <param name="Path">Complete path for web addresses, escaped.</param>
/// <param name="IsFolder">True for folders.</param>
/// <param name="Size">Size in bytes. Large files of old versions are rounded.</param>
public sealed record WebManEntry(string Name, string Path, bool IsFolder, long Size);

/// <summary>A ps3netsrv server the console is connected with.</summary>
/// <param name="Name">First part of its paths on the console, for example "net0".</param>
public sealed record WebManServer(string Name, string Host, int Port);

/// <summary>What webMAN MOD found out about a backup during its last scan.</summary>
/// <param name="Title">Title on the XMB.</param>
/// <param name="Icon">Path of the picture on the console or a web address, "" when there is none.</param>
public sealed record WebManGame(string Title, string Icon);

/// <summary>Temperatures in degrees Celsius.</summary>
public sealed record WebManStatus(int Cpu, int Rsx);

/// <summary>
/// The web server of webMAN MOD on the PS3: commands, lists of folders on the console and on its network servers, and files.
/// </summary>
public sealed partial class WebManClient : IDisposable
{
    /// <summary>List of the games, written by the last scan.</summary>
    private const string GameList = "/dev_hdd0/xmlhost/game_plugin/mygames.xml";
    private static readonly TimeSpan UsualTime = TimeSpan.FromSeconds(30), LongTime = TimeSpan.FromMinutes(10);
    private readonly HttpClient client;

    public WebManClient(string host, int port = 80)
    {
        Address = new UriBuilder("http", host.Trim(), port).Uri;
        var handler = new SocketsHttpHandler { ConnectTimeout = TimeSpan.FromSeconds(5), UseProxy = false };
        client = new HttpClient(handler) { BaseAddress = Address, Timeout = Timeout.InfiniteTimeSpan };
    }

    /// <summary>Start page of the web interface.</summary>
    public Uri Address { get; }

    /// <summary>Sends a command. Fails when the console cannot be reached, a refused command is a normal answer.</summary>
    public async Task<WebManReply> SendAsync(WebManCommand command, string[] values, CancellationToken token)
        => await SendAsync(command.PathFor(values), token, command.TakesLong, command.EndsConnection).ConfigureAwait(false);

    /// <param name="path">The address behind the host name, escaped.</param>
    /// <param name="token">Stops waiting. The console may finish the command anyway.</param>
    /// <param name="takesLong">Waits up to ten minutes for the answer.</param>
    /// <param name="endsConnection">A connection that ends without an answer is a success.</param>
    public async Task<WebManReply> SendAsync(string path, CancellationToken token, bool takesLong = false, bool endsConnection = false)
    {
        using var limit = CancellationTokenSource.CreateLinkedTokenSource(token);
        limit.CancelAfter(takesLong ? LongTime : UsualTime);
        try
        {
            using var response = await client.GetAsync(path, HttpCompletionOption.ResponseHeadersRead, limit.Token).ConfigureAwait(false);
            string page = ConsoleText.Decode(await response.Content.ReadAsByteArrayAsync(limit.Token).ConfigureAwait(false)), text = TextOf(page);
            if (response.IsSuccessStatusCode)
            {
                if (MountAnswer(page) is { } answer) return answer.Length > 0 ? new WebManReply(true, answer) : new WebManReply(false, T("webMAN MOD could not mount the backup."));
                // Some errors come as a normal page: "ERROR: Not in XMB!".
                return new WebManReply(!text.Contains("ERROR", StringComparison.Ordinal), text);
            }
            return new WebManReply(false, response.StatusCode switch
            {
                HttpStatusCode.Forbidden => T("webMAN MOD does not allow connections from this computer. Allow remote access in its setup."),
                HttpStatusCode.NotImplemented => T("This version of webMAN MOD does not know the command."),
                HttpStatusCode.ServiceUnavailable => T("webMAN MOD is busy. Try again when it has finished."),
                HttpStatusCode.NotFound => T("The path does not exist on the PS3."),
                _ => text.Length > 0 ? text : T($"The console answered with error {(int)response.StatusCode}."),
            });
        }
        catch (Exception ex) when (ex is HttpRequestException or IOException or OperationCanceledException)
        {
            token.ThrowIfCancellationRequested();
            // A console that restarts does not finish its answer.
            if (endsConnection && ex is IOException or HttpRequestException { HttpRequestError: HttpRequestError.ResponseEnded or HttpRequestError.InvalidResponse })
                return new WebManReply(true, "");
            throw NoConnection(ex);
        }
    }

    /// <summary>True when webMAN MOD answers.</summary>
    public async Task<bool> IsReachableAsync(CancellationToken token)
    {
        using var limit = CancellationTokenSource.CreateLinkedTokenSource(token);
        limit.CancelAfter(TimeSpan.FromSeconds(8));
        try
        {
            using var response = await client.GetAsync("/", HttpCompletionOption.ResponseHeadersRead, limit.Token).ConfigureAwait(false);
            return response.IsSuccessStatusCode;
        }
        catch (Exception ex) when (ex is HttpRequestException or IOException or OperationCanceledException)
        {
            token.ThrowIfCancellationRequested();
            return false;
        }
    }

    /// <summary>Temperatures, or null when the answer has none.</summary>
    public async Task<WebManStatus?> ReadStatusAsync(CancellationToken token)
    {
        var reply = await SendAsync("/cpursx_ps3", token).ConfigureAwait(false);
        return Temperatures().Match(reply.Text) is { Success: true } match ? new WebManStatus(Number(match.Groups[1].Value), Number(match.Groups[2].Value)) : null;
    }

    /// <summary>Files and folders of a folder. Null when it does not exist.</summary>
    /// <param name="path">Escaped path, for example "/net0/PS3ISO".</param>
    /// <param name="token">Cancellation.</param>
    public async Task<IReadOnlyList<WebManEntry>?> ListAsync(string path, CancellationToken token)
    {
        path = path.TrimEnd('/');
        if (await GetAsync(path + "/", 8 << 20, token).ConfigureAwait(false) is not { } page) return null;
        return ParseList(ConsoleText.Decode(page), path);
    }

    /// <summary>The network servers that are turned on in the setup of webMAN MOD.</summary>
    public async Task<IReadOnlyList<WebManServer>> ListServersAsync(CancellationToken token)
        => await GetAsync("/", 8 << 20, token).ConfigureAwait(false) is { } page ? ParseServers(ConsoleText.Decode(page)) : [];

    /// <summary>Titles and pictures from the last scan, by readable path. Empty when there was none.</summary>
    public async Task<IReadOnlyDictionary<string, WebManGame>> ReadGamesAsync(CancellationToken token)
        => await GetAsync(GameList, 32 << 20, token).ConfigureAwait(false) is { } list ? ParseGames(ConsoleText.Decode(list)) : new Dictionary<string, WebManGame>();

    /// <summary>A small file, or null when it does not exist or is too large.</summary>
    /// <param name="path">Escaped path.</param>
    /// <param name="maxSize">Largest size.</param>
    /// <param name="token">Cancellation.</param>
    public async Task<byte[]?> GetAsync(string path, int maxSize, CancellationToken token)
    {
        using var limit = CancellationTokenSource.CreateLinkedTokenSource(token);
        limit.CancelAfter(UsualTime);
        try
        {
            using var response = await client.GetAsync(path, HttpCompletionOption.ResponseHeadersRead, limit.Token).ConfigureAwait(false);
            if (!response.IsSuccessStatusCode || response.Content.Headers.ContentLength > maxSize) return null;
            return await response.Content.ReadAsByteArrayAsync(limit.Token).ConfigureAwait(false);
        }
        catch (Exception ex) when (ex is HttpRequestException or IOException or OperationCanceledException)
        {
            token.ThrowIfCancellationRequested();
            throw NoConnection(ex);
        }
    }

    /// <summary>
    /// The start of a large file. The server only sends files from the beginning, so later parts need the data in front of them.
    /// </summary>
    public async Task<Stream?> OpenStartAsync(string path, int maxSize, CancellationToken token)
        => await RequestAsync(path, token).ConfigureAwait(false) is var (response, source, length) ? new StartStream(response, source, length, maxSize, token) : null;

    /// <summary>A whole file, to read it once from the start to the end. Null when it does not exist.</summary>
    public async Task<Stream?> OpenAsync(string path, CancellationToken token)
        => await RequestAsync(path, token).ConfigureAwait(false) is var (response, source, length) ? new WholeStream(response, source, length, token) : null;

    private async Task<(HttpResponseMessage Response, Stream Source, long Length)?> RequestAsync(string path, CancellationToken token)
    {
        using var limit = CancellationTokenSource.CreateLinkedTokenSource(token);
        limit.CancelAfter(UsualTime);
        try
        {
            var response = await client.GetAsync(path, HttpCompletionOption.ResponseHeadersRead, limit.Token).ConfigureAwait(false);
            if (response.IsSuccessStatusCode && response.Content.Headers.ContentLength is { } length and >= 0)
                return (response, await response.Content.ReadAsStreamAsync(limit.Token).ConfigureAwait(false), length);
            response.Dispose();
            return null;
        }
        catch (Exception ex) when (ex is HttpRequestException or IOException or OperationCanceledException)
        {
            token.ThrowIfCancellationRequested();
            throw NoConnection(ex);
        }
    }

    public void Dispose() => client.Dispose();

    private UserException NoConnection(Exception error) => new(T($"No answer from {Address.Host}. Check the address and that webMAN MOD is running on the PS3."), error);

    // --- Pages ---

    internal static IReadOnlyList<WebManEntry> ParseList(string page, string folder)
    {
        var list = new List<WebManEntry>();
        foreach (Match row in ListRow().Matches(page))
        {
            string link = row.Groups["link"].Value, label = WebUtility.HtmlDecode(Tags().Replace(row.Groups["label"].Value, "")).Trim(), size = row.Groups["size"].Value;
            if (label is ".." or "." || link.Length == 0) continue;
            string path = link[0] == '/' ? link : $"{folder}/{link}";
            string name = WebManPath.Unescape(path[(path.LastIndexOf('/') + 1)..]);
            if (name.Length == 0) continue;
            // The start page only lists drives, and shows their free space instead of a size.
            bool isFolder = folder.Length == 0 || size.Contains("&lt;dir", StringComparison.OrdinalIgnoreCase);
            list.Add(new WebManEntry(name, path, isFolder, isFolder ? 0 : ParseSize(size)));
        }
        return list;
    }

    internal static IReadOnlyList<WebManServer> ParseServers(string page)
        => [.. ServerLink().Matches(page).Select(m => new WebManServer(m.Groups["name"].Value, m.Groups["host"].Value.Trim(), Number(m.Groups["port"].Value)))
            .DistinctBy(s => s.Name)];

    /// <summary>The list has a format of its own: older versions write complete tags, newer ones only the first letters.</summary>
    internal static IReadOnlyDictionary<string, WebManGame> ParseGames(string list)
    {
        var games = new Dictionary<string, WebManGame>(StringComparer.OrdinalIgnoreCase);
        foreach (Match table in GameTable().Matches(list))
        {
            string title = "", icon = "", action = "";
            foreach (Match pair in GamePair().Matches(table.Groups[1].Value))
            {
                string value = WebUtility.HtmlDecode(pair.Groups["value"].Value).Trim();
                switch (pair.Groups["key"].Value)
                {
                    case "title": title = value; break;
                    case "icon": icon = value; break;
                    case "module_action": action = value; break;
                }
            }
            int start = action.IndexOf("/mount_ps3/", StringComparison.OrdinalIgnoreCase);
            if (start < 0 || title.Length == 0) continue;
            games.TryAdd(WebManPath.Unescape(action[(start + 10)..]), new WebManGame(title, icon));
        }
        return games;
    }

    /// <summary>The size is exact in the tooltip and rounded in the text: title="4,697,882,624 Byte">4480 MB.</summary>
    private static long ParseSize(string cell)
    {
        if (ExactSize().Match(cell) is { Success: true } exact) return Long(exact.Groups[1].Value);
        if (RoundedSize().Match(Tags().Replace(cell, "")) is not { Success: true } rounded) return 0;
        int shift = rounded.Groups[2].Value.ToUpperInvariant() switch { "K" => 10, "M" => 20, "G" => 30, _ => 0 };
        return Long(rounded.Groups[1].Value) << shift;
    }

    private static long Long(string digits)
        => long.TryParse(string.Concat(digits.Where(char.IsAsciiDigit)), NumberStyles.None, CultureInfo.InvariantCulture, out long value) ? value : 0;

    private static int Number(string digits) => int.Parse(digits, NumberStyles.None, CultureInfo.InvariantCulture);

    /// <summary>
    /// What a page says about a mounted backup: the text behind the picture of the game. Returns "" when the mount has failed and null when the page is about something else.
    /// A failure is only the word "Error!" in the language of the console. Every other text has a second part or something in bold.
    /// </summary>
    internal static string? MountAnswer(string page)
    {
        string content = ContentOf(page);
        int start = content.IndexOf("id=\"mount\"", StringComparison.Ordinal), picture = content.LastIndexOf("<img ", StringComparison.Ordinal);
        if (start < 0 || picture < start || content.IndexOf("<hr", picture, StringComparison.Ordinal) is not (> 0 and var line)) return null;
        string answer = content[(line + 3)..];
        bool isMounted = answer.Contains("<hr", StringComparison.Ordinal) || answer.Contains("<b>", StringComparison.Ordinal);
        if (!isMounted) return "";
        // Behind the next line is only the link that unmounts the game.
        string text = TextOf("<hr" + answer.Split("<hr")[0].Replace("<br>", " ", StringComparison.Ordinal));
        return text.Length > 0 ? text : null;
    }

    /// <summary>The part of a page with the answer. Newer versions put it into its own element behind the menu.</summary>
    private static string ContentOf(string page)
    {
        if (page.IndexOf("id=\"content\"", StringComparison.Ordinal) is >= 0 and var start && page.IndexOf('>', start) is > 0 and var open) page = page[(open + 1)..];
        if (page.IndexOf("<div style=\"position:fixed", StringComparison.Ordinal) is >= 0 and var end) page = page[..end];
        return page;
    }

    /// <summary>The readable part of an answer, without the name of the program and buttons.</summary>
    internal static string TextOf(string page)
    {
        string text = Scripts().Replace(ContentOf(page), "");
        text = LineBreaks().Replace(text, "\n");
        text = WebUtility.HtmlDecode(Tags().Replace(text, ""));
        var lines = text.Split('\n').Select(l => Spaces().Replace(l, " ").Trim()).Where(l => l.Length > 1 && !l.StartsWith("webMAN", StringComparison.OrdinalIgnoreCase)).Take(6);
        string result = string.Join('\n', lines);
        return result.Length <= 400 ? result : result[..400] + "...";
    }

    [GeneratedRegex("""<tr><td[^>]*><a class="[^"]*"(?: href="(?<link>[^"]*)")?[^>]*>(?<label>.*?)</a>\s*<td>(?<size>.*?)<td>""", RegexOptions.Singleline)]
    private static partial Regex ListRow();

    [GeneratedRegex("""href="/(?<name>net\d)"[^>]*>\s*net\d\s*\((?<host>[^():]+):(?<port>\d{1,5})\)""")]
    private static partial Regex ServerLink();

    [GeneratedRegex("""<T(?:able)? key="[^"]*"[^>]*>(.*?)</T(?:able)?>""", RegexOptions.Singleline)]
    private static partial Regex GameTable();

    [GeneratedRegex("""<P(?:air)? key="(?<key>\w+)"><(?:String)?>(?<value>.*?)</(?:String)?></P(?:air)?>""", RegexOptions.Singleline)]
    private static partial Regex GamePair();

    [GeneratedRegex("""title="([\d.,' \u00A0]+)\s*\D[^"]*">""")]
    private static partial Regex ExactSize();

    [GeneratedRegex("""([\d.,']+)\s*([KMGB])""", RegexOptions.IgnoreCase)]
    private static partial Regex RoundedSize();

    [GeneratedRegex("""CPU:\s*(\d+).*?RSX:\s*(\d+)""", RegexOptions.Singleline)]
    private static partial Regex Temperatures();

    [GeneratedRegex("<(script|noscript|style|title)[^>]*>.*?</\\1>", RegexOptions.Singleline | RegexOptions.IgnoreCase)]
    private static partial Regex Scripts();

    [GeneratedRegex("<(br|hr|p|h1|h2|div|tr)\\b[^>]*>", RegexOptions.IgnoreCase)]
    private static partial Regex LineBreaks();

    [GeneratedRegex("<[^>]*>")]
    private static partial Regex Tags();

    [GeneratedRegex("\\s+")]
    private static partial Regex Spaces();

    /// <summary>A download with a known length. Closing the connection is the only way to stop a read that waits for data.</summary>
    private sealed class WholeStream(HttpResponseMessage response, Stream source, long length, CancellationToken token) : Stream
    {
        private readonly CancellationTokenRegistration stop = token.Register(response.Dispose);
        private long position;

        public override bool CanRead => true;
        public override bool CanSeek => false;
        public override bool CanWrite => false;
        public override long Length => length;
        public override long Position { get => position; set => throw new NotSupportedException(); }

        public override int Read(byte[] buffer, int offset, int count) => Read(buffer.AsSpan(offset, count));

        public override int Read(Span<byte> buffer)
        {
            try
            {
                int read = source.Read(buffer);
                position += read;
                return read;
            }
            catch (Exception ex) when (ex is IOException or ObjectDisposedException or HttpRequestException)
            {
                token.ThrowIfCancellationRequested();
                throw new UserException(T("The connection to the PS3 was lost."), ex);
            }
        }

        public override void Flush() { }
        public override long Seek(long offset, SeekOrigin origin) => throw new NotSupportedException();
        public override void SetLength(long value) => throw new NotSupportedException();
        public override void Write(byte[] buffer, int offset, int count) => throw new NotSupportedException();

        protected override void Dispose(bool disposing)
        {
            if (disposing) { stop.Dispose(); response.Dispose(); }
            base.Dispose(disposing);
        }
    }

    /// <summary>Keeps the received start of a file, so it can be read at any position up to a limit.</summary>
    private sealed class StartStream(HttpResponseMessage response, Stream source, long length, int maxSize, CancellationToken token) : Discs.ReadOnlyStream
    {
        private readonly CancellationTokenRegistration stop = token.Register(response.Dispose);
        private byte[] data = new byte[1 << 18];
        private int received;

        public override long Length => length;

        protected override int ReadCore(long position, Span<byte> buffer)
        {
            long wanted = position + buffer.Length;
            if (wanted > maxSize) throw new EndOfStreamException();
            if (wanted > data.Length) Array.Resize(ref data, (int)Math.Min(maxSize, Math.Max(wanted, data.Length * 2L)));
            while (received < wanted)
            {
                int read;
                try { read = source.Read(data, received, Math.Min(data.Length, (int)wanted) - received); }
                catch (Exception ex) when (ex is IOException or ObjectDisposedException or HttpRequestException)
                {
                    token.ThrowIfCancellationRequested();
                    throw new UserException(T("The connection to the PS3 was lost."), ex);
                }
                if (read == 0) throw new EndOfStreamException();
                received += read;
            }
            data.AsSpan((int)position, buffer.Length).CopyTo(buffer);
            return buffer.Length;
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing) { stop.Dispose(); response.Dispose(); }
            base.Dispose(disposing);
        }
    }
}
