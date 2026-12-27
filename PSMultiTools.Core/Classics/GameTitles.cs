using System.Collections.Concurrent;
using System.Globalization;
using System.Numerics;
using System.Text;
using PSMultiTools.Core.App;

namespace PSMultiTools.Core.Classics;

/// <summary>Titles of PS1 and PS2 games and LibCrypt values from the text files in the Tools folder. A missing file counts as empty.</summary>
public static class GameTitles
{
    private const string Ps1File = "ps1ids.txt", Ps2File = "ps2ids.txt", LibCryptFile = "libcrypt.txt";
    private static readonly ConcurrentDictionary<string, (DateTime Time, Dictionary<string, string> Lines)> Loaded = new();

    /// <summary>Title of a PS1 game by its id "SLUS-01234", or null.</summary>
    public static string? Ps1(string id) => Find(Ps1File, ';', id);

    /// <summary>Title of a PS2 game by its id "SLUS-20002", or null.</summary>
    public static string? Ps2(string id) => Find(Ps2File, ';', id);

    /// <summary>
    /// The value that a PS1 game with LibCrypt expects from its disc, or null. Values without exactly eight set bits are wrong entries: the emulator refuses them.
    /// </summary>
    public static ushort? LibCrypt(string id) => Find(LibCryptFile, ' ', id) is { } text && ParseLibCrypt(text) is { } value ? value : null;

    /// <summary>Reads four hexadecimal digits. Null when the emulator would not accept the value.</summary>
    public static ushort? ParseLibCrypt(string text)
        => text.Trim().Length == 4 && ushort.TryParse(text.Trim(), NumberStyles.AllowHexSpecifier, CultureInfo.InvariantCulture, out ushort value) && BitOperations.PopCount(value) == 8 ? value : null;

    private static string? Find(string name, char separator, string id)
    {
        string path = AppPaths.Tool(name);
        var file = new FileInfo(path);
        if (!file.Exists) return null;
        if (!Loaded.TryGetValue(path, out var list) || list.Time != file.LastWriteTimeUtc) Loaded[path] = list = (file.LastWriteTimeUtc, Read(path, separator));
        return list.Lines.GetValueOrDefault(Key(id));
    }

    private static Dictionary<string, string> Read(string path, char separator)
    {
        var lines = new Dictionary<string, string>();
        // The PS2 list is an old Windows file, the PS1 list is UTF-8.
        byte[] data = File.ReadAllBytes(path);
        Encoding.RegisterProvider(CodePagesEncodingProvider.Instance);
        using var reader = new StreamReader(new MemoryStream(data), System.Text.Unicode.Utf8.IsValid(data) ? Encoding.UTF8 : Encoding.GetEncoding(1252));
        while (reader.ReadLine() is { } line)
        {
            int cut = line.IndexOf(separator);
            if (cut > 0 && line[(cut + 1)..].Trim() is { Length: > 0 } value) lines.TryAdd(Key(line[..cut]), value);
        }
        return lines;
    }

    /// <summary>The lists write ids in three ways: SLUS-01234, SLUS01234 and SLUS_012.34.</summary>
    private static string Key(string id) => new([.. id.Where(char.IsAsciiLetterOrDigit).Select(char.ToUpperInvariant)]);
}
