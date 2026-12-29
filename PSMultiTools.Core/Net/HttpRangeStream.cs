using System.Net;
using System.Net.Http.Headers;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Downloads;

namespace PSMultiTools.Core.Net;

/// <summary>
/// A file on a web server as a stream, so a package can be opened without downloading it. Reading on from the last position uses the same connection.
/// The server has to support ranges.
/// </summary>
public sealed class HttpRangeStream : Stream
{
    private const int Attempts = 4;
    private static readonly TimeSpan AnswerTime = TimeSpan.FromSeconds(30);

    private readonly Uri address;
    private readonly RangeConditionHeaderValue? condition;
    private HttpResponseMessage? response;
    private Stream? content;
    private long contentPosition;

    private HttpRangeStream(Uri address, long length, string fileName, RangeConditionHeaderValue? condition)
        => (this.address, Length, FileName, this.condition) = (address, length, fileName, condition);

    /// <summary>Name of the file, as the server or the address tells it.</summary>
    public string FileName { get; }

    public override bool CanRead => true;
    public override bool CanSeek => true;
    public override bool CanWrite => false;
    public override long Length { get; }
    public override long Position { get; set; }

    /// <summary>Checks the address and reads the size of the file.</summary>
    public static async Task<HttpRangeStream> OpenAsync(Uri address, CancellationToken token)
    {
        using var first = await SendAsync(address, 0, 0, null, token).ConfigureAwait(false);
        if (first.StatusCode == HttpStatusCode.NotFound) throw new UserException(T($"Nothing found at {address}."));
        first.EnsureSuccessStatusCode();
        if (first.StatusCode != HttpStatusCode.PartialContent || first.Content.Headers.ContentRange?.Length is not { } length)
            throw new UserException(T("The server cannot send a part of a file. Download the package first."));
        var final = first.RequestMessage?.RequestUri ?? address;
        // A weak mark is no proof that the bytes are the same.
        var condition = first.Headers.ETag is { IsWeak: false } tag ? new RangeConditionHeaderValue(tag)
            : first.Content.Headers.LastModified is { } date ? new RangeConditionHeaderValue(date) : null;
        return new HttpRangeStream(final, length, FileDownload.NameOf(first, address), condition);
    }

    public override async ValueTask<int> ReadAsync(Memory<byte> buffer, CancellationToken cancellationToken = default)
    {
        if (Position >= Length || buffer.IsEmpty) return 0;
        for (int attempt = 1; ; attempt++)
        {
            try
            {
                if (content is null || contentPosition != Position) await ContinueAtAsync(Position, cancellationToken).ConfigureAwait(false);
                using var limit = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
                limit.CancelAfter(AnswerTime);
                int read = await content!.ReadAsync(buffer[..(int)Math.Min(buffer.Length, Length - Position)], limit.Token).ConfigureAwait(false);
                if (read == 0) throw new EndOfStreamException();
                Position = contentPosition += read;
                return read;
            }
            catch (Exception ex) when (ex is IOException or HttpRequestException or TimeoutException or OperationCanceledException && !cancellationToken.IsCancellationRequested)
            {
                Close(content, response);
                if (attempt == Attempts) throw;
                await Task.Delay(300 * attempt, cancellationToken).ConfigureAwait(false);
            }
        }
    }

    public override Task<int> ReadAsync(byte[] buffer, int offset, int count, CancellationToken cancellationToken) => ReadAsync(buffer.AsMemory(offset, count), cancellationToken).AsTask();

    public override int Read(byte[] buffer, int offset, int count) => ReadAsync(buffer.AsMemory(offset, count)).AsTask().GetAwaiter().GetResult();

    public override long Seek(long offset, SeekOrigin origin) => Position = origin switch { SeekOrigin.Begin => offset, SeekOrigin.Current => Position + offset, _ => Length + offset };

    public override void Flush() { }

    public override void SetLength(long value) => throw new NotSupportedException();

    public override void Write(byte[] buffer, int offset, int count) => throw new NotSupportedException();

    protected override void Dispose(bool disposing)
    {
        if (disposing) Close(content, response);
        base.Dispose(disposing);
    }

    private async Task ContinueAtAsync(long position, CancellationToken token)
    {
        Close(content, response);
        var next = await SendAsync(address, position, null, condition, token).ConfigureAwait(false);
        try
        {
            next.EnsureSuccessStatusCode();
            if (next.StatusCode != HttpStatusCode.PartialContent) throw new UserException(T("The file on the server has changed. Start again."));
            content = await next.Content.ReadAsStreamAsync(token).ConfigureAwait(false);
        }
        catch { next.Dispose(); throw; }
        (response, contentPosition) = (next, position);
    }

    private static async Task<HttpResponseMessage> SendAsync(Uri address, long from, long? to, RangeConditionHeaderValue? condition, CancellationToken token)
    {
        using var request = new HttpRequestMessage(HttpMethod.Get, address);
        request.Headers.Range = new RangeHeaderValue(from, to);
        request.Headers.IfRange = condition;
        // A compressed answer would have other positions.
        request.Headers.AcceptEncoding.Add(new StringWithQualityHeaderValue("identity"));
        using var limit = CancellationTokenSource.CreateLinkedTokenSource(token);
        limit.CancelAfter(AnswerTime);
        try { return await Http.Web.SendAsync(request, HttpCompletionOption.ResponseHeadersRead, limit.Token).ConfigureAwait(false); }
        catch (OperationCanceledException ex) when (!token.IsCancellationRequested) { throw new TimeoutException(null, ex); }
    }

    private void Close(Stream? stream, HttpResponseMessage? message)
    {
        stream?.Dispose();
        message?.Dispose();
        (content, response) = (null, null);
    }
}
