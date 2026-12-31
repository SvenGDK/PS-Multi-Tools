using System.Text;
using System.Text.RegularExpressions;
using PSMultiTools.Core.Discs;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Packages;

namespace PSMultiTools.Core.Files;

/// <summary>Knows which files belong together and how their names are built.</summary>
internal static partial class RenameFiles
{
    /// <summary>Files next to a disc image that are found by its name.</summary>
    private static readonly string[] CompanionExtensions = [".jpg", ".jpeg", ".png", ".webp", ".key", ".dkey", ".ird", ".sbi", ".cu2", ".toc", ".lsd", ".sub", ".ccd", ".img", ".mds", ".md5", ".sha1", ".sfv", ".txt", ".nfo", ".xml"];

    public static StringComparer PathComparer { get; } = OperatingSystem.IsWindows() || OperatingSystem.IsMacOS() ? StringComparer.OrdinalIgnoreCase : StringComparer.Ordinal;

    /// <summary>The name of a split file without its number, for example "Game" of "Game_0.pkg" and "Game.iso.0". Null for other names.</summary>
    public static string? StemOfPart(string name) => SplitPart().Match(name) is { Success: true } part ? name[..part.Index] : null;

    /// <summary>
    /// The files of a split package or image that <paramref name="path"/> is a part of. Empty when it stands alone: "Update_2.pkg" without "Update_0.pkg" is a normal file.
    /// </summary>
    public static IReadOnlyList<string> PartsOf(string path, IEnumerable<string> filesOfFolder)
    {
        string name = Path.GetFileName(path);
        bool isPackage = name.EndsWith(".pkg", StringComparison.OrdinalIgnoreCase);
        if (StemOfPart(name) is { } stem)
        {
            var parts = filesOfFolder.Where(f => StemOfPart(Path.GetFileName(f)) is { } other && other.Equals(stem, StringComparison.OrdinalIgnoreCase) && f.EndsWith(".pkg", StringComparison.OrdinalIgnoreCase) == isPackage)
                .Order(StringComparer.OrdinalIgnoreCase).ToList();
            if (!isPackage || (parts.Count > 1 && parts.Exists(f => f.EndsWith("_0.pkg", StringComparison.OrdinalIgnoreCase)))) return parts;
        }
        return isPackage ? PackageMerger.PairOf(path, filesOfFolder) : [];
    }

    /// <summary>Covers, keys and similar files with the same name: "Game.jpg" and "Game.iso.jpg".</summary>
    public static IReadOnlyList<string> CompanionsOf(string name, string stem, IEnumerable<string> filesOfFolder) => [.. filesOfFolder.Where(f =>
    {
        string other = Path.GetFileName(f), rest = Path.GetFileNameWithoutExtension(other);
        return !other.Equals(name, StringComparison.OrdinalIgnoreCase) && FileNames.HasExtension(other, CompanionExtensions)
            && (rest.Equals(stem, StringComparison.OrdinalIgnoreCase) || rest.Equals(name, StringComparison.OrdinalIgnoreCase));
    })];

    /// <summary>New name of a file that belongs to an entry: the stem is replaced, everything behind it stays.</summary>
    public static string NewNameFor(string file, string oldStem, string newStem)
    {
        string name = Path.GetFileName(file);
        return name.StartsWith(oldStem, StringComparison.OrdinalIgnoreCase) ? newStem + name[oldStem.Length..] : newStem + Path.GetExtension(name);
    }

    /// <summary>New names of the track files of a sheet, as Redump names them.</summary>
    public static IReadOnlyList<(string From, string To)> TrackNames(CueSheet sheet, string newStem)
    {
        var names = new List<(string, string)>();
        foreach (string file in sheet.Files)
        {
            int track = sheet.Tracks.First(t => t.Indexes[0].File == file || t.File == file).Number;
            string target = sheet.Files.Count == 1 ? newStem + ".bin" : BinMerger.TrackFileName(newStem, track, sheet.Tracks.Count);
            names.Add((file, Path.ChangeExtension(target, Path.GetExtension(file))));
        }
        return names;
    }

    /// <summary>Replaces the file names in a sheet. All other bytes stay as they are, also in old code pages.</summary>
    public static byte[] ReplaceNames(byte[] sheet, IReadOnlyList<(string From, string To)> names)
    {
        bool isUtf8 = System.Text.Unicode.Utf8.IsValid(sheet);
        string text = (isUtf8 ? Encoding.UTF8 : Encoding.Latin1).GetString(sheet);
        int index = 0;
        text = FileLine().Replace(text, match => index < names.Count ? $"{match.Groups[1].Value}\"{names[index++].To}\"{match.Groups[3].Value}" : match.Value);
        // New names may contain letters that the old code page of the sheet does not have.
        return isUtf8 || text.Any(c => c > 0xFF) ? Encoding.UTF8.GetBytes(text) : Encoding.Latin1.GetBytes(text);
    }

    [GeneratedRegex(@"(_(\d{1,3}|sc)\.pkg|\.iso\.\d{1,3})$", RegexOptions.IgnoreCase)]
    private static partial Regex SplitPart();

    [GeneratedRegex("""^([ \t]*FILE[ \t]+)("[^"\r\n]*"|\S+)([ \t]+\w+[ \t]*\r?)$""", RegexOptions.IgnoreCase | RegexOptions.Multiline)]
    private static partial Regex FileLine();
}
