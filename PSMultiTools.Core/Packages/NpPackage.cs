using System.Buffers;
using System.Buffers.Binary;
using System.Numerics;
using System.Security.Cryptography;
using System.Text;
using Microsoft.Win32.SafeHandles;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Formats;

namespace PSMultiTools.Core.Packages;

public enum NpPlatform
{
    Ps3,
    Psp,
    Vita,
    Unknown,
}

/// <summary>A file or folder of a package.</summary>
public sealed record NpEntry(string Name, long Size, bool IsFolder)
{
    /// <summary>Position relative to the start of the data area.</summary>
    internal long Offset { get; init; }

    /// <summary>True for files that use the PSP key.</summary>
    internal bool IsPspData { get; init; }

    /// <summary>1 = NPDRM file, 3 = plain file, 4 = folder, others for special files.</summary>
    public byte Kind { get; init; }
}

/// <summary>A value of the metadata table in the header.</summary>
public sealed record NpMetadata(uint Id, byte[] Data);

/// <summary>
/// PKG of PS3, PSP and PS Vita. The header is read for all packages, the files only for packages of PS3 and PSP.
/// All methods can be used from several threads.
/// </summary>
public sealed class NpPackage : IDisposable
{
    private const uint Magic = 0x7F504B47;
    private const uint ExtendedMagic = 0x7F657874;
    private const int ItemSize = 32;
    private const int MaxNames = 64 << 20;
    private const int CryptBlock = 1 << 18;
    private readonly SafeFileHandle file;
    private readonly UInt128 counter;
    private readonly byte[] digest;
    private readonly long dataOffset;
    private readonly Dictionary<string, NpEntry> byName = new(StringComparer.OrdinalIgnoreCase);

    private NpPackage(string path)
    {
        FilePath = path;
        file = File.OpenHandle(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete, FileOptions.RandomAccess);
        try
        {
            Size = RandomAccess.GetLength(file);
            var head = Read(0, (int)Math.Min(0x100, Size)).Bytes;
            if (head.Length < 0x80 || head.U32Be(0) != Magic) throw new UserException(T($"{Path.GetFileName(path)} is not a PS3, PSP or PS Vita package."));

            IsDebug = (head.U16Be(4) & 0x8000) == 0;
            ushort type = head.U16Be(6);
            long items = head.U32Be(0x14);
            ExpectedSize = Position(head.U64Be(0x18));
            dataOffset = Position(head.U64Be(0x20));
            DataSize = Position(head.U64Be(0x28));
            ContentId = head.ZeroTerminated(0x30, 0x30, Encoding.ASCII);
            digest = head.Slice(0x60, 16).ToArray();
            counter = BinaryPrimitives.ReadUInt128BigEndian(head[0x70..]);
            Metadata = ReadMetadata(head.U32Be(8), head.U32Be(12));
            DrmType = Value(1);
            ContentType = Value(2);
            PackageFlags = Value(3);

            // Packages of type 2 name their key in the extended header. Key 1 is the PSP key, the others belong to the PS Vita.
            uint key = type == 2 && head.Length >= 0xE8 && head.U32Be(0xC0) == ExtendedMagic ? head.U32Be(0xE4) & 7 : 1;
            Platform = type switch
            {
                1 => NpPlatform.Ps3,
                2 when ContentType is >= 0x15 and <= 0x1F || key != 1 => NpPlatform.Vita,
                2 => NpPlatform.Psp,
                _ => NpPlatform.Unknown,
            };
            FilesProblem = Platform == NpPlatform.Vita ? T("The files of a PS Vita package cannot be read without its license.")
                : Platform == NpPlatform.Unknown ? T($"The package type {type} is unknown.")
                : null;
            if (FilesProblem is null) ReadItems(items);
        }
        catch
        {
            file.Dispose();
            throw;
        }
    }

    public string FilePath { get; }

    /// <summary>For example EP0001-NPEB00001_00-0000000000000000.</summary>
    public string ContentId { get; }

    public string TitleId => TitleIdOf(ContentId);

    public NpPlatform Platform { get; }

    public uint ContentType { get; }

    public uint DrmType { get; }

    public uint PackageFlags { get; }

    /// <summary>True for packages that were not finalized, which includes most homebrew.</summary>
    public bool IsDebug { get; }

    /// <summary>Size of the file.</summary>
    public long Size { get; }

    /// <summary>Size the header states. A smaller file is incomplete.</summary>
    public long ExpectedSize { get; }

    public bool IsComplete => Size >= ExpectedSize;

    public long DataSize { get; }

    public IReadOnlyList<NpMetadata> Metadata { get; }

