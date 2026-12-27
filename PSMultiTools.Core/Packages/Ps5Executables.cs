using System.Buffers.Binary;
using LibProsperoPkg.Content;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Packages;

/// <summary>What a file with the extension of a program is.</summary>
public enum Ps5ExecutableKind
{
    /// <summary>Data with an extension such as .bin.</summary>
    Other,

    /// <summary>Decrypted program or library of a PS4 or PS5. It can be changed and signed.</summary>
    Decrypted,

    /// <summary>ELF file made for something else, for example a payload.</summary>
    OtherElf,

    /// <summary>Signed by Sony or with a fake signature.</summary>
    Signed,
}

/// <summary>Programs and libraries in the folder of a PS5 app.</summary>
public static class Ps5Executables
{
    private static readonly string[] Extensions = [".prx", ".sprx", ".elf", ".self", ".bin"];

    public static Ps5ExecutableKind Identify(string path)
    {
        using var file = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read, 1);
        var head = file.ReadUpTo(0, 0x40).Bytes;
        if (head.Length < 4) return Ps5ExecutableKind.Other;
        if (BinaryPrimitives.ReadUInt32BigEndian(head) is 0x4F153D1D or 0x5414F5EE) return Ps5ExecutableKind.Signed;
        if (head.Length < 0x40 || !head.StartsWith("\u007FELF"u8)) return Ps5ExecutableKind.Other;
        // 64-bit file whose type is one of Sony's: program (FE00, FE10) or library (FE0C, FE18).
        return head[4] == 2 && head.U16Le(0x10) >= 0xFE00 ? Ps5ExecutableKind.Decrypted : Ps5ExecutableKind.OtherElf;
    }

    /// <summary>
    /// True for a program that starts from a package: a decrypted one, which gets its signature there, or one with a fake signature. The programs of the
    /// store are encrypted.
    /// </summary>
    public static bool CanStart(string path)
    {
        // The header has its size in 16 bits.
        const int LargestHeader = 0x10000;
        using var file = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read, 1);
        return ProsperoLaunchReadiness.InspectModule(path, file.ReadUpTo(0, LargestHeader)).WillRunOnDebugConsole;
    }

    /// <summary>All files with the extension of a program, sorted by path. Folders with the given names are left out.</summary>
    public static IReadOnlyList<string> Find(string folder, params ReadOnlySpan<string> withoutFolders)
    {
        var left = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (string name in withoutFolders) left.Add(name);
        return [.. FolderTree.Paths(folder)
            .Where(f => FileNames.HasExtension(f, Extensions) && !Path.GetRelativePath(folder, Path.GetDirectoryName(f)!).Split(Path.DirectorySeparatorChar).Any(left.Contains))
            .Order(StringComparer.OrdinalIgnoreCase)];
    }
}
