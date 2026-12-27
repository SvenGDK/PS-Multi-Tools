using System.Globalization;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Library;

/// <summary>Remembers title IDs that only the search in the complete image found. This search takes long and is needed once per file.</summary>
internal static class FoundIds
{
    private static readonly Lock Gate = new();

    private static string FileName => Path.Combine(AppPaths.CacheFolder("Library"), "found-ids.txt");

    /// <summary>The id of an unchanged file, or null.</summary>
    public static string? Get(string path)
    {
        string mark = MarkOf(path);
        lock (Gate) return Read().FirstOrDefault(l => l.EndsWith(mark, StringComparison.Ordinal)) is { } line ? line[..^mark.Length] : null;
    }

    public static void Add(string path, string id)
    {
        lock (Gate) OutputFile.WriteAllText(FileName, string.Concat(Read().Where(l => !l.EndsWith($"\t{path}", StringComparison.Ordinal)).Append(id + MarkOf(path)).Select(l => l + "\n")));
    }

    private static string[] Read() => File.Exists(FileName) ? File.ReadAllLines(FileName) : [];

    private static string MarkOf(string path)
    {
        var file = new FileInfo(path);
        return string.Create(CultureInfo.InvariantCulture, $"\t{file.Size}\t{file.LastWriteTimeUtc.Ticks}\t{path}");
    }
}
