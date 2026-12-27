using System.Buffers.Binary;
using System.Net.Sockets;
using System.Text;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Discs;

namespace PSMultiTools.Core.Ps3;

/// <summary>A file or folder on a ps3netsrv server.</summary>
/// <param name="Name">Name as text.</param>
/// <param name="Path">Path on the server as the server writes it. Servers on Windows do not use UTF-8.</param>
/// <param name="IsFolder">True for folders.</param>
/// <param name="Size">Size in bytes, 0 for folders.</param>
public sealed record NetIsoEntry(string Name, byte[] Path, bool IsFolder, long Size);

/// <summary>
/// Reads folders and files of a ps3netsrv server with the same protocol as the console. The server allows one connection per computer,
/// so the console is not disturbed.
/// </summary>
public sealed class NetIsoClient : IDisposable
{
    public const int DefaultPort = 38008;
    private const ushort OpenFileCommand = 0x1224, ReadFileCommand = 0x1227, OpenFolderCommand = 0x122A, FolderSizeCommand = 0x1231, ReadFolderCommand = 0x1232;
    private const int CommandSize = 16;
    private const int EntrySize = 529;
    private const int MaxEntries = 100_000;
    private const int MaxRead = 1 << 20;
    private readonly TcpClient client;
    private readonly NetworkStream stream;

    private NetIsoClient(TcpClient client)
    {
        this.client = client;
        stream = client.GetStream();
        stream.ReadTimeout = stream.WriteTimeout = 20_000;
    }

    public static async Task<NetIsoClient> ConnectAsync(string host, int port, CancellationToken token)
    {
        using var limit = CancellationTokenSource.CreateLinkedTokenSource(token);
        limit.CancelAfter(TimeSpan.FromSeconds(4));
        var client = new TcpClient { NoDelay = true };
        try
        {
            await client.ConnectAsync(host, port, limit.Token).ConfigureAwait(false);
            return new NetIsoClient(client);
        }
        catch (Exception ex) when (ex is SocketException or OperationCanceledException or ArgumentException)
        {
            client.Dispose();
            token.ThrowIfCancellationRequested();
            throw new UserException(T($"No connection to the ps3netsrv server {host}:{port}."), ex);
        }
    }

    /// <summary>Content of a folder, or null when it does not exist. Folders that the server adds with an INI file are included.</summary>
    public IReadOnlyList<NetIsoEntry>? List(ReadOnlySpan<byte> folder) => Guard(folder.ToArray(), path =>
    {
        SendPath(OpenFolderCommand, path);
        if (BinaryPrimitives.ReadInt32BigEndian(Receive(4)) != 0) return null;
        stream.Write(Command(ReadFolderCommand));
        long count = BinaryPrimitives.ReadInt64BigEndian(Receive(8));
        if (count is < 0 or > MaxEntries) throw new UserException(T("The ps3netsrv server sent an answer that makes no sense."));
        var list = new List<NetIsoEntry>((int)count);
        byte[] data = new byte[EntrySize];
        for (long i = 0; i < count; i++)
        {
            stream.ReadExactly(data);
            var name = data.AsSpan(17, 512);
            int end = name.IndexOf((byte)0);
            if (end >= 0) name = name[..end];
            if (name.Length == 0 || name.SequenceEqual("."u8) || name.SequenceEqual(".."u8)) continue;
            bool isFolder = data[16] != 0;
            long size = isFolder ? 0 : Math.Max(0, BinaryPrimitives.ReadInt64BigEndian(data));
            list.Add(new NetIsoEntry(ConsoleText.Decode(name), [.. path.AsSpan().TrimEnd((byte)'/'), (byte)'/', .. name], isFolder, size));
        }
        return list;
    });

    public IReadOnlyList<NetIsoEntry>? List(string folder) => List(Encoding.UTF8.GetBytes(folder));

