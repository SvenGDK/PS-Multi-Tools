using System.Globalization;
using HtmlAgilityPack;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Ps3;

/// <summary>A key that was found for a disc image.</summary>
/// <param name="Key">32 hex characters.</param>
/// <param name="Source">Where it comes from, for the user.</param>
public sealed record DiscKey(string Key, string Source);

/// <summary>One line of the key table.</summary>
public sealed record DiscKeyEntry(string TitleId, string Name, long Size, string Key);

/// <summary>
/// Reads the key of a PS3 disc from a text, from .dkey and .key files and from the key table that belongs to the program (Tools/dkeydb.html).
/// </summary>
public static class DiscKeys
{
    private const int KeyLength = 32;

    /// <summary>The key table: title ID, file name, size and key of known discs.</summary>
    public static string TableFile => AppPaths.Tool("dkeydb.html");

    /// <summary>The key without spaces in capital letters, or null when the text is no key.</summary>
    public static string? Parse(string text)
    {
        string key = string.Concat(text.Where(c => !char.IsWhiteSpace(c) && c is not '-'));
        return key.Length == KeyLength && key.All(char.IsAsciiHexDigit) ? key.ToUpperInvariant() : null;
    }

    /// <summary>Reads a .dkey file (32 hex characters as text) or a .key file (the same key as 16 bytes).</summary>
    public static string ReadFile(string path)
    {
        var info = new FileInfo(path);
        if (!info.Exists) throw new FileNotFoundException(null, path);
        if (info.Size > 4096) throw new UserException(T($"{info.Name} is too large for a key file."));
        byte[] data = File.ReadAllBytes(path);
        if (data.Length == KeyLength / 2) return Convert.ToHexString(data);
        string? line = System.Text.Encoding.UTF8.GetString(data).TrimStart('\uFEFF').Split('\n').Select(l => l.Trim()).FirstOrDefault(l => l.Length > 0);
        return (line is null ? null : Parse(line)) ?? throw new UserException(T($"{info.Name} has no disc key. A .dkey file starts with 32 hex characters."));
    }

    /// <summary>The key in a field of a form: typed directly or as path of a key file.</summary>
    public static string FromInput(string input)
    {
        input = input.Trim().Trim('"');
        if (input.Length == 0) throw new UserException(T("Enter the disc key. It has 32 hex characters."));
        if (Parse(input) is { } key) return key;
        if (File.Exists(input)) return ReadFile(input);
        throw new UserException(FileNames.HasExtension(input, ".dkey", ".key")
            ? T($"The key file {input} does not exist.") : T("This is not a disc key. A key has 32 characters from 0 to 9 and A to F."));
    }

    /// <summary>
    /// Searches the key of an image: a key file with the same name next to it or in the folder REDKEY, as ps3netsrv expects it, then the key table.
    /// Null when there is none.
    /// </summary>
    /// <param name="iso">Path of the image.</param>
    /// <param name="titleId">Title ID from PARAM.SFO.</param>
    /// <param name="size">Size of the complete image. Tells different releases of a game apart.</param>
    /// <param name="tableFile">The key table.</param>
    public static DiscKey? Find(string iso, string titleId, long size, string tableFile)
    {
        string folder = Path.GetDirectoryName(Path.GetFullPath(iso))!, name = Path.GetFileNameWithoutExtension(SplitFiles.JoinedName(iso));
        foreach (string place in new[] { folder, Path.Combine(Path.GetDirectoryName(folder) ?? folder, "REDKEY"), Path.Combine(folder, "REDKEY") })
            foreach (string extension in new[] { ".dkey", ".key" })
            {
                string file = Path.Combine(place, name + extension);
                if (!File.Exists(file)) continue;
                try { return new DiscKey(ReadFile(file), file); }
                catch (UserException) { /* Another file may have the key. */ }
            }

        if (titleId.Length == 0 || !File.Exists(tableFile)) return null;
        var entries = ReadTable(tableFile).Where(e => e.TitleId.Equals(titleId, StringComparison.OrdinalIgnoreCase)).ToList();
        var match = entries.Find(e => Path.GetFileNameWithoutExtension(e.Name).Equals(name, StringComparison.OrdinalIgnoreCase))
            ?? entries.Find(e => e.Size == size)
            ?? entries.FirstOrDefault();
        return match is null ? null : new DiscKey(match.Key, ListOf([Path.GetFileName(tableFile), match.Name]));
    }

    /// <summary>Lines of the key table with a valid key.</summary>
    public static IReadOnlyList<DiscKeyEntry> ReadTable(string file)
    {
        var html = new HtmlDocument();
        html.Load(file, System.Text.Encoding.UTF8);
        var list = new List<DiscKeyEntry>();
        foreach (var row in html.DocumentNode.Descendants("tr"))
        {
            // The cells are nested in some versions of the table, so only the own text of each cell counts.
            var cells = row.Descendants("td").Select(OwnText).ToList();
            if (cells.Count < 6 || Parse(cells[^1]) is not { } key) continue;
            _ = long.TryParse(cells[2].Replace(",", "", StringComparison.Ordinal), NumberStyles.None, CultureInfo.InvariantCulture, out long size);
            list.Add(new DiscKeyEntry(cells[0].Replace("-", "", StringComparison.Ordinal), cells[1], size, key));
        }
        return list;
    }

    private static string OwnText(HtmlNode cell)
        => HtmlEntity.DeEntitize(string.Concat(cell.ChildNodes.Where(n => n.Name is "#text" or "a").Select(n => n.InnerText))).Trim();
}
