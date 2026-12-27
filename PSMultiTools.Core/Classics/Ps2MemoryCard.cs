using System.Numerics;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Classics;

/// <summary>
/// An 8 MB memory card for the PS2 emulator. It needs the complete content of the chip: 16384 pages with 512 bytes of data and 16 bytes with checksums.
/// </summary>
public static class Ps2MemoryCard
{
    private const int PageSize = 512, SpareSize = 16, Pages = 16384, ChunkSize = 128;

    /// <summary>Size of a card with checksums. Files *.ps2 and *.vm2 have it.</summary>
    public const int FullSize = Pages * (PageSize + SpareSize);

    /// <summary>Size of a card without checksums. Some *.bin files have it.</summary>
    public const int DataSize = Pages * PageSize;

    /// <summary>Reads a memory card file and adds the checksums when they are missing.</summary>
    public static byte[] Load(string path)
    {
        var file = new FileInfo(path);
        if (!file.Exists) throw new FileNotFoundException(null, path);
        if (file.Size is not (FullSize or DataSize))
            throw new UserException(T($"{file.Name} is not an 8 MB memory card. The file has {ByteSize.Format(file.Size)}. It needs {FullSize} bytes (with checksums) or {DataSize} bytes (without)."));
        byte[] card = File.ReadAllBytes(path);
        if (!card.AsSpan().StartsWith("Sony PS2 Memory Card Format "u8)) throw new UserException(T($"{file.Name} is not a formatted PS2 memory card."));
        return card.Length == FullSize ? card : AddChecksums(card);
    }

    /// <summary>Adds 16 bytes to each page of 512 bytes: three for every 128 bytes, then four zeros.</summary>
    public static byte[] AddChecksums(ReadOnlySpan<byte> data)
    {
        int pages = data.Length / PageSize;
        byte[] card = new byte[pages * (PageSize + SpareSize)];
        for (int i = 0; i < pages; i++)
        {
            var page = data.Slice(i * PageSize, PageSize);
            var target = card.AsSpan(i * (PageSize + SpareSize), PageSize + SpareSize);
            page.CopyTo(target);
            for (int c = 0; c < PageSize / ChunkSize; c++) WriteChecksum(page.Slice(c * ChunkSize, ChunkSize), target.Slice(PageSize + (c * 3), 3));
        }
        return card;
    }

    /// <summary>Hamming code of 128 bytes: parity of the bit columns, then parity of the byte positions, once inverted.</summary>
    private static void WriteChecksum(ReadOnlySpan<byte> chunk, Span<byte> target)
    {
        ReadOnlySpan<byte> columns = [0x55, 0x33, 0x0F, 0x00, 0xAA, 0xCC, 0xF0];
        int all = 0, lines = 0, inverted = 0;
        for (int i = 0; i < chunk.Length; i++)
        {
            all ^= chunk[i];
            if ((BitOperations.PopCount(chunk[i]) & 1) == 0) continue;
            lines ^= i;
            inverted ^= ~i;
        }
        int column = 0x77;
        for (int i = 0; i < columns.Length; i++) column ^= (BitOperations.PopCount((uint)(all & columns[i])) & 1) << i;
        (target[0], target[1], target[2]) = ((byte)column, (byte)((0x7F ^ inverted) & 0x7F), (byte)(0x7F ^ lines));
    }
}
