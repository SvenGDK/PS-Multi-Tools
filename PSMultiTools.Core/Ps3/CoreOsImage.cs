using System.Buffers.Binary;
using System.Globalization;
using System.Text;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Ps3;

/// <summary>A file in a CoreOS image.</summary>
public sealed record CoreOsEntry(string Name, long Offset, long Size);

/// <summary>
/// Decrypted CoreOS image of the PS3 firmware (CORE_OS_PACKAGE): the list of system programs that are written to the flash memory.
/// </summary>
public sealed class CoreOsImage
{
    private const int HeaderSize = 0x10;
    private const int EntrySize = 0x30;
    private const int NameSize = 0x20;
    private const int Alignment = 0x80;
    private const int MaxEntries = 255;

    /// <summary>Order of the files in firmware images. The console finds them by name, but the first places are fixed.</summary>
    private static readonly string[] UsualOrder =
    [
        "creserved_0", "sdk_version", "lv1ldr", "lv2ldr", "isoldr", "appldr", "spu_pkg_rvk_verifier.self", "spu_token_processor.self", "spu_utoken_processor.self", "sc_iso.self",
        "aim_spu_module.self", "spp_verifier.self", "mc_iso_spu_module.self", "me_iso_spu_module.self", "sv_iso_spu_module.self", "sb_iso_spu_module.self", "me_iso_for_ps2emu.self",
        "sv_iso_for_ps2emu.self", "default.spp", "lv1.self", "lv0", "lv0.2", "lv2_kernel.self", "eurus_fw.bin", "emer_init.self", "hdd_copy.self", "manu_info_spu_module.self",
        "prog.srvk", "pkg.srvk",
    ];

    private CoreOsImage(uint version, long imageSize, long fileSize, IReadOnlyList<CoreOsEntry> entries)
        => (Version, ImageSize, FileSize, Entries) = (version, imageSize, fileSize, entries);

    public uint Version { get; }

    /// <summary>Size the header states.</summary>
    public long ImageSize { get; }

    public long FileSize { get; }

    public IReadOnlyList<CoreOsEntry> Entries { get; }

