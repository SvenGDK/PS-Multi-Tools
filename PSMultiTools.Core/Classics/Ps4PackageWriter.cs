using System.Globalization;
using System.IO.MemoryMappedFiles;
using System.Runtime.CompilerServices;
using System.Security.Cryptography;
using LibOrbisPkg.GP4;
using LibOrbisPkg.PFS;
using LibOrbisPkg.PKG;
using LibOrbisPkg.Util;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Classics;

/// <summary>
/// Writes an application package for PS4 consoles that accept fake packages. Built on LibOrbisPkg, with progress, cancellation and compression in addition.
/// </summary>
public sealed class Ps4PackageWriter
{
    /// <summary>The passcode of all fake packages.</summary>
    public const string Passcode = "00000000000000000000000000000000";

    private const int BlockSize = 0x10000;
    private readonly IReadOnlyList<PackageFile> files;
    private readonly string contentId;
    private readonly bool compress;
    private readonly List<(FSFile Node, PackageFile File)> nodes = [];
    private Operation progress;
    private long done;
    private bool isCounting;

    private Ps4PackageWriter(string contentId, IReadOnlyList<PackageFile> files, bool compress, Operation operation)
        => (this.contentId, this.files, this.compress, progress) = (contentId, files, compress, operation);

    /// <summary>Writes the package. The file only appears when it is complete.</summary>
    /// <param name="path">The package. An existing file is replaced.</param>
    /// <param name="contentId">36 characters, the same as in param.sfo.</param>
    /// <param name="files">All files with sce_sys/param.sfo.</param>
    /// <param name="compress">Stores blocks in compressed form when they get smaller. Needs space for a temporary file next to the package.</param>
    public static void Write(string path, string contentId, IReadOnlyList<PackageFile> files, bool compress, Operation operation)
    {
        if (contentId.Length != 36) throw new UserException(T($"The content ID {contentId} has {contentId.Length} instead of 36 characters."));
        var culture = CultureInfo.CurrentCulture;
        try
        {
            // The library writes dates with the calendar of the current culture.
            CultureInfo.CurrentCulture = CultureInfo.InvariantCulture;
            new Ps4PackageWriter(contentId, files, compress, operation).Write(path, operation);
        }
        finally { CultureInfo.CurrentCulture = culture; }
    }

    private long TotalSize => Math.Max(1, files.Sum(f => f.Size));

    private void Write(string path, Operation operation)
    {
        operation.Begin(T("Preparing the package"));
        var properties = new PkgProperties { VolumeType = VolumeType.pkg_ps4_app, ContentId = contentId, Passcode = Passcode, TimeStamp = DateTime.UtcNow, RootDir = BuildTree() };
        var inner = new PfsBuilder(PfsProperties.MakeInnerPFSProps(properties));
        var builder = new PkgBuilder(properties);
        InnerImage(builder) = inner;
        Logger(builder) = static _ => { };

        void Step(string line)
        {
            operation.ThrowIfCancelled();
            if (line.StartsWith("Signing", StringComparison.Ordinal)) operation.Begin(T("Signing the image"));
            else if (line.StartsWith("Encrypting", StringComparison.Ordinal)) operation.Begin(T("Encrypting the image"));
        }

        var outerProperties = PfsProperties.MakeOuterPFSProps(properties, inner, Crypto.ComputeKeys(contentId, Passcode, 1));
        using var image = compress ? CompressImage(path, inner, operation.Part(0, 0.6)) : null;
        if (image is not null) outerProperties.root.Files[0] = new CompressedImage(target => CopyImage(image, target), inner.CalculatePfsSize(), image.Length) { Parent = outerProperties.root };
        var outer = new PfsBuilder(outerProperties, Step);
        builder.BuildPkg(outer.CalculatePfsSize());
        var package = Package(builder);
        var header = package.Header;
        long total = (long)header.package_size;

        using var output = new OutputFile(path, total);
        output.Stream.SetLength(total);
        using (var map = MemoryMappedFile.CreateFromFile(output.Stream, null, 0, MemoryMappedFileAccess.ReadWrite, HandleInheritability.None, leaveOpen: true))
        {
            (progress, done, isCounting) = (operation.Part(image is null ? 0 : 0.6, 0.8), 0, true);
            outer.WriteImage(map, (long)header.pfs_image_offset);
            isCounting = false;
            HashBlocks(package, map, total, operation.Part(0.9, 1));
            operation.Begin(T("Finishing the package"));
            using var view = map.CreateViewStream(0, total, MemoryMappedFileAccess.ReadWrite);
            Finish(builder, view);
        }
        operation.ThrowIfCancelled();
        output.Commit();
    }

