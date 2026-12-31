using System.Buffers.Binary;
using System.Runtime.InteropServices;
using System.Runtime.Intrinsics;
using System.Security.Cryptography;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Discs;

namespace PSMultiTools.Core.Ps3;

/// <summary>
/// Decrypts disc images with the key of the disc. The first sector lists the regions that are not encrypted. All sectors between them are encrypted one by one
/// with AES-CBC, and the number of the sector is the start value.
/// </summary>
public static class Ps3IsoDecryption
{
    private const int SectorSize = Ps3Iso.SectorSize;

    /// <summary>A thread decrypts one piece. Several of them are read and written together.</summary>
    private const int PieceSize = 1 << 20, PiecesAtOnce = 8;

    /// <summary>Suggested name for the result: "Game.iso" becomes "Game_decrypted.iso".</summary>
    public static string SuggestName(string iso) => Path.GetFileNameWithoutExtension(iso) + "_decrypted.iso";

    /// <summary>Stops when an image does not have to or cannot be decrypted.</summary>
    /// <returns>Title ID of the game, or "".</returns>
    public static string Check(string iso)
    {
        if (SplitFiles.IsPart(iso)) throw new UserException(T("The image is split. Join its parts first."));
        using var image = Ps3Iso.Open(iso);
        if (!image.IsPs3) throw new UserException(T($"{Path.GetFileName(iso)} is not a PS3 disc image. It has no folder PS3_GAME."));
        if (image.IsEncrypted == false) throw new UserException(T($"{Path.GetFileName(iso)} is already decrypted."));
        if (!image.IsComplete) throw new UserException(T($"{Path.GetFileName(iso)} is incomplete: {ByteSize.Format(image.Data.Length)} of {ByteSize.Format(image.ExpectedSize)}."));
        return image.ReadSfo()?.Text("TITLE_ID") ?? "";
    }

    /// <param name="iso">The encrypted image.</param>
    /// <param name="key">32 hex characters.</param>
    /// <param name="target">The new image. An existing file is replaced when everything worked.</param>
    /// <param name="operation">Progress and cancellation.</param>
    public static async Task DecryptAsync(string iso, string key, string target, Operation operation)
    {
        Check(iso);
        string name = Path.GetFileName(iso);
        byte[] discKey = Convert.FromHexString(key);
        using var source = new FileStream(iso, FileMode.Open, FileAccess.Read, FileShare.Read, 1, FileOptions.SequentialScan);
        var regions = PlainRegions.Read(source);
        // A wrong key gives a file without any error, so it is tried before the image is written.
        using (var image = Ps3Iso.Open(name, new DecryptedStream(source, discKey, regions)))
            if (image.IsEncrypted == true) throw new UserException(T("The key does not belong to this image. The game files are still not readable after decrypting them."));

        using var output = new OutputFile(target, source.Length);
        operation.Report(0, source.Length, T($"Decrypting {name}"));
        await DecryptAllAsync(source, output.Stream, discKey, regions, operation).ConfigureAwait(false);
        // The new image can take the place of the old one.
        await source.DisposeAsync().ConfigureAwait(false);
        output.Commit();
    }

    /// <summary>Reads, decrypts and writes at the same time, each of them another part of the image.</summary>
    private static async Task DecryptAllAsync(FileStream source, FileStream target, byte[] key, PlainRegions regions, Operation operation)
    {
        long size = source.Length, done = 0;
        var parts = Enumerable.Range(0, 3).Select(_ => (Data: new byte[PieceSize * PiecesAtOnce], Result: new byte[PieceSize * PiecesAtOnce])).ToArray();
        source.Position = 0;
        ValueTask<int> Read(byte[] data) => source.ReadAtLeastAsync(data, data.Length, throwOnEndOfStream: false, operation.Token);
        Task<int> reading = Read(parts[0].Data).AsTask();
        Task writing = Task.CompletedTask;
        try
        {
            for (int i = 0; ; i++)
            {
                var (data, result) = parts[i % parts.Length];
                int count = await reading.ConfigureAwait(false);
                if (count == 0) break;
                reading = Read(parts[(i + 1) % parts.Length].Data).AsTask();
                long first = done / SectorSize;
                Parallel.For(0, (count + PieceSize - 1) / PieceSize, new ParallelOptions { CancellationToken = operation.Token }, () => new SectorDecrypter(key, regions), (piece, _, decrypter) =>
                {
                    int start = piece * PieceSize, length = Math.Min(PieceSize, count - start);
                    decrypter.Process(first + (start / SectorSize), data.AsSpan(start, length), result.AsSpan(start, length));
                    return decrypter;
                }, decrypter => decrypter.Dispose());
                await writing.ConfigureAwait(false);
                writing = target.WriteAsync(result, 0, count, operation.Token);
                operation.Report(done += count, size);
            }
            await writing.ConfigureAwait(false);
        }
        finally
        {
            // After an error the files stay open until nobody uses them anymore.
            await Task.WhenAll(reading, writing).ConfigureAwait(ConfigureAwaitOptions.SuppressThrowing);
        }
        if (done != size) throw new EndOfStreamException();
    }

