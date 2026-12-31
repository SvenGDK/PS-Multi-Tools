using System.Text;
using DiscUtils.Iso9660;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Packages;

namespace PSMultiTools.Core.Formats;

/// <summary>Recognizes files by their content first and by their name second.</summary>
public static class FileInspector
{
    /// <summary>Kind of a file or folder. Never throws: files that cannot be read are unknown.</summary>
    public static FileKind Identify(string path)
    {
        try { return Directory.Exists(path) ? IdentifyFolder(path) : File.Exists(path) ? IdentifyFile(path) : FileKind.Unknown; }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or InvalidDataException) { return FileKind.Unknown; }
    }

    private static FileKind IdentifyFolder(string folder)
    {
        if (File.Exists(Path.Combine(folder, "sce_sys", "param.json"))) return FileKind.Ps5Folder;
        string system = Path.Combine(folder, "sce_sys", "param.sfo");
        if (File.Exists(system)) return Contains(system, "PCS") && !Contains(system, "CUSA") ? FileKind.VitaFolder : FileKind.Ps4Folder;
        if (File.Exists(Path.Combine(folder, "PS3_GAME", "PARAM.SFO")) || (File.Exists(Path.Combine(folder, "PARAM.SFO")) && Directory.Exists(Path.Combine(folder, "USRDIR")))) return FileKind.Ps3Folder;
        if (File.Exists(Path.Combine(folder, "PSP_GAME", "PARAM.SFO"))) return FileKind.PspFolder;
        // The folder with the parts, or the copy of a complete disc.
        if (Ps5DiscBackup.IsList(Path.Combine(folder, "app.json")) || (File.Exists(Path.Combine(folder, "bd", "param.json")) && Directory.Exists(Path.Combine(folder, "app")))) return FileKind.Ps5DiscBackup;
        return FileKind.OtherFolder;
    }

    private static FileKind IdentifyFile(string path)
    {
        string name = Path.GetFileName(path).ToLowerInvariant();
        string extension = Path.GetExtension(name);
        switch (name)
        {
            case "param.json": return FileKind.ParamJson;
            case "manifest.json": return FileKind.ManifestJson;
            case "app.json" when Ps5DiscBackup.IsList(path): return FileKind.Ps5DiscBackup;
        }

        using var file = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite);
        var head = file.ReadUpTo(0, 0x800).Bytes;
        if (head.Length < 4) return ByExtension(extension);

        switch (head.U32Be(0))
        {
            case 0x7F434E54: return IdentifyCnt(head);
            case 0x7F464948: return FileKind.Ps5Package;
            case 0x7F504B47: return IdentifyNpPackage(file, head);
            case 0x00505346: return FileKind.ParamSfo;
            case 0x00504250: return FileKind.Pbp;
            case 0x00505246 or 0x46525000: return FileKind.PspResource;
            case 0x52434F46: return FileKind.Resource;
            case 0x4349534F or 0x5A49534F: return FileKind.CompressedIso;
            case 0x7F454C46: return FileKind.Elf;
            case 0x42505331: return FileKind.BpsPatch;
            case 0x53434500: return FileKind.SignedElf;
            case 0x53434555: return FileKind.Ps3Update;
            case 0x4F153D1D: return IsUpdate(head, name) ? FileKind.Ps4Update : FileKind.SignedElf;
            case 0x5414F5EE: return IsUpdate(head, name) ? FileKind.Ps5Update : FileKind.SignedElf;
            case 0x534C4232: return head.IndexOf("PS5UPDATE"u8) >= 0 ? FileKind.Ps5Update : FileKind.Ps4Update;
            case 0x52494646: return IdentifyRiff(head);
        }
        if (head.StartsWith("PATCH"u8)) return FileKind.IpsPatch;
        if (head.StartsWith("Sony PS2 Memory Card Format"u8)) return FileKind.MemoryCard;
        if (head.Length >= 0x404 && head.Slice(0x400, 4).SequenceEqual("kHn "u8)) return FileKind.PopsImage;
        if (head.Length >= 16 && head[0] == 0 && head[11] == 0 && head.Slice(1, 10).IndexOfAnyExcept((byte)0xFF) < 0) return FileKind.RawImage;
        if (file.Length > 0x8006 && file.ReadAt(0x8001, 5).AsSpan().SequenceEqual("CD001"u8)) return IdentifyIso(file);
        if (file.Length > 0x106 && head.Length > 0x106 && head.Slice(0x101, 5).SequenceEqual("ustar"u8)) return FileKind.Tar;
        return ByExtension(extension);
    }

    /// <summary>Programs and updates share their header. Byte 8 is 1 for programs and 4 for updates.</summary>
    private static bool IsUpdate(ReadOnlySpan<byte> head, string name) => (head.Length > 8 && head[8] == 4) || name.EndsWith(".pup", StringComparison.Ordinal) || name.EndsWith(".pup.dec", StringComparison.Ordinal);

    private static FileKind ByExtension(string extension) => extension switch
    {
        ".cue" => FileKind.Cue,
        ".bin" or ".img" => FileKind.Payload,
        ".iso" => FileKind.OtherIso,
        ".jar" or ".lua" => FileKind.Payload,
        ".js" => FileKind.JavaScript,
        ".gp4" => FileKind.PkgProject4,
        ".gp5" => FileKind.PkgProject5,
        ".pup" => FileKind.Ps5Update,
        ".dec" => FileKind.Ps4Update,
        ".pnach" => FileKind.Pnach,
        ".raw" or ".cht" => FileKind.RawCheats,
        ".pak" => FileKind.PakArchive,
        ".star" => FileKind.StarArchive,
        ".tar" => FileKind.Tar,
        ".vm2" or ".mc2" or ".mcd" => FileKind.MemoryCard,
        ".ipa" or ".apk" => FileKind.MobileApp,
        ".zip" or ".7z" or ".rar" => FileKind.Archive,
        _ => FileKind.Unknown,
    };

    /// <summary>PS4 packages and the metadata packages of the PS5 share one container. The content type tells them apart: 0x1A to 0x1E on the PS4, 0x20 and more on the PS5.</summary>
    private static FileKind IdentifyCnt(ReadOnlySpan<byte> head) => head.Length >= 0x78 && head.U32Be(0x74) >= 0x20 ? FileKind.Ps5Package : FileKind.Ps4Package;

    /// <summary>PS3, PSP and PS Vita packages share one header. The content type in the metadata tells the console.</summary>
    private static FileKind IdentifyNpPackage(Stream file, ReadOnlySpan<byte> head)
    {
        if (head.Length < 0x14) return FileKind.Unknown;
        if (head.U16Be(6) == 1) return FileKind.Ps3Package;
        long offset = head.U32Be(8);
        uint count = Math.Min(head.U32Be(12), 64);
        for (uint i = 0; i < count && offset + 12 <= file.Length; i++)
        {
            var entry = file.ReadUpTo(offset, 12).Bytes;
            if (entry.Length < 12) break;
            if (entry.U32Be(0) == 2) return entry.U32Be(8) is >= 0x15 and <= 0x1F ? FileKind.VitaPackage : FileKind.PspPackage;
            offset += 8 + entry.U32Be(4);
        }
        return FileKind.PspPackage;
    }

    private static FileKind IdentifyRiff(ReadOnlySpan<byte> head)
    {
        if (head.Length < 0x30) return FileKind.Unknown;
        ushort format = head.U16Le(0x14);
        if (format == 0x0270) return FileKind.Atrac3;
        if (format != 0xFFFE || head.Length < 0x3C) return FileKind.Wave;
        return head.U32Le(0x2C) switch
        {
            0x47E142D2 => FileKind.Atrac9,
            0xE923AABF => FileKind.Atrac3,
            _ => FileKind.Wave,
        };
    }

    /// <summary>Looks at the files on the disc to tell PS1, PS2, PS3 and PSP images apart.</summary>
    private static FileKind IdentifyIso(Stream file)
    {
        try
        {
            using var disc = new CDReader(file, joliet: false);
            if (disc.FileExists("PS3_DISC.SFB") || disc.DirectoryExists("PS3_GAME")) return FileKind.Ps3Iso;
            if (disc.DirectoryExists("PSP_GAME") || disc.FileExists("UMD_DATA.BIN")) return FileKind.PspIso;
            if (!disc.FileExists("SYSTEM.CNF")) return FileKind.OtherIso;
            using var reader = new StreamReader(disc.OpenFile("SYSTEM.CNF", FileMode.Open));
            return reader.ReadToEnd().Contains("BOOT2", StringComparison.OrdinalIgnoreCase) ? FileKind.Ps2Iso : FileKind.Ps1Iso;
        }
        catch (Exception ex) when (ex is IOException or InvalidDataException or IndexOutOfRangeException or ArgumentException) { return FileKind.OtherIso; }
    }

    private static bool Contains(string path, string text) => ByteSize.OfFile(path) < 1 << 20 && File.ReadAllBytes(path).AsSpan().IndexOf(Encoding.ASCII.GetBytes(text)) >= 0;

    /// <summary>Readable name of a kind for messages.</summary>
    public static string Describe(FileKind kind) => kind switch
    {
        FileKind.Ps3Folder => T("PS3 game folder"),
        FileKind.PspFolder => T("PSP game folder"),
        FileKind.Ps4Folder => T("PS4 app folder"),
        FileKind.Ps5Folder => T("PS5 app folder"),
        FileKind.VitaFolder => T("PS Vita app folder"),
        FileKind.OtherFolder => T("Folder"),
        FileKind.Ps3Package => T("PS3 package"),
        FileKind.PspPackage => T("PSP package"),
        FileKind.VitaPackage => T("PS Vita package"),
        FileKind.Ps4Package => T("PS4 package"),
        FileKind.Ps5Package => T("PS5 package"),
        FileKind.ParamSfo => "PARAM.SFO",
        FileKind.ParamJson => "param.json",
        FileKind.ManifestJson => "manifest.json",
        FileKind.PkgProject4 => T("PS4 package project"),
        FileKind.PkgProject5 => T("PS5 package project"),
        FileKind.Cue => T("CUE sheet"),
        FileKind.RawImage => T("Raw CD image"),
        FileKind.PopsImage => T("POPS image (VCD)"),
        FileKind.Ps1Iso => T("PS1 disc image"),
        FileKind.Ps2Iso => T("PS2 disc image"),
        FileKind.Ps3Iso => T("PS3 disc image"),
        FileKind.PspIso => T("PSP disc image"),
        FileKind.OtherIso => T("Disc image"),
        FileKind.CompressedIso => T("Compressed disc image"),
        FileKind.Pbp => T("PBP package"),
        FileKind.Elf => T("ELF program"),
        FileKind.SignedElf => T("Signed program"),
        FileKind.Payload => T("Payload"),
        FileKind.JavaScript => T("JavaScript payload"),
        FileKind.PspResource => T("PSP or PS3 resource file (RCO)"),
        FileKind.Resource => T("PS Vita, PS4 or PS5 resource file (RCO)"),
        FileKind.Ps3Update => T("PS3 firmware"),
        FileKind.Ps4Update => T("PS4 firmware"),
        FileKind.Ps5Update => T("PS5 firmware"),
        FileKind.Ps5DiscBackup => T("PS5 disc backup"),
        FileKind.BpsPatch => T("BPS patch"),
        FileKind.IpsPatch => T("IPS patch"),
        FileKind.Atrac3 => T("ATRAC3 sound"),
        FileKind.Atrac9 => T("ATRAC9 sound"),
        FileKind.Wave => T("WAV sound"),
        FileKind.PakArchive => T("PAK archive"),
        FileKind.StarArchive => T("STAR package"),
        FileKind.Pnach => T("PNACH cheats"),
        FileKind.RawCheats => T("Cheat codes"),
        FileKind.MemoryCard => T("PS2 memory card"),
        FileKind.Tar => T("TAR archive"),
        FileKind.MobileApp => T("App for iPhone, iPad or Android"),
        FileKind.Archive => T("Archive"),
        _ => T("Unknown file"),
    };
}
