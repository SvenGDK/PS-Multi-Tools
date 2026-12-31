using System.Text;

namespace PSMultiTools.Core.Common;

/// <summary>File name rules that work on every operating system.</summary>
public static class FileNames
{
    private static readonly char[] Forbidden = ['<', '>', ':', '"', '/', '\\', '|', '?', '*'];
    private static readonly string[] Reserved = ["CON", "PRN", "AUX", "NUL", "COM1", "COM2", "COM3", "COM4", "COM5", "COM6", "COM7", "COM8", "COM9", "LPT1", "LPT2", "LPT3", "LPT4", "LPT5", "LPT6", "LPT7", "LPT8", "LPT9"];

    /// <summary>The files directly in a folder. <see cref="FolderTree"/> finds those below it, too.</summary>
    public static EnumerationOptions TopFiles { get; } = new() { IgnoreInaccessible = true, MatchCasing = MatchCasing.CaseInsensitive, AttributesToSkip = FileAttributes.System };

    /// <summary>Removes everything that is not allowed in a file name.</summary>
    public static string Clean(string name, string fallback = "file")
    {
        var text = new StringBuilder(name.Length);
        foreach (char c in name.Normalize(NormalizationForm.FormC))
        {
            // Marks for the reading direction come from Arabic and Persian texts. They are invisible and must not get into a name.
            if (c < ' ' || c is (>= '\u2066' and <= '\u2069') or '\u200E' or '\u200F') continue;
            if (Array.IndexOf(Forbidden, c) >= 0) text.Append(c is ':' or '/' or '\\' ? '-' : '_');
            else text.Append(c);
        }
        string clean = text.ToString().Trim().TrimEnd('.', ' ');
        if (clean.Length == 0) return fallback;
        string stem = clean.Split('.')[0];
        if (Array.Exists(Reserved, r => r.Equals(stem, StringComparison.OrdinalIgnoreCase))) clean = "_" + clean;
        return clean.Length <= 200 ? clean : Path.GetFileNameWithoutExtension(clean)[..Math.Min(180, Path.GetFileNameWithoutExtension(clean).Length)] + Path.GetExtension(clean);
    }

    /// <summary>
    /// The path in a typed or pasted text. Spaces and quotes around it come from copying. A chosen or dropped path must not go through here, because its name can end with one of them.
    /// </summary>
    public static string FromInput(string text)
    {
        text = text.Trim();
        // Windows has no names with quotes. Elsewhere they only stand around the path when the text starts with one.
        return OperatingSystem.IsWindows() || text.StartsWith('"') ? text.Trim('"') : text;
    }

    /// <summary>The path itself, or "name (2).ext" when it is taken.</summary>
    public static string MakeUnique(string path)
    {
        string candidate = path;
        for (int i = 2; File.Exists(candidate) || Directory.Exists(candidate); i++) candidate = WithNumber(path, i);
        return candidate;
    }

    /// <summary>
    /// The paths in the same order, each of them only once. Two files of a console can get the same name on this computer, for example "a" and "a ". Then the
    /// second one becomes "a (2)".
    /// </summary>
    public static IReadOnlyList<string> Distinct(IEnumerable<string> paths)
    {
        var used = new HashSet<string>(OperatingSystem.IsLinux() ? StringComparer.Ordinal : StringComparer.OrdinalIgnoreCase);
        var result = new List<string>();
        foreach (string path in paths)
        {
            string candidate = path;
            for (int i = 2; !used.Add(candidate); i++) candidate = WithNumber(path, i);
            result.Add(candidate);
        }
        return result;
    }

    private static string WithNumber(string path, int number)
        => Path.Combine(Path.GetDirectoryName(path)!, $"{Path.GetFileNameWithoutExtension(path)} ({number}){Path.GetExtension(path)}");

    /// <summary>
    /// Joins a folder and a path that comes from a package, archive or server. Paths that would leave the folder are refused.
    /// </summary>
    public static string CombineInside(string folder, string relative)
    {
        string root = Path.GetFullPath(folder);
        string[] parts = relative.Replace('\\', '/').Split('/', StringSplitOptions.RemoveEmptyEntries);
        if (parts.Any(p => p is "." or "..")) throw new UserException(T($"The entry \"{relative}\" points outside of the target folder."));
        string full = Path.GetFullPath(Path.Combine([root, .. parts.Select(p => Clean(p, "_"))]));
        string prefix = Path.EndsInDirectorySeparator(root) ? root : root + Path.DirectorySeparatorChar;
        if (!full.StartsWith(prefix, OperatingSystem.IsWindows() ? StringComparison.OrdinalIgnoreCase : StringComparison.Ordinal) && full != root)
            throw new UserException(T($"The entry \"{relative}\" points outside of the target folder."));
        return full;
    }

    public static bool HasExtension(string path, params ReadOnlySpan<string> extensions)
    {
        string extension = Path.GetExtension(path);
        foreach (string e in extensions) if (extension.Equals(e, StringComparison.OrdinalIgnoreCase)) return true;
        return false;
    }
}
