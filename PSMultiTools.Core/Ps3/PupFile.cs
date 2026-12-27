using System.Globalization;
using PSMultiTools.Core.Archives;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Ps3;

/// <summary>A file in a firmware file.</summary>
/// <param name="Id">Number that tells what the file is.</param>
/// <param name="Name">Usual name, or the number with the ending .bin.</param>
/// <param name="Offset">Position in the firmware file.</param>
/// <param name="Size">Size in bytes.</param>
public sealed record PupEntry(ulong Id, string Name, long Offset, long Size);

/// <summary>PS3 firmware file (PS3UPDAT.PUP): a plain list of files. The packages inside are encrypted and stay as they are.</summary>
public sealed class PupFile : IDisposable
{
    private const int MaxEntries = 1024;
    private readonly FileStream file;

    private PupFile(FileStream file)
    {
        this.file = file;
        var head = file.ReadUpTo(0, 0x30).Bytes;
        if (head.Length < 0x30 || !head.StartsWith("SCEUF\0\0\0"u8)) throw new UserException(T($"{Path.GetFileName(file.Name)} is not a PS3 firmware file."));
        PackageVersion = head.U64Be(8);
        ImageVersion = head.U64Be(16);
        ulong count = head.U64Be(24);
        if (count is 0 or > MaxEntries || 0x30 + ((long)count * 0x20) > file.Length) throw Damaged();
        var table = file.ReadAt(0x30, (int)count * 0x20).Bytes;
        for (int i = 0; i < (int)count; i++)
        {
            var entry = table[(i * 0x20)..];
            ulong id = entry.U64Be(0), offset = entry.U64Be(8), size = entry.U64Be(16);
            if (offset > (ulong)file.Length || size > (ulong)file.Length - offset) throw Damaged();
            entries.Add(new PupEntry(id, NameOf(id), (long)offset, (long)size));
        }
    }

    private readonly List<PupEntry> entries = [];

    public ulong PackageVersion { get; }

    /// <summary>Build number.</summary>
    public ulong ImageVersion { get; }

    public IReadOnlyList<PupEntry> Entries => entries;

    /// <summary>Text of version.txt, for example "4.92", or "".</summary>
    public string Version
    {
        get
        {
            if (entries.Find(e => e.Id == 0x100) is not { Size: > 0 and < 256 } version) return "";
            return System.Text.Encoding.ASCII.GetString(file.ReadAt(version.Offset, (int)version.Size)).Split('\n')[0].Trim('\0', ' ', '\r');
        }
    }

    public static PupFile Open(string path)
    {
        var file = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite, 1 << 16);
        try { return new PupFile(file); }
        catch { file.Dispose(); throw; }
    }

    /// <summary>Writes all files into a folder.</summary>
    /// <param name="targetFolder">The folder, it is created when missing.</param>
    /// <param name="unpackArchives">Also extracts the TAR archives into folders with their name.</param>
    /// <param name="operation">Progress, log and cancellation.</param>
    public void Unpack(string targetFolder, bool unpackArchives, Operation operation)
    {
        long total = entries.Sum(e => e.Size), done = 0;
        Folders.Create(targetFolder);
        DiskSpace.Require(targetFolder, unpackArchives ? total * 2 : total);
        var copying = unpackArchives ? operation.Part(0, 0.6) : operation;
        foreach (var entry in entries)
        {
            using var output = new OutputFile(Path.Combine(targetFolder, entry.Name));
            file.Position = entry.Offset;
            file.CopyBytesTo(output.Stream, entry.Size, copying, done, Math.Max(1, total), T($"Unpacking {entry.Name}"));
            output.Commit();
            operation.Log(string.Create(CultureInfo.InvariantCulture, $"{entry.Id:x3}  {entry.Name}, {ByteSize.Format(entry.Size)}"));
            done += entry.Size;
        }
        if (!unpackArchives) return;
        var archives = entries.Where(e => FileNames.HasExtension(e.Name, ".tar") && e.Size > 0).ToList();
        for (int i = 0; i < archives.Count; i++)
        {
            string archive = Path.Combine(targetFolder, archives[i].Name), folder = Path.Combine(targetFolder, Path.GetFileNameWithoutExtension(archive));
            int files = ArchiveExtractor.Extract(archive, folder, operation.Part(0.6 + (0.4 * i / archives.Count), 0.6 + (0.4 * (i + 1) / archives.Count)));
            operation.Log(T(files, $"{archives[i].Name}: {files} file extracted into the folder {Path.GetFileName(folder)}", $"{archives[i].Name}: {files} files extracted into the folder {Path.GetFileName(folder)}"));
        }
    }

    public void Dispose() => file.Dispose();

    private static string NameOf(ulong id) => id switch
    {
        0x100 => "version.txt",
        0x101 => "license.txt",
        0x102 => "promo_flags.txt",
        0x103 => "update_flags.txt",
        0x104 => "patch_build.txt",
        0x200 => "ps3swu.self",
        0x201 => "vsh.tar",
        0x202 => "dots.txt",
        0x203 => "patch_data.pkg",
        0x300 => "update_files.tar",
        0x501 => "spkg_hdr.tar",
        0x601 => "ps3swu2.self",
        _ => string.Create(CultureInfo.InvariantCulture, $"{id:x}.bin"),
    };

    private static UserException Damaged() => new(T("The firmware file is damaged or incomplete."));
}
