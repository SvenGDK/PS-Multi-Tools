using System.Buffers.Binary;
using System.Globalization;
using System.IO.Hashing;
using System.Text;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Ps2;

/// <summary>A file in a PAK archive.</summary>
/// <param name="Path">Name as stored, with "/" or "\" between folders.</param>
/// <param name="Ident">Four letters that name the kind of the file.</param>
/// <param name="Offset">Position of the data in the archive.</param>
/// <param name="Size">Size in bytes.</param>
/// <param name="Crc32">Checksum of the plain data.</param>
/// <param name="Flags">Bit 31 is set when the data is encrypted.</param>
public sealed record PakEntry(string Path, string Ident, long Offset, uint Size, uint Crc32, uint Flags)
{
    public bool IsEncrypted => (Flags & PakArchive.FileEncrypted) != 0;
}

/// <summary>A line of a manifest: which file goes into an archive and with which letters.</summary>
public sealed record PakSource(string Path, string Ident);

/// <summary>PAK archives of the PS2 utility discs and PSX update discs of Sony. The format is that of PAKerUtility 1.01.</summary>
public sealed class PakArchive : IDisposable
{
    internal const uint FileEncrypted = 0x80000000;
    private const ushort HeaderEncrypted = 0x200;
    private const int HeaderSize = 16;
    private const int EntrySize = 0x120;
    private const int NameSize = 255;
    private const int NewBlockSize = 2048;
    private const int MaxEntries = 100_000;
    private const int MaxLevels = 8;
    private readonly FileStream file;

    private PakArchive(FileStream file, IReadOnlyList<PakEntry> entries, int blockSize) => (this.file, Entries, BlockSize) = (file, entries, blockSize);

    public IReadOnlyList<PakEntry> Entries { get; }

    public int BlockSize { get; }

