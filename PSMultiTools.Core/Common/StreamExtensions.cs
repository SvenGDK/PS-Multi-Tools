using System.Buffers;
using System.Buffers.Binary;

namespace PSMultiTools.Core.Common;

/// <summary>Reading and copying helpers for binary formats.</summary>
public static class StreamExtensions
{
    private const int CopyBuffer = 1 << 20;

    extension(Stream stream)
    {
        /// <summary>Reads exactly <paramref name="count"/> bytes at a position. Fails with a clear error at the end of the file.</summary>
        public byte[] ReadAt(long offset, int count)
        {
            ArgumentOutOfRangeException.ThrowIfNegative(count);
            if (offset < 0 || offset + count > stream.Length) throw new EndOfStreamException();
            byte[] data = new byte[count];
            stream.Position = offset;
            stream.ReadExactly(data);
            return data;
        }

        /// <summary>Reads as many bytes as available, up to <paramref name="count"/>.</summary>
        public byte[] ReadUpTo(long offset, int count)
        {
            if (offset < 0 || offset >= stream.Length) return [];
            return stream.ReadAt(offset, (int)Math.Min(count, stream.Length - offset));
        }

        /// <summary>Copies a number of bytes from the current position and reports each block.</summary>
        public void CopyBytesTo(Stream target, long count, Operation operation, long doneBefore = 0, long total = 0, string? status = null)
        {
            if (total <= 0) total = count;
            byte[] buffer = ArrayPool<byte>.Shared.Rent(CopyBuffer);
            try
            {
                if (status is not null) operation.Report(doneBefore, total, status);
                for (long done = 0; done < count;)
                {
                    int read = stream.Read(buffer, 0, (int)Math.Min(CopyBuffer, count - done));
                    if (read == 0) throw new EndOfStreamException();
                    target.Write(buffer, 0, read);
                    done += read;
                    operation.Report(doneBefore + done, total);
                }
            }
            finally { ArrayPool<byte>.Shared.Return(buffer); }
        }

        public void WriteZeros(long count)
        {
            byte[] zeros = new byte[Math.Min(count, 1 << 16)];
            for (; count > 0; count -= zeros.Length) stream.Write(zeros, 0, (int)Math.Min(count, zeros.Length));
        }
    }

    extension(ReadOnlySpan<byte> data)
    {
        public ushort U16Le(int offset) => BinaryPrimitives.ReadUInt16LittleEndian(data[offset..]);
        public uint U32Le(int offset) => BinaryPrimitives.ReadUInt32LittleEndian(data[offset..]);
        public ulong U64Le(int offset) => BinaryPrimitives.ReadUInt64LittleEndian(data[offset..]);
        public ushort U16Be(int offset) => BinaryPrimitives.ReadUInt16BigEndian(data[offset..]);
        public uint U32Be(int offset) => BinaryPrimitives.ReadUInt32BigEndian(data[offset..]);
        public ulong U64Be(int offset) => BinaryPrimitives.ReadUInt64BigEndian(data[offset..]);

        /// <summary>Text up to the first zero byte.</summary>
        public string ZeroTerminated(int offset, int maxLength, System.Text.Encoding? encoding = null)
        {
            if (offset >= data.Length) return "";
            var part = data.Slice(offset, Math.Min(maxLength, data.Length - offset));
            int end = part.IndexOf((byte)0);
            return (encoding ?? System.Text.Encoding.UTF8).GetString(end < 0 ? part : part[..end]);
        }
    }

    extension(byte[] data)
    {
        /// <summary>The array as read-only span, for the reading helpers above.</summary>
        public ReadOnlySpan<byte> Bytes => data;
    }
}