    public static CoreOsImage Load(string path)
    {
        using var file = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite);
        return Read(file, Path.GetFileName(path));
    }

    /// <summary>Unpacks all files into a folder.</summary>
    public static CoreOsImage Unpack(string path, string targetFolder, Operation operation)
    {
        using var file = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite);
        var image = Read(file, Path.GetFileName(path));
        long total = Math.Max(1, image.Entries.Sum(e => e.Size)), done = 0;
        Folders.Create(targetFolder);
        DiskSpace.Require(targetFolder, total);
        foreach (var entry in image.Entries)
        {
            using var output = new OutputFile(FileNames.CombineInside(targetFolder, entry.Name));
            file.Position = entry.Offset;
            file.CopyBytesTo(output.Stream, entry.Size, operation, done, total, T($"Unpacking {entry.Name}"));
            output.Commit();
            operation.Log(Describe(entry));
            done += entry.Size;
        }
        return image;
    }

    /// <summary>
    /// Packs the files of a folder into an image. With the original image all files keep their place as far as possible and the new image keeps its size.
    /// </summary>
    /// <param name="folder">Folder with the unpacked files.</param>
    /// <param name="target">The new image.</param>
    /// <param name="original">The image the files come from, or null to use the usual order.</param>
    /// <param name="operation">Progress, log and cancellation.</param>
    public static CoreOsImage Pack(string folder, string target, string? original, Operation operation)
    {
        var files = new DirectoryInfo(folder).GetFiles().OrderBy(f => f.Name, StringComparer.Ordinal).ToList();
        if (files.Count == 0) throw new UserException(T($"The folder {folder} has no files."));
        if (files.Count > MaxEntries) throw new UserException(T(files.Count, $"The folder has {files.Count} file. An image can hold at most {MaxEntries}.", $"The folder has {files.Count} files. An image can hold at most {MaxEntries}."));
        if (files.Find(f => Encoding.UTF8.GetByteCount(f.Name) > NameSize) is { } tooLong)
            throw new UserException(T($"The name {tooLong.Name} is too long. At most {NameSize} characters are possible."));

        var before = original is null ? null : Load(original);
        var order = before?.Entries.Select(e => e.Name).ToList() ?? [.. UsualOrder];
        if (before is not null)
            foreach (string missing in order.Where(n => !files.Exists(f => f.Name == n))) operation.Log(T($"{missing} is in the original image, but not in the folder."));
        files = [.. files.OrderBy(f => order.IndexOf(f.Name) is >= 0 and var i ? i : int.MaxValue)];

        int head = HeaderSize + (files.Count * EntrySize);
        var entries = new List<CoreOsEntry>();
        long next = head;
        foreach (var file in files)
        {
            // Some programs start at a multiple of 128, so a file that moves keeps this.
            long wanted = before?.Entries.FirstOrDefault(e => e.Name == file.Name)?.Offset ?? 0;
            long alignment = wanted == 0 ? Alignment : Math.Min(wanted & -wanted, Alignment);
            long offset = Math.Max(wanted, (next + alignment - 1) / alignment * alignment);
            entries.Add(new CoreOsEntry(file.Name, offset, file.Size));
            next = offset + file.Size;
        }
        long end = entries[^1].Offset + entries[^1].Size;
        if (before is not null && end > before.FileSize)
            operation.Log(T($"The new image is {ByteSize.Format(end - before.FileSize)} larger than the original. It may not fit into the flash memory of the console."));
        long size = Math.Max(end, before?.FileSize ?? 0), imageSize = before is not null && end <= before.FileSize ? before.ImageSize : size;

        using var output = new OutputFile(target, size);
        byte[] header = new byte[head];
        BinaryPrimitives.WriteUInt32BigEndian(header, before?.Version ?? 1);
        BinaryPrimitives.WriteInt32BigEndian(header.AsSpan(4), entries.Count);
        BinaryPrimitives.WriteInt64BigEndian(header.AsSpan(8), imageSize);
        for (int i = 0; i < entries.Count; i++)
        {
            var entry = header.AsSpan(HeaderSize + (i * EntrySize), EntrySize);
            BinaryPrimitives.WriteInt64BigEndian(entry, entries[i].Offset);
            BinaryPrimitives.WriteInt64BigEndian(entry[8..], entries[i].Size);
            Encoding.UTF8.GetBytes(entries[i].Name, entry[16..]);
        }
        output.Stream.Write(header);
        for (int i = 0; i < files.Count; i++)
        {
            using var source = files[i].OpenRead();
            output.Stream.WriteZeros(entries[i].Offset - output.Stream.Position);
            source.CopyBytesTo(output.Stream, entries[i].Size, operation, entries[i].Offset, size, T($"Packing {files[i].Name}"));
            operation.Log(Describe(entries[i]));
        }
        output.Stream.WriteZeros(size - output.Stream.Position);
        output.Commit();
        return new CoreOsImage(before?.Version ?? 1, imageSize, size, entries);
    }

    public static string Describe(CoreOsEntry entry) => string.Create(CultureInfo.InvariantCulture, $"{entry.Offset:x8}  {entry.Size,9}  {entry.Name}");

    private static CoreOsImage Read(Stream file, string name)
    {
        var head = file.ReadUpTo(0, HeaderSize).Bytes;
        // The image has no signature. An encrypted package would give numbers that make no sense.
        if (head.Length < HeaderSize || head.U32Be(0) is 0 or > 0xFF || head.U32Be(4) is 0 or > MaxEntries) throw NotAnImage(name);
        int count = (int)head.U32Be(4);
        if (HeaderSize + ((long)count * EntrySize) > file.Length) throw NotAnImage(name);
        var table = file.ReadAt(HeaderSize, count * EntrySize).Bytes;
        var entries = new List<CoreOsEntry>();
        for (int i = 0; i < count; i++)
        {
            var entry = table.Slice(i * EntrySize, EntrySize);
            ulong offset = entry.U64Be(0), size = entry.U64Be(8);
            string fileName = entry.ZeroTerminated(16, NameSize);
            // Unused places have no name or no position.
            if (offset == 0 || fileName.Length == 0) continue;
            if (offset > (ulong)file.Length || size > (ulong)file.Length - offset || fileName.Any(char.IsControl)) throw NotAnImage(name);
            entries.Add(new CoreOsEntry(fileName, (long)offset, (long)size));
        }
        return new CoreOsImage(head.U32Be(0), (long)Math.Min(head.U64Be(8), long.MaxValue), file.Length, entries);
    }

    private static UserException NotAnImage(string name) => new(T($"{name} is not a decrypted CoreOS image. Decrypt CORE_OS_PACKAGE.pkg first."));
}