    /// <summary>Size of all files in a folder, 0 when it does not exist.</summary>
    public long SizeOfFolder(ReadOnlySpan<byte> folder) => Guard(folder.ToArray(), path =>
    {
        SendPath(FolderSizeCommand, path);
        return Math.Max(0, BinaryPrimitives.ReadInt64BigEndian(Receive(8)));
    });

    /// <summary>A small file, or null when it does not exist or is too large.</summary>
    public byte[]? ReadFile(ReadOnlySpan<byte> path, int maxSize)
    {
        using var file = OpenFile(path);
        if (file is null || file.Length > maxSize) return null;
        byte[] data = new byte[file.Length];
        file.ReadExactly(data);
        return data;
    }

    /// <summary>
    /// Opens a file for reading, or returns null when it does not exist. The server has one open file per connection, so another call closes this one.
    /// </summary>
    public Stream? OpenFile(ReadOnlySpan<byte> path) => Guard(path.ToArray(), p =>
    {
        SendPath(OpenFileCommand, p);
        long size = BinaryPrimitives.ReadInt64BigEndian(Receive(16));
        return size < 0 ? null : (Stream)new RemoteFile(this, size);
    });

    public void Dispose() => client.Dispose();

    private static byte[] Command(ushort number)
    {
        byte[] command = new byte[CommandSize];
        BinaryPrimitives.WriteUInt16BigEndian(command, number);
        return command;
    }

    private void SendPath(ushort number, byte[] path)
    {
        byte[] command = Command(number);
        BinaryPrimitives.WriteUInt16BigEndian(command.AsSpan(2), checked((ushort)path.Length));
        stream.Write([.. command, .. path]);
    }

    private byte[] Receive(int count)
    {
        byte[] data = new byte[count];
        stream.ReadExactly(data);
        return data;
    }

    private int Read(long offset, Span<byte> buffer)
    {
        byte[] command = Command(ReadFileCommand);
        BinaryPrimitives.WriteInt32BigEndian(command.AsSpan(4), buffer.Length);
        BinaryPrimitives.WriteInt64BigEndian(command.AsSpan(8), offset);
        stream.Write(command);
        int count = BinaryPrimitives.ReadInt32BigEndian(Receive(4));
        if (count < 0 || count > buffer.Length) throw new UserException(T("The ps3netsrv server could not read the file."));
        stream.ReadExactly(buffer[..count]);
        return count;
    }

    private static T Guard<T>(byte[] path, Func<byte[], T> work)
    {
        try { return work(path); }
        catch (Exception ex) when (ex is IOException or SocketException) { throw Lost(ex); }
    }

    private static UserException Lost(Exception error) => new(T("The connection to the ps3netsrv server was lost."), error);

    private sealed class RemoteFile(NetIsoClient server, long length) : ReadOnlyStream
    {
        /// <summary>Small reads are frequent in file tables, so a little more is loaded at once.</summary>
        private const int BlockSize = 1 << 14;
        private readonly byte[] block = new byte[BlockSize];
        private long start;
        private int count;

        public override long Length => length;

        protected override int ReadCore(long position, Span<byte> buffer)
        {
            if (buffer.Length >= BlockSize) return Guard(position, buffer[..Math.Min(buffer.Length, MaxRead)]);
            if (position < start || position >= start + count)
            {
                start = position;
                count = 0;
                count = Guard(position, block.AsSpan(0, (int)Math.Min(BlockSize, length - position)));
            }
            int part = (int)Math.Min(buffer.Length, start + count - position);
            block.AsSpan((int)(position - start), part).CopyTo(buffer);
            return part;
        }

        private int Guard(long position, Span<byte> buffer)
        {
            try
            {
                int read = server.Read(position, buffer);
                return read > 0 ? read : throw new EndOfStreamException();
            }
            catch (Exception ex) when (ex is IOException and not EndOfStreamException or SocketException) { throw Lost(ex); }
        }
    }
}
