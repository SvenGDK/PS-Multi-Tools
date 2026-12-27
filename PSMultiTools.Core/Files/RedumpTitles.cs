using System.Globalization;
using System.Net;
using System.Text.RegularExpressions;
using PSMultiTools.Core.App;

namespace PSMultiTools.Core.Files;

/// <summary>Names of PS3 discs in the form of the Redump database, "Title (Region) (En,Fr,De)", from the table dkeydb.html in the Tools folder.</summary>
public static partial class RedumpTitles
{
    private const string FileName = "dkeydb.html";
    private static readonly Lock Gate = new();
    private static (string Path, DateTime Time, Dictionary<string, List<Row>> Rows)? loaded;

    /// <summary>Where the table has to be.</summary>
    public static string File => AppPaths.Tool(FileName);

    /// <summary>Name of a disc, or null when the table does not know it.</summary>
    /// <param name="id">For example BLES01017.</param>
    /// <param name="size">Size of the image, 0 when unknown. It tells several versions of one disc apart.</param>
    /// <param name="version">Version of the disc, for example 01.00.</param>
    public static string? Find(string id, long size = 0, string version = "")
    {
        if (!Load().TryGetValue(id.Replace("-", "", StringComparison.Ordinal).ToUpperInvariant(), out var rows)) return null;
        string wanted = "v" + version.TrimStart('0');
        if (wanted.StartsWith("v.", StringComparison.Ordinal)) wanted = "v0" + wanted[1..];
        var row = rows.Find(r => size > 0 && r.Size == size) ?? rows.Find(r => version.Length > 0 && r.Details.Contains(wanted, StringComparison.Ordinal)) ?? rows[0];
        return row.Title;
    }

    private static Dictionary<string, List<Row>> Load()
    {
        lock (Gate)
        {
            string path = File;
            var info = new FileInfo(path);
            if (!info.Exists) return [];
            if (loaded is { } table && table.Path == path && table.Time == info.LastWriteTimeUtc) return table.Rows;
            var rows = new Dictionary<string, List<Row>>();
            foreach (Match match in TableRow().Matches(System.IO.File.ReadAllText(path)))
            {
                string id = match.Groups["id"].Value, title = WebUtility.HtmlDecode(match.Groups["title"].Value).Trim();
                if (title.EndsWith(".iso", StringComparison.OrdinalIgnoreCase)) title = title[..^4];
                if (id.Length == 0 || title.Length == 0) continue;
                long.TryParse(match.Groups["size"].Value, NumberStyles.AllowThousands, CultureInfo.InvariantCulture, out long size);
                if (!rows.TryGetValue(id, out var list)) rows[id] = list = [];
                list.Add(new Row(title, size, match.Groups["details"].Value));
            }
            loaded = (path, info.LastWriteTimeUtc, rows);
            return rows;
        }
    }

    private sealed record Row(string Title, long Size, string Details);

    /// <summary>The cells are nested in this file because their end tags stand at the end of the row.</summary>
    [GeneratedRegex("""<a href="[^"]*"(?: title="(?<details>[^"]*)")?>\s*(?<id>[A-Za-z0-9]*)\s*</a>\s*(?:</td>\s*)?<td>\s*(?<title>[^<]*?)\s*(?:</td>\s*)?<td>\s*(?<size>[\d,]*)""")]
    private static partial Regex TableRow();
}