    public IReadOnlyList<NpEntry> Entries { get; private set; } = [];

    /// <summary>Says why the files cannot be read, or null when they can.</summary>
    public string? FilesProblem { get; private set; }

    /// <summary>The package changes an installed game: an update.</summary>
    public bool IsUpdate => (PackageFlags & 0x10) != 0;

    /// <summary>Lowest system version from the header as "4.60", or "".</summary>
    public string SystemVersion
    {
        get
        {
            if (Data(0x0E) is { Length: >= 16 } vita && vita[12] != 0) return Version(vita[12], vita[13]);
            return Data(0x08) is { Length: >= 4 } ps3 && ps3[1] != 0 ? Version(ps3[1], ps3[2]) : "";
        }
    }

    public static NpPackage Open(string path) => new(path);

    /// <summary>Title ID inside of a content ID: "NPEB00001" in "EP0001-NPEB00001_00-...".</summary>
    public static string TitleIdOf(string contentId)
    {
        int end = contentId.IndexOf('_');
        if (end < 0) return "";
        int start = contentId.LastIndexOf('-', end) + 1;
        return end - start is >= 7 and <= 10 ? contentId[start..end] : "";
    }

    /// <summary>The PARAM.SFO of the package, or null when there is none or it cannot be read.</summary>
    public SfoFile? ReadSfo()
    {
        // PS Vita packages keep a readable copy outside of the encrypted area.
        if (Data(0x0E) is { Length: >= 8 } info)
        {
            long offset = info.Bytes.U32Be(0), size = info.Bytes.U32Be(4);
            if (size is > 0 and < 1 << 20 && offset + size <= Size && SfoFile.TryParse(Read(offset, (int)size)) is { } sfo) return sfo;
        }
        return ReadFile("PARAM.SFO") is { } data ? SfoFile.TryParse(data) : null;
    }

    public NpEntry? Find(string name) => byName.GetValueOrDefault(name.Replace('\\', '/'));

    /// <summary>A file of the package, or null when it is missing or larger than <paramref name="maxSize"/>.</summary>
    public byte[]? ReadFile(string name, int maxSize = 16 << 20)
    {
        if (Find(name) is not { IsFolder: false } entry || entry.Size > maxSize) return null;
        byte[] data = new byte[entry.Size];
        using var stream = OpenEntry(entry);
        stream.ReadExactly(data);
        return data;
    }

    /// <summary>A file of the package as a stream, or null when it is missing.</summary>
    public Stream? OpenFile(string name) => Find(name) is { IsFolder: false } entry ? OpenEntry(entry) : null;

    /// <summary>Writes the files into a folder. Existing files are replaced.</summary>
    /// <param name="filter">Chooses the entries, null for all.</param>
    public void Extract(string targetFolder, Operation operation, Func<NpEntry, bool>? filter = null)
    {
        if (FilesProblem is { } problem) throw new UserException(problem);
        var chosen = filter is null ? Entries : [.. Entries.Where(filter)];
        long total = chosen.Sum(e => e.Size), done = 0;
        Folders.Create(targetFolder);
        DiskSpace.Require(targetFolder, total);
        foreach (var entry in chosen)
        {
            operation.ThrowIfCancelled();
            string path = FileNames.CombineInside(targetFolder, entry.Name);
            if (entry.IsFolder) { Folders.Create(path); continue; }
            using var source = OpenEntry(entry);
            using var output = new OutputFile(path);
            source.CopyBytesTo(output.Stream, entry.Size, operation, done, Math.Max(1, total), T($"Extracting {entry.Name}"));
            output.Commit();
            done += entry.Size;
        }
        operation.Report(1, 1);
    }

    /// <summary>Compares the SHA-1 at the end of the file with its content. Null when the package has none.</summary>
    public bool? Verify(Operation operation)
    {
        const int trailer = 0x20;
        if (Size < 0x100) return null;
        byte[] expected = Read(Size - trailer, trailer);
        if (expected.AsSpan(0, 20).IndexOfAnyExcept((byte)0) < 0 || expected.AsSpan(20).IndexOfAnyExcept((byte)0) >= 0) return null;

        using var sha1 = IncrementalHash.CreateHash(HashAlgorithmName.SHA1);
        byte[] buffer = new byte[1 << 20];
        long end = Size - trailer;
        operation.Report(0, end, T("Checking the package"));
        for (long position = 0; position < end;)
        {
            int count = (int)Math.Min(buffer.Length, end - position);
            ReadExactly(buffer.AsSpan(0, count), position);
            sha1.AppendData(buffer, 0, count);
            operation.Report(position += count, end);
        }
        return sha1.GetHashAndReset().AsSpan().SequenceEqual(expected.AsSpan(0, 20));
    }

