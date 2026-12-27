using System.Buffers;
using System.Buffers.Binary;
using System.IO.Compression;
using System.Numerics;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using LibOrbisPkg.Util;
using Microsoft.Win32.SafeHandles;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Packages;

/// <summary>A part of a file for the image classes of LibOrbisPkg. Can be used from several threads.</summary>
internal sealed class FileRangeReader(SafeFileHandle file, long start, long length) : IMemoryReader
{
    public void Read(long pos, byte[] buf, int offset, int count)
    {
        if (pos < 0 || pos >= length) throw new EndOfStreamException();
        var target = buf.AsSpan(offset, count);
        // LibOrbisPkg reads in whole blocks and may ask for more than the image has.
        if (count > length - pos)
        {
            target[(int)(length - pos)..].Clear();
            target = target[..(int)(length - pos)];
        }
        for (long position = start + pos; target.Length > 0;)
        {
            int read = RandomAccess.Read(file, target, position);
            if (read == 0) throw new EndOfStreamException();
            position += read;
            target = target[read..];
        }
    }

    public void Dispose() { }
}

/// <summary>
/// The outer image of a package without its encryption (AES-XTS, sectors of 4 KB). LibOrbisPkg has the same reader, but it handles every
/// 16 bytes on their own, which takes too long for packages of many GB. The first block with the header is not encrypted.
/// </summary>
internal sealed class XtsImageReader(IMemoryReader source, byte[] dataKey, byte[] tweakKey, uint firstEncryptedSector) : IMemoryReader
{
    private const int SectorSize = 0x1000;
    private const int ModePosition = 0x1C;
    private const byte EncryptedFlag = 4;

    public void Read(long pos, byte[] buf, int offset, int count)
    {
        long sector = pos / SectorSize;
        int skip = (int)(pos % SectorSize), size = (skip + count + SectorSize - 1) / SectorSize * SectorSize;
        byte[] data = ArrayPool<byte>.Shared.Rent(size), tweaks = ArrayPool<byte>.Shared.Rent(size);
        try
        {
            source.Read(sector * SectorSize, data, 0, size);
            Decrypt(data.AsSpan(0, size), tweaks.AsSpan(0, size), sector);
            // The image is readable from here on, so the flag in the header has to say that.
            if (sector == 0) data[ModePosition] &= unchecked((byte)~EncryptedFlag);
            data.AsSpan(skip, count).CopyTo(buf.AsSpan(offset));
        }
        finally
        {
            ArrayPool<byte>.Shared.Return(data);
            ArrayPool<byte>.Shared.Return(tweaks);
        }
    }

    public void Dispose() { }

    private void Decrypt(Span<byte> data, Span<byte> tweaks, long sector)
    {
        if (sector < firstEncryptedSector)
        {
            int plain = (int)Math.Min(data.Length, (firstEncryptedSector - sector) * SectorSize);
            data = data[plain..];
            tweaks = tweaks[plain..];
            sector = firstEncryptedSector;
        }
        if (data.Length == 0) return;

        using var tweakAes = Aes.Create();
        using var dataAes = Aes.Create();
        tweakAes.Key = tweakKey;
        dataAes.Key = dataKey;
        int sectors = data.Length / SectorSize;
        byte[] numbers = new byte[sectors * 16];
        for (int i = 0; i < sectors; i++) BinaryPrimitives.WriteInt64LittleEndian(numbers.AsSpan(i * 16), sector + i);
        tweakAes.EncryptEcb(numbers, numbers, PaddingMode.None);
        var values = MemoryMarshal.Cast<byte, UInt128>(tweaks);
        for (int i = 0, next = 0; i < sectors; i++)
        {
            var tweak = BinaryPrimitives.ReadUInt128LittleEndian(numbers.AsSpan(i * 16));
            for (int block = 0; block < SectorSize / 16; block++)
            {
                values[next++] = BitConverter.IsLittleEndian ? tweak : BinaryPrimitives.ReverseEndianness(tweak);
                tweak = (tweak << 1) ^ ((tweak >> 127) * 0x87);
            }
        }
        Xor(data, tweaks);
        dataAes.DecryptEcb(data, data, PaddingMode.None);
        Xor(data, tweaks);
    }

