using System.IO.Compression;
using System.Text;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Formats;

/// <summary>One part of a decrypted PUP file.</summary>
public sealed record PupPart(int Index, uint Flags, long Offset, long StoredSize, long Size)
{
    public uint Id => Flags >> 20;

    /// <summary>Stored in blocks with a table that is a part of its own.</summary>
    public bool IsBlocked => (Flags & 0x800) != 0;

    public bool IsCompressed => (Flags & 8) != 0;

    /// <summary>A table with the checksums and positions of the blocks of another part.</summary>
    public bool IsTable => (Flags & 1) != 0;

    /// <summary>File name with "/" relative to the output folder.</summary>
    public string Name { get; init; } = "";

    /// <summary>Parts that belong to the signature and hold no file.</summary>
    internal bool IsSpecial => (Flags & 0xF0000000) is 0xE0000000 or 0xF0000000;

    internal int BlockSize => 1 << (int)(((Flags & 0xF000) >> 12) + 12);
}

/// <summary>Result of an extraction.</summary>
public sealed record PupResult(int Written, IReadOnlyList<string> Failed);

/// <summary>
/// System software of PS4 and PS5. Decrypted files (PS4UPDATE1.PUP.dec) are split into their parts and unpacked. The file from the download
/// (PS4UPDATE.PUP) is a container with several encrypted files, which are written as they are.
/// </summary>
public sealed class PupFile : IDisposable
{
    private const uint Ps4Magic = 0x1D3D154F;
    private const uint Ps5Magic = 0xEEF51454;
    private const int HeaderSize = 0x20;
    private const int EntrySize = 0x20;
    private const int HashSize = 32;
    private const string TableFolder = "tables/";
    private const int ContainerSector = 512;
    private const int ContainerEntrySize = 48;
    private readonly FileStream file;

