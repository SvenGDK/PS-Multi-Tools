using System.Globalization;
using System.Diagnostics;
using System.Net;
using System.Net.Http.Headers;
using System.Security.Cryptography;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Net;

namespace PSMultiTools.Core.Downloads;

/// <summary>What a server says about a file before the transfer.</summary>
public sealed record RemoteFile(Uri Address, string FileName, long? Size, bool CanResume);

/// <summary>Live values of a transfer.</summary>
public readonly record struct TransferState(long Done, long? Total, double BytesPerSecond)
{
    public TimeSpan? Remaining => Total is { } total && BytesPerSecond > 1 ? TimeSpan.FromSeconds((total - Done) / BytesPerSecond) : null;
}

/// <summary>Downloads one file, continues partial downloads and checks the size and an optional SHA-256 value.</summary>
public sealed class FileDownload(HttpClient? client = null)
{
    private readonly HttpClient http = client ?? Http.Web;

    /// <summary>Asks the server for name and size.</summary>
    public async Task<RemoteFile> ProbeAsync(Uri address, CancellationToken token)
    {
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(token);
        timeout.CancelAfter(TimeSpan.FromSeconds(30));
        // A request for the first byte also works on servers that refuse HEAD, and tells whether a transfer can be continued.
        using var request = new HttpRequestMessage(HttpMethod.Get, address);
        request.Headers.Range = new RangeHeaderValue(0, 0);
        using var response = await SendAsync(request, timeout.Token).ConfigureAwait(false);
        long? size = response.Content.Headers.ContentRange?.Length ?? (response.StatusCode == HttpStatusCode.OK ? response.Content.Headers.ContentLength : null);
        return new RemoteFile(address, NameOf(response, address), size, response.StatusCode == HttpStatusCode.PartialContent);
    }

    /// <summary>
    /// Transfers the file to <paramref name="target"/>. While it runs, the data is in "name.part". After a failure the next call
    /// continues there, as long as the server still offers the same file. A cancelled download leaves nothing behind.
    /// </summary>
    public async Task DownloadAsync(Uri address, string target, string? sha256, IProgress<TransferState>? progress, CancellationToken token)
    {
        string part = target + ".part";
        Folders.Create(Path.GetDirectoryName(Path.GetFullPath(target))!);
        try
        {
            for (int attempt = 0; ; attempt++)
            {
                try { await TransferAsync(address, part, progress, token).ConfigureAwait(false); break; }
                catch (Exception ex) when (attempt < 4 && !token.IsCancellationRequested && IsTemporary(ex))
                {
                    await Task.Delay(TimeSpan.FromSeconds(1 << attempt), token).ConfigureAwait(false);
                }
            }
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested)
        {
            Discard(part);
            throw;
        }

        if (sha256 is { Length: 64 })
        {
            string actual;
            await using (var file = File.OpenRead(part)) actual = Convert.ToHexString(await SHA256.HashDataAsync(file, token).ConfigureAwait(false));
            if (!actual.Equals(sha256, StringComparison.OrdinalIgnoreCase))
            {
                Discard(part);
                throw new UserException(T("The checksum of the downloaded file is wrong. The file was deleted. Try again."));
            }
        }
        File.Move(part, target, overwrite: true);
        File.Delete(MarkOf(part));
    }

    /// <summary>Remembers which file on the server a partial download belongs to.</summary>
    private static string MarkOf(string part) => part + ".id";

    private static void Discard(string part)
    {
        File.Delete(part);
        File.Delete(MarkOf(part));
    }

    /// <summary>The mark of a response: address and the version the server gives (ETag or date). Null when the server gives none.</summary>
    private static string? VersionOf(HttpResponseMessage response) => response.Headers.ETag is { IsWeak: false } tag ? tag.ToString() : response.Content.Headers.LastModified?.ToString("R", CultureInfo.InvariantCulture);

