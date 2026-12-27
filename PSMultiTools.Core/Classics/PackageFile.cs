using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Classics;

/// <summary>A file for a PS4 package. The content is opened when it is written, so large files need no copy.</summary>
public sealed class PackageFile
{
    private readonly Func<Stream> open;

    private PackageFile(string path, long size, string? sourceFile, Func<Stream> open) => (Path, Size, SourceFile, this.open) = (path, size, sourceFile, open);

    /// <summary>Path in the package, for example "sce_sys/param.sfo".</summary>
    public string Path { get; }

    public long Size { get; }

    /// <summary>The file on this computer that has exactly this content, or null when the content is created while writing.</summary>
    public string? SourceFile { get; }

    public static PackageFile FromDisk(string path, string file)
        => new(path, ByteSize.OfFile(file), file, () => new FileStream(file, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 16, FileOptions.SequentialScan));

    public static PackageFile FromBytes(string path, byte[] data) => new(path, data.Length, null, () => new MemoryStream(data, writable: false));

    public static PackageFile FromStream(string path, long size, Func<Stream> open) => new(path, size, null, open);

    public Stream Open() => open();

    /// <summary>
    /// True for files that a package may hold in compressed form. Programs, modules and system files are always stored as they are.
    /// </summary>
    public bool CanBeCompressed()
    {
        if (Size == 0 || Path == "eboot.bin" || Path.StartsWith("sce_sys/", StringComparison.Ordinal) || Path.StartsWith("sce_module/", StringComparison.Ordinal)) return false;
        using var content = Open();
        Span<byte> magic = stackalloc byte[4];
        return content.ReadAtLeast(magic, 4, throwOnEndOfStream: false) < 4 || ((ReadOnlySpan<byte>)magic).U32Be(0) is not (0x7F454C46 or 0x4F153D1D);
    }
}