    private PupFile(string path)
    {
        file = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 20);
        try
        {
            string name = Path.GetFileName(path);
            var head = file.ReadUpTo(0, HeaderSize).Bytes;
            if (head.Length < HeaderSize) throw new UserException(T($"{name} is not a PUP file."));
            if (head.StartsWith("SLB2"u8))
            {
                IsContainer = true;
                Parts = ReadContainer(name, (int)Math.Min(64, head.U32Le(12)));
                IsPs5 = Parts.Any(p => p.Name.Contains("PS5", StringComparison.OrdinalIgnoreCase));
                return;
            }
            uint magic = head.U32Le(0);
            if (magic is not (Ps4Magic or Ps5Magic)) throw new UserException(T($"{name} is not a PS4 or PS5 PUP file."));
            IsPs5 = magic == Ps5Magic;
            int count = head.U16Le(0x18);
            var entries = file.ReadUpTo(HeaderSize, count * EntrySize).Bytes;
            if (count == 0 || entries.Length < count * EntrySize) throw Encrypted(name);

            var parts = new List<PupPart>();
            for (int i = 0; i < count; i++)
            {
                var entry = entries.Slice(i * EntrySize, EntrySize);
                var part = new PupPart(i, entry.U32Le(0), (long)entry.U64Le(8), (long)entry.U64Le(16), (long)entry.U64Le(24));
                parts.Add(part);
                if (part.IsSpecial) continue;
                // The table of an encrypted file is random data, so its numbers point anywhere.
                if (part.Offset < 0 || part.StoredSize < 0 || part.Size < 0 || part.Offset > file.Length || part.StoredSize > file.Length - part.Offset) throw Encrypted(name);
            }
            Parts = GiveNames(parts, IsPs5);
            CheckStart(name);
        }
        catch { file.Dispose(); throw; }
    }

    public bool IsPs5 { get; }

    /// <summary>True for the update file as it is downloaded. Its parts are encrypted PUP files.</summary>
    public bool IsContainer { get; }

    /// <summary>All parts with a file, in the order of the PUP file.</summary>
    public IReadOnlyList<PupPart> Parts { get; }

    public static PupFile Open(string path) => new(path);

    /// <summary>Writes the parts into a folder. A part that cannot be read does not stop the others.</summary>
    /// <param name="withTables">Also writes the block tables, which only matter for research.</param>
    public PupResult Extract(string targetFolder, bool withTables, Operation operation)
    {
        var chosen = Parts.Where(p => withTables || !p.Name.StartsWith(TableFolder, StringComparison.Ordinal)).ToList();
        long total = Math.Max(1, chosen.Sum(p => p.Size)), done = 0;
        var failed = new List<string>();
        Folders.Create(targetFolder);
        DiskSpace.Require(targetFolder, total);
        foreach (var part in chosen)
        {
            operation.Log(Titled(part.Name, ListOf([IsContainer ? "" : T($"part {part.Id}"), ByteSize.Format(part.Size), part.IsBlocked ? T("in blocks") : "", part.IsCompressed ? T("compressed") : ""])));
            operation.Report(done, total, T($"Extracting {part.Name}"));
            try
            {
                using var output = new OutputFile(FileNames.CombineInside(targetFolder, part.Name));
                Write(part, output.Stream, operation, done, total);
                output.Commit();
            }
            catch (Exception ex) when (ex is InvalidDataException or EndOfStreamException)
            {
                failed.Add(part.Name);
                operation.Log(T($"{part.Name} could not be unpacked: {UserException.Describe(ex)}"));
            }
            done += part.Size;
        }
        operation.Report(1, 1);
        return new PupResult(chosen.Count - failed.Count, failed);
    }

    public void Dispose() => file.Dispose();

    private void Write(PupPart part, Stream target, Operation operation, long done, long total)
    {
        if (part.IsBlocked && part.IsCompressed) { WriteBlocks(part, target, operation, done, total); return; }
        if (!part.IsCompressed)
        {
            file.Position = part.Offset;
            file.CopyBytesTo(target, part.StoredSize, operation, done, total);
            return;
        }
        ReadPacked(part, zlib =>
        {
            zlib.CopyBytesTo(target, part.Size, operation, done, total);
            if (zlib.ReadByte() >= 0) throw new InvalidDataException();
        });
    }

    /// <summary>Unpacks a part or a table. Its checksum is only compared at the end of the zlib data, so <paramref name="read"/> does not have to read everything.</summary>
    private void ReadPacked(PupPart part, Action<ZLibStream> read)
    {
        using var zlib = new ZLibStream(new PartReader(file, part.Offset, part.StoredSize), CompressionMode.Decompress);
        try
        {
            read(zlib);
            zlib.CopyTo(Stream.Null);
        }
        catch (InvalidDataException ex) { throw new InvalidDataException(T("The compressed block is damaged."), ex); }
    }

    /// <summary>
    /// Every block is stored as it is or as zlib data. The table holds a checksum per block and then position and length per block.
    /// Lengths are filled up to 16 bytes, the lowest four bits tell how many bytes were added.
    /// </summary>
    private void WriteBlocks(PupPart part, Stream target, Operation operation, long done, long total)
    {
        int blockSize = part.BlockSize;
        long count = (part.Size + blockSize - 1) / blockSize;
        var table = Parts.FirstOrDefault(p => p.IsTable && p.Id == part.Index) ?? throw new InvalidDataException(T("The table of its blocks is missing."));
        if (count * (HashSize + 8) > int.MaxValue) throw new InvalidDataException(T("The table of its blocks is too large."));
        byte[] raw = ReadTable(table, (int)(count * (HashSize + 8)));
        var places = raw.AsSpan((int)count * HashSize);

        byte[] plain = new byte[blockSize];
        long position = part.Offset;
        for (long i = 0; i < count; i++)
        {
            int wanted = (int)Math.Min(blockSize, part.Size - (i * blockSize));
            var place = (ReadOnlySpan<byte>)places.Slice((int)i * 8, 8);
            uint offset = place.U32Le(0), size = place.U32Le(4);
            int padded = (int)(size & ~0xFu), used = padded - (int)(size & 0xF);
            // The first block has the offset 0 and starts with the part. Blocks without offset follow the one before.
            if (offset != 0) position = part.Offset + offset;
            if (used == wanted)
            {
                file.ReadAt(position, wanted).CopyTo(plain, 0);
                position += padded;
            }
            else if (size == wanted && !Unpack(position, used, plain.AsSpan(0, wanted)))
            {
                // The last block is stored without filling when packing does not make it smaller.
                file.ReadAt(position, wanted).CopyTo(plain, 0);
                position += size;
            }
            else
            {
                if (size != wanted && !Unpack(position, used, plain.AsSpan(0, wanted))) throw new InvalidDataException(T($"Block {i} is damaged."));
                position += padded;
            }
            target.Write(plain, 0, wanted);
            operation.Report(done + (i * blockSize), total);
        }
    }

    private byte[] ReadTable(PupPart table, int size)
    {
        if ((table.IsCompressed ? table.Size : table.StoredSize) < size) throw new InvalidDataException(T("The table of its blocks is too short."));
        if (!table.IsCompressed) return file.ReadAt(table.Offset, size);
        byte[] data = new byte[size];
        ReadPacked(table, zlib => zlib.ReadExactly(data));
        return data;
    }

    /// <summary>Unpacks a block. False when it is not zlib data of the wanted size. Then it can still be a block that is stored as it is.</summary>
    /// <exception cref="InvalidDataException">The block has this size, but a wrong checksum.</exception>
    private bool Unpack(long position, int length, Span<byte> target)
    {
        if (length <= 2 || length > file.Length - position) return false;
        byte[] packed = file.ReadAt(position, length);
        try { return Fills(new ZLibStream(new MemoryStream(packed), CompressionMode.Decompress), target); }
        catch (InvalidDataException ex)
        {
            // Behind the two bytes of the header is the same data without the check.
            bool isPacked;
            try { isPacked = Fills(new DeflateStream(new MemoryStream(packed, 2, length - 2), CompressionMode.Decompress), target); }
            catch (InvalidDataException) { return false; }
            return isPacked ? throw new InvalidDataException(T("The compressed block is damaged."), ex) : false;
        }

        // The checksum comes behind the last byte, so it takes another try to read.
        static bool Fills(Stream data, Span<byte> target)
        {
            using (data) return data.ReadAtLeast(target, target.Length, throwOnEndOfStream: false) == target.Length && data.ReadByte() < 0;
        }
    }

    /// <summary>
    /// The header of an encrypted PUP file from the update container looks the same, only the data behind it differs.
    /// The first compressed part has to start with a zlib header.
    /// </summary>
    private void CheckStart(string name)
    {
        var part = Parts.FirstOrDefault(p => p is { IsCompressed: true, IsBlocked: false, StoredSize: >= 2 });
        if (part is null) return;
        var start = file.ReadAt(part.Offset, 2).Bytes;
        if ((start[0] & 0x0F) != 8 || start.U16Be(0) % 31 != 0) throw Encrypted(name);
    }

    private static UserException Encrypted(string name) => new(T($"{name} is encrypted or damaged. Only decrypted files can be split. They are created on a console and usually end with .PUP.dec."));

    /// <summary>The container has a list of positions in sectors, sizes in bytes and names.</summary>
    private List<PupPart> ReadContainer(string name, int count)
    {
        var parts = new List<PupPart>();
        for (int i = 0; i < count; i++)
        {
            var entry = file.ReadAt(HeaderSize + (i * ContainerEntrySize), ContainerEntrySize).Bytes;
            long offset = (long)entry.U32Le(0) * ContainerSector, size = entry.U32Le(4);
            if (offset + size > file.Length) throw new UserException(T($"{name} is incomplete or damaged."));
            string part = entry.ZeroTerminated(16, 32, Encoding.ASCII);
            parts.Add(new PupPart(i, 0, offset, size, size) { Name = FileNames.Clean(part, $"part{i + 1}.PUP") });
        }
        return parts.Count > 0 ? parts : throw new UserException(T($"{name} is empty."));
    }

    private static List<PupPart> GiveNames(List<PupPart> parts, bool isPs5)
    {
        var named = new List<PupPart>();
        foreach (var part in parts.Where(p => !p.IsSpecial))
        {
            var owner = part.IsTable && part.Id < parts.Count && parts[(int)part.Id].IsBlocked ? parts[(int)part.Id] : null;
            string name = owner is not null ? $"{TableFolder}{part.Id}_for_{owner.Id}.img"
                : isPs5 ? $"parts/{part.Id}.bin"
                : NameOf(part.Id) ?? $"unknown/{part.Id}.img";
            named.Add(part with { Name = name });
        }
        // Several parts belong to the same device, for example one per hardware revision. They get their number, so none replaces another.
        var several = named.GroupBy(p => p.Name).Where(g => g.Count() > 1).Select(g => g.Key).ToHashSet();
        return [.. named.Select(p => several.Contains(p.Name) ? p with { Name = WithNumber(p.Name, named.Count(o => o.Name == p.Name && o.Id == p.Id) > 1 ? $"{p.Id}_{p.Index}" : $"{p.Id}") } : p)];
    }

    /// <summary>"orbis_swu.self" becomes "orbis_swu_512.self". The device names have no real extension.</summary>
    private static string WithNumber(string name, string number)
    {
        string extension = FileNames.HasExtension(name, ".bin", ".img", ".self", ".xml") ? Path.GetExtension(name) : "";
        return $"{name[..^extension.Length]}_{number}{extension}";
    }

    /// <summary>File names of the PS4 parts. They are those of the program pup_unpacker.</summary>
    private static string? NameOf(uint id) => id switch
    {
        3 => "wlan_firmware.bin",
        5 => "secure_modules.bin",
        6 => "system_fs_image.img",
        8 => "eap_fs_image.img",
        9 => "recovery_fs_image.img",
        11 => "preinst_fs_image.img",
        12 => "system_ex_fs_image.img",
        34 => "torus2_firmware.bin",
        257 => "eula.xml",
        512 or 514 => "orbis_swu.self",
        3337 => "cp_firmware.bin",
        1 or 13 or 32 or 36 or 40 or 42 or 44 or 46 => "dev/sflash0s0x32b",
        2 or 14 or 33 or 37 or 43 => "dev/sflash0s0x33",
        48 => "dev/sflash0s0x38",
        4 or 35 or 38 or 39 or 45 => "dev/sflash0s1.cryptx2b",
        10 => "dev/sflash0s1.cryptx40",
        7 => "dev/da0x2",
        >= 16 and <= 22 => "dev/sbram0",
        3328 or 3335 or 3336 => "dev/sc_fw_update0",
        3329 => "dev/cd0",
        3330 => "dev/da0",
        15 or 782 or 783 => "test",
        769 or 770 => "update",
        _ => null,
    };

    /// <summary>A part of the file for the decompression, so it cannot read behind its end.</summary>
    private sealed class PartReader(Stream source, long start, long length) : Stream
    {
        private long position;

        public override bool CanRead => true;
        public override bool CanSeek => false;
        public override bool CanWrite => false;
        public override long Length => length;
        public override long Position { get => position; set => throw new NotSupportedException(); }

        public override int Read(Span<byte> buffer)
        {
            int count = (int)Math.Min(buffer.Length, length - position);
            if (count <= 0) return 0;
            source.Position = start + position;
            int read = source.Read(buffer[..count]);
            position += read;
            return read;
        }

        public override int Read(byte[] buffer, int offset, int count) => Read(buffer.AsSpan(offset, count));
        public override void Flush() { }
        public override long Seek(long offset, SeekOrigin origin) => throw new NotSupportedException();
        public override void SetLength(long value) => throw new NotSupportedException();
        public override void Write(byte[] buffer, int offset, int count) => throw new NotSupportedException();
    }
}