    /// <summary>The regions of a disc that are not encrypted: the file system, the files that are the same on all discs and the update.</summary>
    private sealed class PlainRegions
    {
        private const int MaxRegions = (SectorSize - 8) / 8;
        private readonly (long First, long Last)[] regions;

        private PlainRegions((long First, long Last)[] regions) => this.regions = regions;

        public static PlainRegions Read(Stream source)
        {
            var head = source.ReadAt(0, SectorSize).Bytes;
            uint count = head.U32Be(0);
            var regions = new (long First, long Last)[count is > 0 and <= MaxRegions ? count : throw Damaged()];
            for (int i = 0; i < regions.Length; i++)
            {
                regions[i] = (head.U32Be(8 + (8 * i)), head.U32Be(12 + (8 * i)));
                if (regions[i].Last < regions[i].First || (i > 0 && regions[i].First <= regions[i - 1].Last)) throw Damaged();
            }
            return new PlainRegions(regions);
        }

        /// <summary>The number of sectors from this one on that are all plain or all encrypted, at most <paramref name="most"/>.</summary>
        public (int Count, bool IsPlain) RunFrom(long sector, int most)
        {
            for (int i = 0; i < regions.Length; i++)
            {
                var (first, last) = regions[i];
                if (sector > last) continue;
                if (sector >= first) return ((int)Math.Min(most, last - sector + 1), true);
                // Only the space between two plain regions is encrypted.
                return ((int)Math.Min(most, first - sector), i == 0);
            }
            return (most, true);
        }

        private static UserException Damaged() => new(T("The image has no list of encrypted regions. It is not a complete copy of a PS3 disc."));
    }

    /// <summary>Decrypts complete sectors on one thread.</summary>
    private sealed class SectorDecrypter : IDisposable
    {
        private readonly Aes aes = Aes.Create();
        private readonly PlainRegions regions;

        public SectorDecrypter(byte[] key, PlainRegions regions) => (aes.Key, this.regions) = (key, regions);

        /// <summary>Only the end of the image can be shorter than a sector. It stays as it is.</summary>
        public void Process(long firstSector, ReadOnlySpan<byte> source, Span<byte> target)
        {
            int sectors = source.Length / SectorSize;
            for (int done = 0; done < sectors;)
            {
                var (count, isPlain) = regions.RunFrom(firstSector + done, sectors - done);
                var range = (done * SectorSize)..((done + count) * SectorSize);
                if (isPlain) source[range].CopyTo(target[range]);
                else Decrypt(firstSector + done, source[range], target[range]);
                done += count;
            }
            source[(sectors * SectorSize)..].CopyTo(target[(sectors * SectorSize)..]);
        }

        public void Dispose() => aes.Dispose();

        /// <summary>Decrypts all blocks at once and then combines each with the encrypted one before it. This is CBC, but without a new start of the cipher for every sector.</summary>
        private void Decrypt(long firstSector, ReadOnlySpan<byte> source, Span<byte> target)
        {
            aes.DecryptEcb(source, target, PaddingMode.None);
            for (int start = 0; start < source.Length; start += SectorSize, firstSector++)
            {
                var stored = source.Slice(start, SectorSize);
                var plain = target.Slice(start, SectorSize);
                // Sectors that contain only zeros were never written, so they are not encrypted.
                if (stored.IndexOfAnyExcept((byte)0) < 0) { plain.Clear(); continue; }
                var blocks = MemoryMarshal.Cast<byte, Vector128<byte>>(plain);
                var before = MemoryMarshal.Cast<byte, Vector128<byte>>(stored);
                for (int i = 1; i < blocks.Length; i++) blocks[i] ^= before[i - 1];
                // The start value has the number of the sector in its last four bytes.
                var end = plain.Slice(12, 4);
                BinaryPrimitives.WriteUInt32BigEndian(end, BinaryPrimitives.ReadUInt32BigEndian(end) ^ (uint)firstSector);
            }
        }
    }

    /// <summary>An encrypted image that is decrypted while it is read. The image itself stays open.</summary>
    private sealed class DecryptedStream(Stream source, byte[] key, PlainRegions regions) : ReadOnlyStream
    {
        private const int MostAtOnce = 1 << 16;
        private readonly SectorDecrypter decrypter = new(key, regions);

        public override long Length { get; } = source.Length;

        protected override int ReadCore(long position, Span<byte> buffer)
        {
            var (sector, inside) = Math.DivRem(position, SectorSize);
            byte[] stored = source.ReadUpTo(sector * SectorSize, (int)Math.Min(MostAtOnce, (inside + buffer.Length + SectorSize - 1) / SectorSize * SectorSize)), plain = new byte[stored.Length];
            decrypter.Process(sector, stored, plain);
            int count = (int)Math.Min(buffer.Length, plain.Length - inside);
            plain.AsSpan((int)inside, count).CopyTo(buffer);
            return count;
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing) decrypter.Dispose();
            base.Dispose(disposing);
        }
    }
}
