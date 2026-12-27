using System.Security.Cryptography;
using LibOrbisPkg.PFS;
using LibOrbisPkg.PKG;
using LibOrbisPkg.Util;
using Microsoft.Win32.SafeHandles;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Packages;

/// <summary>How the extracted files are arranged.</summary>
public enum Ps4ExtractLayout
{
    /// <summary>One folder as the console uses it, with the metadata in sce_sys. Emulators and the library read it.</summary>
    Application,

    /// <summary>Two folders as the PS4 publishing tools create them: Image0 with the files, Sc0 with the metadata.</summary>
    ImageAndSystem,
}

/// <summary>A file in the image of a package.</summary>
public sealed record Ps4ImageFile(string Name, long Size);

/// <summary>
/// Extracts fake packages, homebrew and packages whose passcode is known. LibOrbisPkg provides the keys and the file system.
/// </summary>
public sealed class Ps4PackageExtractor : IDisposable
{
    public const int PasscodeLength = 32;
    private const uint FirstFileEntry = 0x400;
    private const int BlocksAtOnce = 128;
    private readonly SafeFileHandle handle;
    private readonly Ps4Package package;
    private readonly Pkg pkg;
    private readonly string? passcode;
    private readonly IReadOnlyList<(Ps4ImageFile File, IMemoryReader Data)> files = [];
    private readonly IReadOnlyList<string> folders = [];
    private readonly int blockSize = 0x10000;