    public static PakArchive Open(string path)
    {
        var file = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 17);
        try
        {
            string name = Path.GetFileName(path);
            byte[] header = file.ReadUpTo(0, HeaderSize);
            if (header.Length < HeaderSize || PakCipher.ForArchive(header.Bytes.U32Le(0)) is not { } cipher) throw new UserException(T($"{name} is not a PAK archive of a PS2 utility disc."));
            bool isEncrypted = (header.Bytes.U16Le(4) & HeaderEncrypted) != 0;
            if (isEncrypted)
            {
                cipher.Apply(header.AsSpan(6, 2));
                cipher.Apply(header.AsSpan(8, 4));
                cipher.Apply(header.AsSpan(12, 4));
            }
            uint blockSize = header.Bytes.U32Le(8), count = header.Bytes.U32Le(12);
            if (blockSize is 0 or > 1 << 20 || count > MaxEntries || HeaderSize + ((long)count * EntrySize) > file.Length)
                throw DamagedList(name);

            byte[] table = file.ReadAt(HeaderSize, (int)count * EntrySize);
            if (isEncrypted) cipher.WithKey(count + FileEncrypted).Apply(table);
            var entries = new List<PakEntry>((int)count);
            for (int i = 0; i < count; i++)
            {
                var entry = table.Bytes.Slice(i * EntrySize, EntrySize);
                string stored = Encoding.Latin1.GetString(entry.Slice(0x21, entry[0x20])).TrimEnd('\0');
                var item = new PakEntry(stored, Encoding.Latin1.GetString(entry.Slice(12, 4)), (long)entry.U32Le(4) * blockSize, entry.U32Le(8), entry.U32Le(0x14), entry.U32Le(0));
                if (item.Offset + item.Size > file.Length) throw new UserException(T($"{name} is incomplete. The file {item.Path} is missing at the end."));
                entries.Add(item);
            }
            return new PakArchive(file, entries, (int)blockSize);
        }
        catch { file.Dispose(); throw; }
    }

    /// <summary>Writes the plain data of a file. Returns false when its checksum is wrong.</summary>
    public bool CopyTo(PakEntry entry, Stream target, Action<int>? report = null)
    {
        var cipher = entry.IsEncrypted ? PakCipher.Default.WithKey(unchecked(entry.Size + entry.Flags)) : null;
        var crc = new Crc32();
        byte[] buffer = new byte[1 << 16];
        file.Position = entry.Offset;
        for (uint left = entry.Size; left > 0;)
        {
            int count = (int)Math.Min(buffer.Length, left);
            file.ReadExactly(buffer, 0, count);
            cipher?.Apply(buffer.AsSpan(0, count));
            crc.Append(buffer.AsSpan(0, count));
            target.Write(buffer, 0, count);
            left -= (uint)count;
            report?.Invoke(count);
        }
        return crc.GetCurrentHashAsUInt32() == entry.Crc32;
    }

    /// <summary>
    /// The folder below a target folder that the names of the archive refer to. Archives of Sony contain names such as "../FONT/A.FNT".
    /// So that these files stay inside of the target folder, the other files go into a folder with the name of the archive.
    /// </summary>
    public string BaseFolder(string targetFolder)
    {
        int levels = Entries.Select(e => LevelsUp(e.Path)).DefaultIfEmpty().Max();
        if (levels > MaxLevels) throw new UserException(T($"{Path.GetFileName(file.Name)} contains names that point outside of the target folder."));
        return Path.Combine([targetFolder, .. Enumerable.Repeat(Path.GetFileNameWithoutExtension(file.Name), levels)]);
    }

    /// <summary>Paths of the extracted files, in the order of the entries. Names that would leave the target folder are refused.</summary>
    public IReadOnlyList<string> TargetsIn(string targetFolder)
    {
        // Without a name an entry has the path of a folder.
        if (Entries.Any(e => Parts(e.Path).LastOrDefault() is null or "..")) throw DamagedList(Path.GetFileName(file.Name));
        string start = Path.GetRelativePath(targetFolder, BaseFolder(targetFolder));
        return [.. Entries.Select(e => FileNames.CombineInside(targetFolder, Resolve(start, e.Path)))];
    }

    /// <summary>Extracts files. Files with a wrong checksum are written too and are named in the log.</summary>
    /// <param name="targetFolder">Folder for the files, is created when needed.</param>
    /// <param name="operation">Progress, log and cancellation.</param>
    /// <param name="selection">Positions of the entries to extract. Null means all.</param>
    /// <returns>Number of files with a wrong checksum.</returns>
    public int Extract(string targetFolder, Operation operation, IReadOnlySet<int>? selection = null)
    {
        var targets = TargetsIn(targetFolder);
        long total = Math.Max(1, Entries.Where((_, i) => selection?.Contains(i) != false).Sum(e => (long)e.Size)), done = 0;
        Folders.Create(targetFolder);
        DiskSpace.Require(targetFolder, total);
        int errors = 0;
        for (int i = 0; i < Entries.Count; i++)
        {
            if (selection?.Contains(i) == false) continue;
            operation.Report(done, total, T($"Extracting {Path.GetFileName(targets[i])}"));
            using var output = new OutputFile(targets[i]);
            bool isGood = CopyTo(Entries[i], output.Stream, count => operation.Report(done += count, total));
            output.Commit();
            if (!isGood) errors++;
            operation.Log($"{Describe(Entries[i], i)}  {(isGood ? T("right checksum") : T("wrong checksum"))}");
        }
        operation.Report(1, 1);
        return errors;
    }

    /// <summary>One line for the list: number, letters, size, checksum and name.</summary>
    public static string Describe(PakEntry entry, int index)
        => string.Create(CultureInfo.InvariantCulture, $"{index + 1,4}  {entry.Ident,-4}  {entry.Size,10}  {entry.Crc32:X8}  {entry.Path}");

    /// <summary>Text of a manifest: one line "path;IDNT" per file. It is needed to create the archive again.</summary>
    public string CreateManifest() => string.Concat(Entries.Select(e => $"{e.Path};{e.Ident}{Environment.NewLine}"));

    /// <summary>Reads a manifest.</summary>
    public static IReadOnlyList<PakSource> ReadManifest(string path)
    {
        var sources = new List<PakSource>();
        int number = 0;
        foreach (string line in File.ReadLines(path, Encoding.Latin1))
        {
            number++;
            if (line.Trim().Length == 0) continue;
            int cut = line.IndexOf(';');
            string name = (cut < 0 ? line : line[..cut]).Trim(), ident = cut < 0 ? "" : line[(cut + 1)..];
            string place = T($"{Path.GetFileName(path)}, line {number}");
            if (name.Length == 0 || ident.Length != 4) throw new UserException(T($"{place}: a line has to look like \"folder/file.bin;ABCD\" with four letters at the end."));
            if (name.Length > NameSize) throw new UserException(T($"{place}: the name is longer than {NameSize} characters."));
            sources.Add(new PakSource(name, ident));
        }
        return sources.Count > 0 ? sources : throw new UserException(T($"{Path.GetFileName(path)} lists no files."));
    }

    /// <summary>Creates an archive.</summary>
    /// <param name="target">New PAK file. An existing file is replaced.</param>
    /// <param name="sources">Files with their stored names, which are also their paths below the base folder.</param>
    /// <param name="baseFolder">Folder with the files.</param>
    /// <param name="operation">Progress, log and cancellation.</param>
    public static void Create(string target, IReadOnlyList<PakSource> sources, string baseFolder, Operation operation)
    {
        if (sources.FirstOrDefault(s => s.Path.Contains(':') || s.Path[0] is '/' or '\\') is { } wrong)
            throw new UserException(T($"The manifest contains the full path {wrong.Path}. Names have to be paths below {baseFolder}."));
        var files = sources.Select(s => Path.GetFullPath(Path.Combine(baseFolder, s.Path.Replace('\\', '/')))).ToList();
        if (files.FirstOrDefault(f => !File.Exists(f)) is { } missing) throw new UserException(T($"{missing} does not exist. The names in the manifest are paths below {baseFolder}."));
        var sizes = files.Select(f => ByteSize.OfFile(f)).ToList();
        if (sizes.FindIndex(s => s > int.MaxValue) is >= 0 and var large) throw new UserException(T($"{files[large]} is too large for a PAK archive."));
        long total = Math.Max(1, sizes.Sum()), done = 0;

        using var output = new OutputFile(target, total);
        byte[] table = new byte[sources.Count * EntrySize], buffer = new byte[1 << 16];
        long block = Blocks(HeaderSize + table.Length);
        for (int i = 0; i < sources.Count; i++)
        {
            uint size = (uint)sizes[i], flags = FileEncrypted;
            operation.Report(done, total, T($"Adding {Path.GetFileName(files[i])}"));
            var cipher = PakCipher.Default.WithKey(unchecked(size + flags));
            var crc = new Crc32();
            // Space between the files stays zero.
            if (output.Stream.Length < block * NewBlockSize) output.Stream.SetLength(block * NewBlockSize);
            output.Stream.Position = block * NewBlockSize;
            using (var input = new FileStream(files[i], FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 17, FileOptions.SequentialScan))
            {
                for (long left = size; left > 0;)
                {
                    int count = (int)Math.Min(buffer.Length, left);
                    input.ReadExactly(buffer, 0, count);
                    crc.Append(buffer.AsSpan(0, count));
                    cipher.Apply(buffer.AsSpan(0, count));
                    output.Stream.Write(buffer, 0, count);
                    left -= count;
                    operation.Report(done += count, total);
                }
            }
            var entry = table.AsSpan(i * EntrySize, EntrySize);
            BinaryPrimitives.WriteUInt32LittleEndian(entry, flags);
            BinaryPrimitives.WriteUInt32LittleEndian(entry[4..], checked((uint)block));
            BinaryPrimitives.WriteUInt32LittleEndian(entry[8..], size);
            Encoding.Latin1.GetBytes(sources[i].Ident, entry[12..]);
            BinaryPrimitives.WriteUInt32LittleEndian(entry[0x14..], crc.GetCurrentHashAsUInt32());
            entry[0x20] = (byte)sources[i].Path.Length;
            Encoding.Latin1.GetBytes(sources[i].Path, entry[0x21..]);
            operation.Log(Describe(new PakEntry(sources[i].Path, sources[i].Ident, block * NewBlockSize, size, crc.GetCurrentHashAsUInt32(), flags), i));
            block += Blocks(size);
        }

        byte[] header = new byte[HeaderSize];
        "fpkr"u8.CopyTo(header);
        BinaryPrimitives.WriteUInt16LittleEndian(header.AsSpan(4), HeaderEncrypted);
        BinaryPrimitives.WriteInt32LittleEndian(header.AsSpan(8), NewBlockSize);
        BinaryPrimitives.WriteInt32LittleEndian(header.AsSpan(12), sources.Count);
        var headerCipher = PakCipher.ForArchive(header.Bytes.U32Le(0))!;
        headerCipher.Apply(header.AsSpan(6, 2));
        headerCipher.Apply(header.AsSpan(8, 4));
        headerCipher.Apply(header.AsSpan(12, 4));
        headerCipher.WithKey((uint)sources.Count + FileEncrypted).Apply(table);
        if (output.Stream.Length < HeaderSize + table.Length) output.Stream.SetLength(HeaderSize + table.Length);
        output.Stream.Position = 0;
        output.Stream.Write(header);
        output.Stream.Write(table);
        output.Commit();
    }

    public void Dispose() => file.Dispose();

    private static UserException DamagedList(string name) => new(T($"The list of files in {name} is damaged."));

    /// <summary>How far a name leaves the folder it starts in: "../A" is 1, "A/../B" is 0.</summary>
    private static int LevelsUp(string name)
    {
        int depth = 0, lowest = 0;
        foreach (string part in Parts(name)) lowest = Math.Min(lowest, depth += part == ".." ? -1 : 1);
        return -lowest;
    }

    /// <summary>Joins a folder and a name and removes all "..".</summary>
    private static string Resolve(string start, string name)
    {
        var path = new List<string>(Parts(start));
        foreach (string part in Parts(name))
            if (part == "..") path.RemoveAt(path.Count - 1);
            else path.Add(part);
        return string.Join('/', path);
    }

    private static IEnumerable<string> Parts(string name) => name.Split(['/', '\\'], StringSplitOptions.RemoveEmptyEntries).Where(p => p != ".");

    private static long Blocks(long size) => (size + NewBlockSize - 1) / NewBlockSize;
}