    private static void Xor(Span<byte> data, ReadOnlySpan<byte> key)
    {
        var left = MemoryMarshal.Cast<byte, Vector<byte>>(data);
        var right = MemoryMarshal.Cast<byte, Vector<byte>>(key);
        for (int i = 0; i < left.Length; i++) left[i] ^= right[i];
        for (int i = left.Length * Vector<byte>.Count; i < data.Length; i++) data[i] ^= key[i];
    }
}

/// <summary>
/// The inner image of a package. It is stored in blocks of 64 KB, each as it is, as zlib data or left out when it is empty (PFSC).
/// The reader of LibOrbisPkg calls the decompression once per block, which returns only a part of large blocks on current .NET versions.
/// </summary>
internal sealed class PfscImageReader : IMemoryReader
{
    private const uint Magic = 0x43534650;
    private const int HeaderSize = 0x30;
    private readonly IMemoryReader source;
    private readonly long[] offsets;

    public PfscImageReader(IMemoryReader source, long storedSize)
    {
        this.source = source;
        byte[] raw = new byte[HeaderSize];
        source.Read(0, raw, 0, raw.Length);
        var head = raw.Bytes;
        BlockSize = (int)head.U32Le(0x0C);
        Length = (long)head.U64Le(0x28);
        long table = (long)head.U64Le(0x18);
        if (head.U32Le(0) != Magic || BlockSize is < 0x1000 or > 1 << 24 || Length <= 0 || table < HeaderSize || table > storedSize) throw Damaged();
        long count = (Length + BlockSize - 1) / BlockSize;
        if (count > 1 << 27 || table + ((count + 1) * 8) > storedSize) throw Damaged();

        byte[] entries = new byte[(count + 1) * 8];
        source.Read(table, entries, 0, entries.Length);
        offsets = new long[count + 1];
        for (int i = 0; i < offsets.Length; i++)
        {
            offsets[i] = (long)entries.Bytes.U64Le(i * 8);
            if (offsets[i] < 0 || (i > 0 && offsets[i] < offsets[i - 1])) throw Damaged();
        }
    }

    public int BlockSize { get; }

    /// <summary>Size of the image without compression.</summary>
    public long Length { get; }

    public void Read(long pos, byte[] buf, int offset, int count)
    {
        if (pos < 0 || pos >= Length) throw new EndOfStreamException();
        while (count > 0)
        {
            int index = (int)(pos / BlockSize), skip = (int)(pos % BlockSize), part = Math.Min(count, BlockSize - skip);
            if (index >= offsets.Length - 1) { buf.AsSpan(offset, count).Clear(); return; }
            if (part == BlockSize) ReadBlock(index, buf.AsSpan(offset, part));
            else
            {
                byte[] block = ArrayPool<byte>.Shared.Rent(BlockSize);
                try
                {
                    ReadBlock(index, block.AsSpan(0, BlockSize));
                    block.AsSpan(skip, part).CopyTo(buf.AsSpan(offset));
                }
                finally { ArrayPool<byte>.Shared.Return(block); }
            }
            pos += part;
            offset += part;
            count -= part;
        }
    }

    public void Dispose() { }

    private void ReadBlock(int index, Span<byte> target)
    {
        long size = offsets[index + 1] - offsets[index];
        // Blocks with more bytes than the block size are marked as empty this way.
        if (size > BlockSize) { target.Clear(); return; }
        byte[] stored = ArrayPool<byte>.Shared.Rent(BlockSize);
        try
        {
            source.Read(offsets[index], stored, 0, (int)size);
            if (size == BlockSize) { stored.AsSpan(0, BlockSize).CopyTo(target); return; }
            // Two bytes zlib header. The checksum behind the data is not written by all package tools, so it is not used.
            using var inflater = new DeflateStream(new MemoryStream(stored, 2, (int)Math.Max(0, size - 2)), CompressionMode.Decompress);
            int read = inflater.ReadAtLeast(target, target.Length, throwOnEndOfStream: false);
            if (read < target.Length && index < offsets.Length - 2) throw new InvalidDataException();
            target[read..].Clear();
        }
        catch (InvalidDataException ex) { throw new UserException(T("The package is damaged: a block of the image cannot be unpacked."), ex); }
        finally { ArrayPool<byte>.Shared.Return(stored); }
    }

    private static UserException Damaged() => new(T("The package is damaged: the image with the files has an unknown format."));
}