    private Ps4PackageExtractor(string path, string? wantedPasscode)
    {
        package = Ps4Package.Open(path);
        try
        {
            handle = File.OpenHandle(path, FileMode.Open, FileAccess.Read, FileShare.Read, FileOptions.RandomAccess);
            if (!package.IsComplete) throw new UserException(T($"The package is incomplete: {ByteSize.Format(package.Size)} of {ByteSize.Format(package.ExpectedSize)}. Merge the parts of a split package first."));
            using (var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read)) pkg = new PkgReader(stream).ReadPkg();
            byte[] key = FindKey(wantedPasscode, out passcode);
            if (pkg.Header.pfs_image_size == 0) return;

            var inner = OpenImage(key, out blockSize);
            files = [.. inner.GetAllFiles().Select(f => (new Ps4ImageFile(NameOf(f), f.size), f.GetView()))];
            folders = [.. FoldersOf(inner.GetURoot()).Select(NameOf)];
        }
        catch (Exception ex)
        {
            Dispose();
            if (ex is UserException or OperationCanceledException or IOException and not EndOfStreamException) throw;
            throw new UserException(T($"{Path.GetFileName(path)} is damaged or has an unknown format."), ex);
        }
    }

    /// <summary>Files in the image, without the metadata.</summary>
    public IEnumerable<Ps4ImageFile> Files => files.Select(f => f.File);

    public long TotalSize => files.Sum(f => f.File.Size) + SystemEntries.Sum(e => e.Entry.Size);

    /// <summary>Opens a package. Fails with a clear message when it needs a passcode or when the passcode is wrong.</summary>
    /// <param name="passcode">32 characters, or empty for fake packages.</param>
    public static Ps4PackageExtractor Open(string path, string? passcode = null) => new(path, passcode);

    /// <summary>Writes all files. Existing files are replaced.</summary>
    public void Extract(string targetFolder, Ps4ExtractLayout layout, Operation operation)
    {
        string imageFolder = layout == Ps4ExtractLayout.Application ? targetFolder : Path.Combine(targetFolder, "Image0");
        string systemFolder = layout == Ps4ExtractLayout.Application ? Path.Combine(targetFolder, "sce_sys") : Path.Combine(targetFolder, "Sc0");
        long total = Math.Max(1, TotalSize), done = 0;
        Folders.Create(targetFolder);
        DiskSpace.Require(targetFolder, total);

        foreach (string folder in folders) Folders.Create(FileNames.CombineInside(imageFolder, folder));
        byte[] buffer = new byte[blockSize * BlocksAtOnce];
        foreach (var (file, data) in files)
        {
            using var output = new OutputFile(FileNames.CombineInside(imageFolder, file.Name));
            operation.Report(done, total, T($"Extracting {file.Name}"));
            for (long position = 0; position < file.Size;)
            {
                int count = (int)Math.Min(buffer.Length, file.Size - position);
                ReadParallel(data, position, buffer, count, operation.Token);
                output.Stream.Write(buffer, 0, count);
                position += count;
                operation.Report(done + position, total);
            }
            output.Commit();
            done += file.Size;
        }

        foreach (var (entry, meta) in SystemEntries)
        {
            operation.Report(done, total, T($"Extracting {entry.Name}"));
            if (ReadSystemEntry(entry, meta) is { } data) OutputFile.WriteAllBytes(FileNames.CombineInside(systemFolder, entry.Name), data);
            else operation.Log(T($"{entry.Name} is left out: it is encrypted and only the passcode opens it."));
            done += entry.Size;
        }
        operation.Report(1, 1);
    }

    public void Dispose()
    {
        package.Dispose();
        handle?.Dispose();
    }

    /// <summary>The metadata files that belong into sce_sys. Tables and keys of the container are left out.</summary>
    private IEnumerable<(Ps4Entry Entry, MetaEntry Meta)> SystemEntries => package.Entries.Zip(pkg.Metas.Metas).Where(e => e.First.Id >= FirstFileEntry).Select(e => (e.First, e.Second));

    /// <summary>The key of the image: from the passcode, or from the package itself when it is a fake package.</summary>
    private byte[] FindKey(string? wanted, out string? valid)
    {
        if (!string.IsNullOrWhiteSpace(wanted))
        {
            valid = wanted.Trim();
            if (valid.Length != PasscodeLength) throw new UserException(T($"The passcode needs {PasscodeLength} characters, but this one has {valid.Length}."));
            if (!CheckPasscode(valid)) throw new UserException(T("The passcode does not belong to this package."));
            return Crypto.ComputeKeys(pkg.Header.content_id, valid, 1);
        }

        // Nearly all fake packages use 32 zeros. The others hold their key in a form that LibOrbisPkg can read.
        valid = new string('0', PasscodeLength);
        if (CheckPasscode(valid)) return Crypto.ComputeKeys(pkg.Header.content_id, valid, 1);
        valid = null;
        return pkg.GetEkpfs() ?? throw new UserException(T("This is not a fake package. It can only be extracted with its passcode."));
    }

    private bool CheckPasscode(string value) => pkg.Header.content_id.Length == 36 && pkg.EntryKeys is not null && pkg.CheckPasscode(value);

    private PfsReader OpenImage(byte[] key, out int size)
    {
        var header = pkg.Header;
        var raw = new FileRangeReader(handle, (long)header.pfs_image_offset, (long)header.pfs_image_size);
        byte[] start = new byte[0x400];
        raw.Read(0, start, 0, start.Length);
        var outerHeader = PfsHeader.ReadFromStream(new MemoryStream(start));
        IMemoryReader readable = raw;
        if (outerHeader.Mode.HasFlag(PfsMode.Encrypted))
        {
            var (tweakKey, dataKey) = Crypto.PfsGenEncKey(key, outerHeader.Seed, (header.pfs_flags & 0x2000000000000000UL) != 0);
            readable = new XtsImageReader(raw, dataKey, tweakKey, outerHeader.BlockSize / 0x1000);
        }
        var stored = new PfsReader(readable).GetFile("pfs_image.dat") ?? throw new UserException(T("The package contains no file system image."));
        var image = new PfscImageReader(stored.GetView(), stored.size);
        size = image.BlockSize;
        return new PfsReader(image);
    }

    /// <summary>Reads blocks on all processor cores, because unpacking takes longer than reading.</summary>
    private void ReadParallel(IMemoryReader data, long position, byte[] buffer, int count, CancellationToken token)
    {
        int blocks = (count + blockSize - 1) / blockSize;
        if (blocks == 1) { data.Read(position, buffer, 0, count); return; }
        try
        {
            Parallel.For(0, blocks, new ParallelOptions { CancellationToken = token }, i =>
            {
                int start = i * blockSize;
                data.Read(position + start, buffer, start, Math.Min(blockSize, count - start));
            });
        }
        catch (AggregateException ex) when (ex.InnerExceptions.Count > 0) { throw ex.InnerExceptions[0]; }
    }

    /// <summary>A metadata file without its encryption, or null when the key is not known.</summary>
    private byte[]? ReadSystemEntry(Ps4Entry entry, MetaEntry meta)
    {
        if (!meta.Encrypted) return package.ReadEntry(entry);
        byte[] stored = new byte[(entry.Size + 15) & ~15L];
        for (int done = 0; done < stored.Length;)
        {
            int read = RandomAccess.Read(handle, stored.AsSpan(done), entry.Offset + done);
            if (read == 0) throw new EndOfStreamException();
            done += read;
        }
        try
        {
            byte[] data = passcode is not null ? Entry.Decrypt(stored, pkg.Header.content_id, passcode, meta) : meta.KeyIndex == 3 ? Entry.Decrypt(stored, pkg, meta) : [];
            return data.Length == 0 ? null : data[..(int)entry.Size];
        }
        catch (CryptographicException) { return null; }
    }

    private static IEnumerable<PfsReader.Dir> FoldersOf(PfsReader.Dir folder) => folder.children.OfType<PfsReader.Dir>().SelectMany(d => FoldersOf(d).Prepend(d));

    private static string NameOf(PfsReader.Node node)
    {
        const string root = "/uroot/";
        string name = node.FullName;
        return name.StartsWith(root, StringComparison.Ordinal) ? name[root.Length..] : name.TrimStart('/');
    }
}