/// <summary>The simple cipher of PAK archives. It works in both directions.</summary>
internal sealed class PakCipher
{
    /// <summary>First four bytes of every known archive: "fpkr".</summary>
    private const uint KnownStart = 0x726B7066;
    private readonly uint[] table1;
    private readonly uint[] table2;
    private readonly uint key;
    private uint counter;

    private PakCipher(uint[] table1, uint[] table2, uint key, uint counter) => (this.table1, this.table2, this.key, this.counter) = (table1, table2, key, counter);

    /// <summary>The cipher for the files of an archive. Use <see cref="WithKey"/> before the first use.</summary>
    public static PakCipher Default { get; } = ForArchive(KnownStart)!;

    /// <summary>Derives the tables from the start of an archive. Null when the archive has another format.</summary>
    public static PakCipher? ForArchive(uint start)
    {
        byte[] firstKey = [0x36, 0x05, 0xBF, 0xCE];
        byte[] first = [0xF8, 0x96, 0x54, 0x41, 0xC7, 0x04, 0xB8, 0x41, 0x7C, 0x5D, 0xBE, 0x07, 0x6B, 0x62, 0x54, 0xC1];
        byte[] second = [0x15, 0xA0, 0x38, 0x25, 0x35, 0x1C, 0xAD, 0x5B, 0x6D, 0x52, 0x7A, 0x36, 0xA8, 0x17, 0x1D, 0x20];
        var setup = new PakCipher([0x64461FBC, 0x34829909, 0xE54F25C0, 0x2526DBB7], [0x25B8E035, 0x1D0E4D9D, 0xBBBC31DC, 0xA75EB678], 0x6C69746E, start);
        setup.Apply(firstKey);
        setup.Apply(first);
        setup.Apply(second);
        if (Checksums.Crc32(first) != 0x5CBE2D0F || Checksums.Crc32(second) != 0x7BA1A34F) return null;
        return new PakCipher(ToNumbers(first), ToNumbers(second), firstKey.Bytes.U32Le(0), 1);
    }