    public void Dispose() => file.Dispose();

    /// <summary>A value of the metadata table, or null.</summary>
    public byte[]? Data(uint id) => Metadata.FirstOrDefault(m => m.Id == id)?.Data;

    private static ReadOnlySpan<byte> Ps3Key => [0x2E, 0x7B, 0x71, 0xD7, 0xC9, 0xC9, 0xA1, 0x4E, 0xA3, 0x22, 0x1F, 0x18, 0x88, 0x28, 0xB8, 0xF8];

    private static ReadOnlySpan<byte> PspKey => [0x07, 0xF2, 0xC6, 0x82, 0x90, 0xB5, 0x0D, 0x2C, 0x33, 0x81, 0x8D, 0x70, 0x9B, 0x60, 0xE6, 0x2B];

    private static string Version(byte major, byte minor) => $"{major:X}.{minor:X2}";

    private static long Position(ulong value) => value <= long.MaxValue ? (long)value : throw Damaged();

    private static UserException Damaged() => new(T("The package is damaged: its header points outside of the file."));

    private uint Value(uint id) => Data(id) is { Length: >= 4 } data ? data.Bytes.U32Be(0) : 0;

    private List<NpMetadata> ReadMetadata(long offset, uint count)
    {
        var list = new List<NpMetadata>();
        for (uint i = 0; i < Math.Min(count, 256) && offset + 8 <= Size; i++)
        {
            var head = Read(offset, 8).Bytes;
            uint id = head.U32Be(0), size = head.U32Be(4);
            if (size > 1 << 16 || offset + 8 + size > Size) break;
            list.Add(new NpMetadata(id, Read(offset + 8, (int)size)));
            offset += 8 + size;
        }
        return list;
    }

    /// <summary>Reads the file table. A damaged table leaves the header usable.</summary>
    private void ReadItems(long count)
    {
        if (count == 0) return;
        if (count * ItemSize > DataSize || count > 1 << 20) { FilesProblem = T("The file table of the package is damaged."); return; }
        if (dataOffset + (count * ItemSize) > Size) { FilesProblem = T("The package is incomplete: the file table is missing."); return; }

        using var ps3 = CreateAes(Ps3Key);
        using var psp = CreateAes(PspKey);
        var tableKey = Platform == NpPlatform.Psp ? psp : ps3;
        byte[] raw = Read(dataOffset, (int)count * ItemSize);
        Decrypt(raw, 0, tableKey);

        var table = raw.Bytes;
        long namesEnd = 0;
        for (int i = 0; i < count; i++) namesEnd = Math.Max(namesEnd, (long)table.U32Be(i * ItemSize) + table.U32Be((i * ItemSize) + 4));
        if (namesEnd > DataSize || namesEnd > MaxNames || dataOffset + namesEnd > Size) { FilesProblem = T("The file table of the package is damaged."); return; }

        byte[] names = Read(dataOffset, (int)namesEnd);
        var list = new List<NpEntry>((int)count);
        for (int i = 0; i < count; i++)
        {
            var item = table.Slice(i * ItemSize, ItemSize);
            uint nameOffset = item.U32Be(0), nameSize = item.U32Be(4);
            ulong offset = item.U64Be(8), size = item.U64Be(16);
            bool pspData = item[24] == 0x90;
            byte kind = item[27];
            bool folder = kind is 4 or 18 && size == 0;
            if (offset > (ulong)DataSize || size > (ulong)DataSize - offset) { FilesProblem = T("The file table of the package is damaged."); return; }

            var name = names.AsSpan((int)nameOffset, (int)nameSize);
            Decrypt(name, nameOffset, pspData ? psp : ps3);
            string text = Encoding.UTF8.GetString(name.TrimEnd((byte)0)).Replace('\\', '/').Trim('/');
            if (text.Length == 0 || text.Any(char.IsControl)) text = $"unnamed_{i}.raw";
            var entry = new NpEntry(text, (long)size, folder) { Offset = (long)offset, IsPspData = pspData, Kind = kind };
            list.Add(entry);
            byName.TryAdd(text, entry);
        }
        Entries = list;
    }

    private Stream OpenEntry(NpEntry entry) => new EntryStream(this, entry);

    private byte[] Read(long offset, int count)
    {
        byte[] data = new byte[count];
        ReadExactly(data, offset);
        return data;
    }

