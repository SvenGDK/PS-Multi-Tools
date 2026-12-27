using System.Text;
using System.Text.RegularExpressions;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Discs;

namespace PSMultiTools.Core.Library;

/// <summary>
/// Titles of PS1 and PS2 games by their id, from the lists ps1ids.txt and ps2ids.txt in the Tools folder. Without the lists there are no titles.
/// </summary>
public static partial class Ps1Ps2Titles
{
    private static readonly Lock Gate = new();
    private static readonly Dictionary<string, (DateTime Time, Dictionary<string, string> Titles)> Lists = [];

    /// <summary>Path of the title list of a console.</summary>
    /// <param name="console">PS1 or PS2.</param>
    public static string ListOf(ConsoleId console) => AppPaths.Tool(console == ConsoleId.PS1 ? "ps1ids.txt" : "ps2ids.txt");

    /// <summary>Title of a game, for example for "SLUS-00594". Null when it is not in the list.</summary>
    public static string? Find(ConsoleId console, string id) => Find(ListOf(console), ';', id);

    /// <summary>The LibCrypt value of a protected PS1 game as four hex digits. Null when the game is not protected.</summary>
    public static string? LibCryptOf(string id) => Find(AppPaths.Tool("libcrypt.txt"), ' ', id);

    /// <summary>"Name [Disc1of2] [The Best]" becomes "Name (Disc 1 of 2)".</summary>
    internal static string Tidy(string title)
    {
        title = Disc().Replace(title, " (Disc $1 of $2)");
        return Spaces().Replace(Note().Replace(title, ""), " ").Trim();
    }

    private static string? Find(string list, char separator, string id)
    {
        if (DiscIds.Normalize(id) is not { } key) return null;
        return Load(list, separator).GetValueOrDefault(key) is { } value ? (separator == ';' ? Tidy(value) : value) : null;
    }

    /// <summary>Every list is read once, and again when the file changes.</summary>
    private static Dictionary<string, string> Load(string path, char separator)
    {
        var info = new FileInfo(path);
        if (!info.Exists) return [];
        lock (Gate)
        {
            if (Lists.TryGetValue(path, out var known) && known.Time == info.LastWriteTimeUtc) return known.Titles;
            var titles = new Dictionary<string, string>();
            foreach (string line in ReadText(path).Split('\n'))
            {
                int cut = line.IndexOf(separator);
                // The first line of an id counts.
                if (cut > 0 && DiscIds.Normalize(line[..cut]) is { } id && line[(cut + 1)..].Trim() is { Length: > 0 } title) titles.TryAdd(id, title);
            }
            Lists[path] = (info.LastWriteTimeUtc, titles);
            return titles;
        }
    }

    /// <summary>One list is UTF-8, the other uses the old Windows code page.</summary>
    private static string ReadText(string path)
    {
        byte[] data = File.ReadAllBytes(path);
        if (System.Text.Unicode.Utf8.IsValid(data)) return Encoding.UTF8.GetString(data);
        Encoding.RegisterProvider(CodePagesEncodingProvider.Instance);
        return Encoding.GetEncoding(1252).GetString(data);
    }

    [GeneratedRegex(@"\s*\[Disc\s*(\d+)\s*of\s*(\d+)\]", RegexOptions.IgnoreCase)]
    private static partial Regex Disc();

    [GeneratedRegex(@"\s*\[[^\]]*\]")]
    private static partial Regex Note();

    [GeneratedRegex(@"\s{2,}")]
    private static partial Regex Spaces();
}