    /// <summary>The same tables with another key, from the start.</summary>
    public PakCipher WithKey(uint newKey) => new(table1, table2, newKey, 1);

    /// <summary>Encrypts or decrypts. A call for a part of the data has to end at a multiple of four bytes, except for the last one.</summary>
    public void Apply(Span<byte> data)
    {
        uint negative = unchecked(0u - key);
        for (int i = 0; i < data.Length; i += 4)
        {
            uint word = Next(negative, counter++);
            var part = data[i..Math.Min(i + 4, data.Length)];
            for (int b = 0; b < part.Length; b++) part[b] ^= (byte)(word >> (3 - b));
        }
    }

    private uint Next(uint current, uint value)
    {
        unchecked
        {
            for (int i = 0; i < 4; i++)
            {
                uint before = value, mixed = value ^ table1[i], high = mixed >> 16, low = mixed & 0xFFFF;
                mixed = (low * low) + ~(high * high);
                mixed = uint.RotateLeft(mixed, 16);
                value = ((mixed ^ table2[i]) + (low * high)) ^ current;
                current = before;
            }
            return value;
        }
    }

    private static uint[] ToNumbers(byte[] data) => [data.Bytes.U32Le(0), data.Bytes.U32Le(4), data.Bytes.U32Le(8), data.Bytes.U32Le(12)];
}