    private void ReadExactly(Span<byte> target, long offset)
    {
        while (target.Length > 0)
        {
            int read = RandomAccess.Read(file, target, offset);
            if (read == 0) throw new EndOfStreamException();
            target = target[read..];
            offset += read;
        }
    }

    private static Aes CreateAes(ReadOnlySpan<byte> key)
    {
        var aes = Aes.Create();
        aes.Key = key.ToArray();
        return aes;
    }

    /// <summary>AES-128 in counter mode. The counter starts with the value at 0x70 and grows by one per 16 bytes of the data area.</summary>
    private void Decrypt(Span<byte> data, long offset, Aes aes)
    {
        if (IsDebug) { DecryptDebug(data, offset); return; }
        byte[] counters = ArrayPool<byte>.Shared.Rent(CryptBlock), stream = ArrayPool<byte>.Shared.Rent(CryptBlock);
        try
        {
            while (data.Length > 0)
            {
                int skip = (int)(offset & 15);
                int count = Math.Min(data.Length, CryptBlock - skip);
                int size = (skip + count + 15) & ~15;
                var block = unchecked(counter + (ulong)(offset >> 4));
                for (int i = 0; i < size; i += 16) BinaryPrimitives.WriteUInt128BigEndian(counters.AsSpan(i), unchecked(block++));
                aes.EncryptEcb(counters.AsSpan(0, size), stream.AsSpan(0, size), PaddingMode.None);
                Xor(data[..count], stream.AsSpan(skip, count));
                data = data[count..];
                offset += count;
            }
        }
        finally
        {
            ArrayPool<byte>.Shared.Return(counters);
            ArrayPool<byte>.Shared.Return(stream);
        }
    }

    /// <summary>
    /// Debug packages, which includes homebrew made with the free tools, use no secret key: every 16 bytes are combined with a SHA-1 of the
    /// digest in the header (each half twice) and the number of the block.
    /// </summary>
    private void DecryptDebug(Span<byte> data, long offset)
    {
        Span<byte> source = stackalloc byte[64], hash = stackalloc byte[20];
        source.Clear();
        digest.AsSpan(0, 8).CopyTo(source);
        digest.AsSpan(0, 8).CopyTo(source[8..]);
        digest.AsSpan(8, 8).CopyTo(source[16..]);
        digest.AsSpan(8, 8).CopyTo(source[24..]);
        while (data.Length > 0)
        {
            int skip = (int)(offset & 15), count = Math.Min(data.Length, 16 - skip);
            BinaryPrimitives.WriteInt64BigEndian(source[56..], offset >> 4);
            SHA1.HashData(source, hash);
            for (int i = 0; i < count; i++) data[i] ^= hash[skip + i];
            data = data[count..];
            offset += count;
        }
    }

    private static void Xor(Span<byte> data, ReadOnlySpan<byte> key)
    {
        int i = 0;
        for (; i <= data.Length - Vector<byte>.Count; i += Vector<byte>.Count) (new Vector<byte>(data[i..]) ^ new Vector<byte>(key[i..])).CopyTo(data[i..]);
        for (; i < data.Length; i++) data[i] ^= key[i];
    }

    /// <summary>One file of the package, decrypted while reading.</summary>
    private sealed class EntryStream(NpPackage package, NpEntry entry) : Stream
    {
        private readonly Aes aes = CreateAes(entry.IsPspData ? PspKey : Ps3Key);

        public override bool CanRead => true;
        public override bool CanSeek => true;
        public override bool CanWrite => false;
        public override long Length => entry.Size;
        public override long Position { get; set; }

        public override int Read(Span<byte> buffer)
        {
            if (Position >= Length) return 0;
            var part = buffer[..(int)Math.Min(buffer.Length, Length - Position)];
            package.ReadExactly(part, package.dataOffset + entry.Offset + Position);
            package.Decrypt(part, entry.Offset + Position, aes);
            Position += part.Length;
            return part.Length;
        }

        public override int Read(byte[] buffer, int offset, int count) => Read(buffer.AsSpan(offset, count));

        public override long Seek(long offset, SeekOrigin origin)
        {
            long target = origin switch { SeekOrigin.Begin => offset, SeekOrigin.Current => Position + offset, _ => Length + offset };
            ArgumentOutOfRangeException.ThrowIfNegative(target, nameof(offset));
            return Position = target;
        }

        public override void Flush() { }
        public override void SetLength(long value) => throw new NotSupportedException();
        public override void Write(byte[] buffer, int offset, int count) => throw new NotSupportedException();

        protected override void Dispose(bool disposing)
        {
            if (disposing) aes.Dispose();
            base.Dispose(disposing);
        }
    }
}
