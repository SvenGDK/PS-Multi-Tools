using System.Buffers.Binary;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;

namespace PSMultiTools.Core.Ps5;

/// <summary>Kinds of files that payload loaders on a console accept, and the ports they listen on.</summary>
public static class PayloadFiles
{
    /// <summary>Port of the network loader for the PS2 emulator exploit. It expects a header in front of each file.</summary>
    public const int Mast1corePort = 9045;

    /// <summary>Port of the Remote JS loader of Y2JB.</summary>
    public const int Y2jbPort = 50000;

    private const int JarPort = 9025, LuaPort = 9026;
    private static readonly string[] Extensions = [".elf", ".bin", ".jar", ".js", ".lua"];

    public static bool IsPayload(string path) => FileNames.HasExtension(path, Extensions);

    /// <summary>The usual port for a file: JAR, JS and LUA have their own loaders, everything else goes to the payload port of the settings.</summary>
    public static int DefaultPort(string path, int payloadPort) => Path.GetExtension(path).ToLowerInvariant() switch
    {
        ".jar" => JarPort,
        ".js" => Y2jbPort,
        ".lua" => LuaPort,
        _ => payloadPort,
    };

    /// <summary>All payloads below a folder, newest first. Folders without access are left out.</summary>
    public static IReadOnlyList<FileInfo> Find(string folder, CancellationToken token)
    {
        var found = new List<FileInfo>();
        if (!Directory.Exists(folder)) return found;
        foreach (var file in FolderTree.Files(folder))
        {
            token.ThrowIfCancellationRequested();
            if (IsPayload(file.Name)) found.Add(file);
        }
        return [.. found.OrderByDescending(f => f.LastWriteTimeUtc)];
    }

    /// <summary>
    /// What the network loader of mast1c0re expects before the data: the magic number 0x0000EA6E and the size, both little-endian.
    /// </summary>
    public static byte[] Mast1coreHeader(long size)
    {
        byte[] header = new byte[12];
        BinaryPrimitives.WriteUInt32LittleEndian(header, 0xEA6E);
        BinaryPrimitives.WriteInt64LittleEndian(header.AsSpan(4), size);
        return header;
    }

    /// <summary>A hint for the user when a file does not look like the console can run it. Null when nothing is wrong.</summary>
    public static string? Warning(string path, ConsoleId console)
    {
        if (!FileNames.HasExtension(path, ".elf")) return null;
        using var file = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite);
        var head = file.ReadUpTo(0, 20).Bytes;
        if (head.Length < 20 || head.U32Be(0) != 0x7F454C46) return T("The file has the extension .elf but is not an ELF file.");
        // PS4 and PS5 use x86-64. A MIPS file is a program for the PS2 and belongs to mast1c0re.
        return head.U16Le(18) switch
        {
            0x3E => null,
            0x08 => T("This is a program for the PS2. Send it to the mast1c0re loader on port 9045."),
            _ => T($"This ELF file is not made for the {console}."),
        };
    }
}