    private async Task TransferAsync(Uri address, string part, IProgress<TransferState>? progress, CancellationToken token)
    {
        string mark = MarkOf(part);
        string[] known = File.Exists(mark) ? await File.ReadAllLinesAsync(mark, token).ConfigureAwait(false) : [];
        bool canResume = known.Length == 2 && known[0] == address.AbsoluteUri && File.Exists(part);
        long have = canResume ? ByteSize.OfFile(part) : 0;
        using var request = new HttpRequestMessage(HttpMethod.Get, address);
        if (have > 0)
        {
            request.Headers.Range = new RangeHeaderValue(have, null);
            // With this header the server sends the whole file when it has changed.
            request.Headers.TryAddWithoutValidation("If-Range", known[1]);
        }
        using var response = await SendAsync(request, token, allowRangeError: have > 0).ConfigureAwait(false);
        if (response.StatusCode == HttpStatusCode.RequestedRangeNotSatisfiable)
        {
            // The partial file is complete already or belongs to another version.
            if (response.Content.Headers.ContentRange?.Length == have) return;
            Discard(part);
            throw new IOException(T("The partial download no longer matches the file on the server."));
        }

        bool resumed = response.StatusCode == HttpStatusCode.PartialContent && response.Content.Headers.ContentRange?.From == have;
        if (!resumed)
        {
            have = 0;
            if (VersionOf(response) is { } version) await File.WriteAllLinesAsync(mark, [address.AbsoluteUri, version], token).ConfigureAwait(false);
            else File.Delete(mark);
        }
        long? total = response.Content.Headers.ContentLength is { } length ? have + length : null;
        if (total is { } needed) DiskSpace.Require(Path.GetDirectoryName(Path.GetFullPath(part))!, needed - have);

        await using var file = new FileStream(part, resumed ? FileMode.Append : FileMode.Create, FileAccess.Write, FileShare.Read, 1 << 16, FileOptions.Asynchronous);
        await using var source = await response.Content.ReadAsStreamAsync(token).ConfigureAwait(false);
        byte[] buffer = new byte[1 << 17];
        long done = have, windowBytes = 0;
        double speed = 0;
        var watch = Stopwatch.StartNew();
        progress?.Report(new TransferState(done, total, 0));
        while (true)
        {
            using var stall = CancellationTokenSource.CreateLinkedTokenSource(token);
            stall.CancelAfter(TimeSpan.FromSeconds(45));
            int read;
            try { read = await source.ReadAsync(buffer, stall.Token).ConfigureAwait(false); }
            catch (OperationCanceledException) when (!token.IsCancellationRequested) { throw new IOException(T("The server stopped sending data.")); }
            if (read == 0) break;
            await file.WriteAsync(buffer.AsMemory(0, read), token).ConfigureAwait(false);
            done += read;
            windowBytes += read;
            double seconds = watch.Elapsed.TotalSeconds;
            if (seconds < 0.25) continue;
            double current = windowBytes / seconds;
            speed = speed <= 0 ? current : (speed * 0.7) + (current * 0.3);
            windowBytes = 0;
            watch.Restart();
            progress?.Report(new TransferState(done, total, speed));
        }
        if (total is { } expected && done != expected) throw new IOException(T("The connection ended before the file was complete."));
        progress?.Report(new TransferState(done, total ?? done, speed));
    }

    private async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken token, bool allowRangeError = false)
    {
        var response = await http.SendAsync(request, HttpCompletionOption.ResponseHeadersRead, token).ConfigureAwait(false);
        if (response.IsSuccessStatusCode || (allowRangeError && response.StatusCode == HttpStatusCode.RequestedRangeNotSatisfiable)) return response;
        var status = response.StatusCode;
        response.Dispose();
        if (status is HttpStatusCode.NotFound or HttpStatusCode.Gone) throw new UserException(T("The file is no longer available on the server."));
        throw new HttpRequestException($"The server answered with error {(int)status}.", null, status);
    }

    private static bool IsTemporary(Exception error) => error is IOException
        || error is HttpRequestException { StatusCode: null or HttpStatusCode.BadGateway or HttpStatusCode.ServiceUnavailable or HttpStatusCode.GatewayTimeout or HttpStatusCode.TooManyRequests };

    /// <summary>The name the server sends, else the last part of the address.</summary>
    internal static string NameOf(HttpResponseMessage response, Uri address)
    {
        var disposition = response.Content.Headers.ContentDisposition;
        string? name = disposition?.FileNameStar ?? disposition?.FileName?.Trim('"');
        if (string.IsNullOrWhiteSpace(name)) name = Uri.UnescapeDataString(address.Segments[^1].TrimEnd('/'));
        return FileNames.Clean(name, "download");
    }
}
