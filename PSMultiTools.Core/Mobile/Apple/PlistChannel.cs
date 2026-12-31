using System.Buffers.Binary;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Mobile.Apple;

/// <summary>A connection to a service of the device that sends and expects property lists.</summary>
internal sealed class PlistChannel(Stream stream) : IDisposable
{
    private const int MaxMessage = 64 << 20;

    public Stream Stream => stream;

    public async Task SendAsync(PlistDictionary message, CancellationToken token)
    {
        byte[] body = PropertyList.Write(message), packet = new byte[4 + body.Length];
        BinaryPrimitives.WriteInt32BigEndian(packet, body.Length);
        body.CopyTo(packet, 4);
        await stream.WriteAsync(packet, token).ConfigureAwait(false);
        await stream.FlushAsync(token).ConfigureAwait(false);
    }

    public async Task<PlistDictionary> ReceiveAsync(TimeSpan patience, CancellationToken token)
    {
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(token);
        timeout.CancelAfter(patience);
        try
        {
            byte[] header = new byte[4];
            await stream.ReadExactlyAsync(header, timeout.Token).ConfigureAwait(false);
            int size = BinaryPrimitives.ReadInt32BigEndian(header);
            if (size is < 0 or > MaxMessage) throw new InvalidDataException(T("The answer has an unknown format."));
            byte[] body = new byte[size];
            await stream.ReadExactlyAsync(body, timeout.Token).ConfigureAwait(false);
            return PropertyList.ReadDictionary(body);
        }
        catch (OperationCanceledException) when (!token.IsCancellationRequested) { throw new TimeoutException(); }
        catch (Exception ex) when (ex is EndOfStreamException or IOException) { throw new UserException(T("The device has closed the connection. Unlock it and try again."), ex); }
    }

    public async Task<PlistDictionary> AskAsync(PlistDictionary message, CancellationToken token)
    {
        await SendAsync(message, token).ConfigureAwait(false);
        return await ReceiveAsync(TimeSpan.FromSeconds(30), token).ConfigureAwait(false);
    }

    public void Dispose() => stream.Dispose();
}