    private FSDir BuildTree()
    {
        var root = new FSDir();
        foreach (var file in files)
        {
            var folder = root;
            string[] parts = file.Path.Split('/');
            foreach (string name in parts[..^1])
            {
                var next = folder.Dirs.Find(d => d.name == name);
                if (next is null) folder.Dirs.Add(next = new FSDir { name = name, Parent = folder });
                folder = next;
            }
            var node = new FSFile(target => Copy(file, target), parts[^1], file.Size) { Parent = folder };
            folder.Files.Add(node);
            nodes.Add((node, file));
        }
        return root;
    }

    /// <summary>Writes one file into the image. The library calls it again for system files, which are not counted then.</summary>
    private void Copy(PackageFile file, Stream target)
    {
        using var source = file.Open();
        if (!isCounting) { source.CopyBytesTo(target, file.Size, Operation.None); return; }
        source.CopyBytesTo(target, file.Size, progress, done, TotalSize, T($"Adding {Path.GetFileName(file.Path)}"));
        done += file.Size;
    }

    /// <summary>Compresses the inner image into a temporary file, because its size has to be known before the package can be written.</summary>
    private FileStream CompressImage(string path, PfsBuilder inner, Operation operation)
    {
        string folder = Path.GetDirectoryName(Path.GetFullPath(path))!, temporary = Path.Combine(folder, $".{Path.GetFileName(path)}.{Guid.NewGuid():N}.image");
        Folders.Create(folder);
        var file = new FileStream(temporary, FileMode.CreateNew, FileAccess.ReadWrite, FileShare.None, 1 << 20, FileOptions.DeleteOnClose);
        try
        {
            long size = inner.CalculatePfsSize();
            bool[] isPlain = new bool[size / BlockSize];
            // System files such as icon0.png are stored in the package itself and have no place in the image.
            foreach (var (node, source) in nodes.Where(n => n.Node.ino is not null))
            {
                // Files that take part carry this flag in packages of the original tool.
                if (source.CanBeCompressed()) node.ino.Flags |= InodeFlags.unk4;
                else Array.Fill(isPlain, true, node.ino.StartBlock, (int)node.ino.Blocks);
            }
            (progress, done, isCounting) = (operation, 0, true);
            using var target = new CompressedImageStream(file, size, block => !isPlain[block], operation);
            inner.WriteImage(target);
            target.Finish();
            isCounting = false;
            return file;
        }
        catch
        {
            file.Dispose();
            throw;
        }
    }

    private void CopyImage(Stream image, Stream target)
    {
        image.Position = 0;
        image.CopyBytesTo(target, image.Length, progress, 0, image.Length, T("Writing the image"));
    }

    /// <summary>The console checks parts of a package while it is installed. For this it needs four bytes of the SHA-256 of each 64 KB.</summary>
    private static void HashBlocks(Pkg package, MemoryMappedFile map, long total, Operation operation)
    {
        byte[] hashes = package.ChunkSha.FileData;
        int first = (int)(package.Header.pfs_image_offset / BlockSize), last = (int)(total / BlockSize), finished = 0;
        operation.Report(0, 1, T("Calculating checksums"));
        using var view = map.CreateViewAccessor(0, total, MemoryMappedFileAccess.Read);
        for (int start = first; start < last; start += 1024)
        {
            Parallel.For(start, Math.Min(last, start + 1024), static () => new byte[BlockSize], (block, _, buffer) =>
            {
                view.ReadArray((long)block * BlockSize, buffer, 0, BlockSize);
                SHA256.HashData(buffer).AsSpan(0, 4).CopyTo(hashes.AsSpan(block * 4));
                return buffer;
            }, static _ => { });
            operation.Report(finished += 1024, last - first);
        }
    }

    /// <summary>The compressed image as a file of the outer file system. It has two sizes.</summary>
    private sealed class CompressedImage : FSFile
    {
        public CompressedImage(Action<Stream> write, long plainSize, long size) : base(write, "pfs_image.dat", size) => (CompressedSize, Compress) = (plainSize, true);

        /// <summary>The library uses this name for the size after unpacking.</summary>
        public override long CompressedSize { get; }
    }

    // PkgBuilder has no progress, no cancellation and no place for a compressed image. Its steps are called one by one instead.
    [UnsafeAccessor(UnsafeAccessorKind.Field, Name = "innerPfs")]
    private static extern ref PfsBuilder InnerImage(PkgBuilder builder);

    [UnsafeAccessor(UnsafeAccessorKind.Field, Name = "pkg")]
    private static extern ref Pkg Package(PkgBuilder builder);

    [UnsafeAccessor(UnsafeAccessorKind.Field, Name = "Logger")]
    private static extern ref Action<string> Logger(PkgBuilder builder);

    [UnsafeAccessor(UnsafeAccessorKind.Method, Name = "FinishPkg")]
    private static extern void Finish(PkgBuilder builder, Stream package);
}
