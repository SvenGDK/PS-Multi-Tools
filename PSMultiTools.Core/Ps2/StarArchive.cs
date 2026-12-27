using System.Buffers.Binary;
using System.Security.Cryptography;
using System.Text;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Ps2;

/// <summary>A file in a STAR package.</summary>
public sealed record StarEntry(string Path, long Offset, uint Size, string Sha1);

/// <summary>STAR packages of the package manager of the PSX (PackmanJr).</summary>
public static class StarArchive
{
    private const int HeaderSize = 8;
    private const int HashSize = 20;

    // The package manager reads these two files last.
    private static readonly string[] LastFiles = ["metadata.xml", "install.txt"];

    /// <summary>Lists the files without checking their content.</summary>
    public static IReadOnlyList<StarEntry> Read(string path)
    {
        using var file = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read);
        return Read(file, Path.GetFileName(path));
    }

    /// <summary>Extracts files and checks each of them.</summary>
    /// <param name="path">STAR package.</param>
    /// <param name="targetFolder">Folder for the files, is created when needed.</param>
    /// <param name="operation">Progress, log and cancellation.</param>
    /// <param name="selection">Positions of the entries to extract. Null means all.</param>
    /// <returns>Number of files.</returns>
    public static int Extract(string path, string targetFolder, Operation operation, IReadOnlySet<int>? selection = null)
    {
        string name = Path.GetFileName(path);
        using var file = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 17);
        var entries = Read(file, name).Where((_, i) => selection?.Contains(i) != false).ToList();
        var targets = entries.Select(e => FileNames.CombineInside(targetFolder, e.Path)).ToList();
        long total = Math.Max(1, entries.Sum(e => (long)e.Size)), done = 0;
        Folders.Create(targetFolder);
        DiskSpace.Require(targetFolder, total);
        byte[] buffer = new byte[1 << 17];
        for (int i = 0; i < entries.Count; i++)
        {
            var entry = entries[i];
            operation.Report(done, total, T($"Extracting {Path.GetFileName(targets[i])}"));
            using var hash = IncrementalHash.CreateHash(HashAlgorithmName.SHA1);
            using var output = new OutputFile(targets[i]);
            file.Position = entry.Offset;
            for (uint left = entry.Size; left > 0;)
            {
                int count = (int)Math.Min(buffer.Length, left);
                file.ReadExactly(buffer, 0, count);
                hash.AppendData(buffer, 0, count);
                output.Stream.Write(buffer, 0, count);
                left -= (uint)count;
                operation.Report(done += count, total);
            }
            if (Convert.ToHexString(hash.GetHashAndReset()) != entry.Sha1)
                throw new UserException(T(i, $"{name} is damaged: the checksum of {entry.Path} is wrong. {i} of {entries.Count} files was extracted.", $"{name} is damaged: the checksum of {entry.Path} is wrong. {i} of {entries.Count} files were extracted."));
            output.Commit();
            operation.Log($"{entry.Size,10}  {entry.Path}");
        }
        operation.Report(1, 1);
        return entries.Count;
    }

    /// <summary>Packs a folder in the order of the package manager: files before folders, both by name, the two information files at the end.</summary>
    /// <returns>Number of files.</returns>
    public static int Create(string folder, string target, Operation operation)
    {
        string root = Path.GetFullPath(folder), package = Path.GetFullPath(target);
        // An older package in the folder is not packed into the new one.
        var files = FolderTree.Paths(root).Where(f => !f.Equals(package, StringComparison.OrdinalIgnoreCase));
        var names = files.Select(f => Path.GetRelativePath(root, f).Replace('\\', '/')).ToList();
        if (names.Count == 0) throw new UserException(T($"The folder {folder} is empty."));
        names.Sort(Compare);
        long total = Math.Max(1, names.Sum(n => ByteSize.OfFile(Path.Combine(root, n)))), done = 0;
        using var output = new OutputFile(target, total);
        foreach (string name in names)
        {
            byte[] stored = Encoding.UTF8.GetBytes(name);
            if (stored.Length > byte.MaxValue - HeaderSize) throw new UserException(T($"The path {name} is too long for a STAR package."));
            operation.Report(done, total, T($"Adding {name}"));
            using var input = new FileStream(Path.Combine(root, name), FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 17, FileOptions.SequentialScan);
            if (input.Length > int.MaxValue) throw new UserException(T($"{name} is too large for a STAR package."));
            byte[] header = new byte[HeaderSize];
            (header[0], header[6]) = ((byte)(HeaderSize + stored.Length), (byte)stored.Length);
            BinaryPrimitives.WriteUInt32LittleEndian(header.AsSpan(2), (uint)input.Length);
            output.Stream.Write(header);
            output.Stream.Write(stored);
            input.CopyBytesTo(output.Stream, input.Length, operation, done, total);
            input.Position = 0;
            output.Stream.Write(SHA1.HashData(input));
            done += input.Length;
            operation.Log($"{input.Length,10}  {name}");
        }
        output.Commit();
        return names.Count;
    }

    private static List<StarEntry> Read(Stream file, string name)
    {
        var entries = new List<StarEntry>();
        long position = 0;
        while (position < file.Length)
        {
            var header = file.ReadUpTo(position, HeaderSize).Bytes;
            if (header.Length < HeaderSize || header[6] == 0 || header[0] != HeaderSize + header[6])
                throw new UserException(entries.Count == 0 ? T($"{name} is not a STAR package.") : T($"{name} is damaged after the file {entries[^1].Path}."));
            uint size = header.U32Le(2);
            long data = position + HeaderSize + header[6];
            if (data + size + HashSize > file.Length) throw new UserException(T($"{name} is incomplete."));
            entries.Add(new StarEntry(Encoding.UTF8.GetString(file.ReadAt(position + HeaderSize, header[6])), data, size, Convert.ToHexString(file.ReadAt(data + size, HashSize))));
            position = data + size + HashSize;
        }
        return entries.Count > 0 ? entries : throw new UserException(T($"{name} is empty."));
    }

    private static int Compare(string a, string b)
    {
        int lastA = Array.IndexOf(LastFiles, a), lastB = Array.IndexOf(LastFiles, b);
        if (lastA != lastB) return lastA.CompareTo(lastB);
        string[] partsA = a.Split('/'), partsB = b.Split('/');
        for (int i = 0; ; i++)
        {
            bool isFileA = i == partsA.Length - 1, isFileB = i == partsB.Length - 1;
            if (isFileA != isFileB) return isFileA ? -1 : 1;
            int order = string.CompareOrdinal(partsA[i].ToUpperInvariant(), partsB[i].ToUpperInvariant());
            if (order == 0) order = string.CompareOrdinal(partsA[i], partsB[i]);
            if (order != 0 || isFileA) return order;
        }
    }
}
