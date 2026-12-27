using System.IO.Enumeration;

namespace PSMultiTools.Core.Common;

/// <summary>
/// Everything below a folder. Folders without access are left out. Links to other folders are followed, except those that lead back to a
/// folder on their own way, because they would never end. The folders of Wine have such a link to the root of the drive.
/// </summary>
public static class FolderTree
{
    private const int MaxLinks = 40;
    private static readonly EnumerationOptions Options = new() { RecurseSubdirectories = true, IgnoreInaccessible = true, AttributesToSkip = FileAttributes.System };
    private static readonly StringComparison PathComparison = OperatingSystem.IsLinux() ? StringComparison.Ordinal : StringComparison.OrdinalIgnoreCase;

    /// <summary>Paths of all files. They begin with the given folder.</summary>
    /// <param name="pattern">File name with * and ?, in upper or lower case.</param>
    public static IEnumerable<string> Paths(string folder, string pattern = "*")
        => Enumerate(folder, (ref entry) => entry.ToSpecifiedFullPath(), (ref entry) => IsFile(ref entry, pattern));

    /// <summary>All files with their details.</summary>
    /// <param name="pattern">File name with * and ?, in upper or lower case.</param>
    public static IEnumerable<FileInfo> Files(string folder, string pattern = "*")
        => Enumerate(folder, (ref entry) => (FileInfo)entry.ToFileSystemInfo(), (ref entry) => IsFile(ref entry, pattern));

    /// <summary>Paths of all folders, without the given one.</summary>
    public static IEnumerable<string> Folders(string folder)
        => Enumerate(folder, (ref entry) => entry.ToSpecifiedFullPath(), (ref entry) => entry.IsDirectory);

    /// <summary>True for a link to one of the folders that lead to it. Code that walks through folders on its own has to leave it out.</summary>
    public static bool LeadsBack(FileSystemInfo folder) => folder.Attributes.HasFlag(FileAttributes.ReparsePoint) && LeadsBack(folder.FullName);

    /// <inheritdoc cref="LeadsBack(FileSystemInfo)"/>
    public static bool LeadsBack(string path)
    {
        path = Path.TrimEndingDirectorySeparator(Path.GetFullPath(path));
        if (LinkIn(path) is null) return false;
        try
        {
            string target = RealPath(path, 0);
            // The way to the link can contain other links. Behind each of them begins another real path.
            for (string? folder = path; folder is not null; folder = Path.GetDirectoryName(folder))
                if (LinkIn(folder) is not null && Path.GetDirectoryName(folder) is { } parent && IsSameOrBelow(RealPath(parent, 0), target)) return true;
            return false;
        }
        // Links that only lead to each other.
        catch (IOException) { return true; }
    }

    private static FileSystemEnumerable<T> Enumerate<T>(string folder, FileSystemEnumerable<T>.FindTransform transform, FileSystemEnumerable<T>.FindPredicate include) => new(folder, transform, Options)
    {
        ShouldIncludePredicate = include,
        ShouldRecursePredicate = (ref entry) => !entry.Attributes.HasFlag(FileAttributes.ReparsePoint) || !LeadsBack(entry.ToFullPath())
    };

    private static bool IsFile(ref FileSystemEntry entry, string pattern) => !entry.IsDirectory && FileSystemName.MatchesSimpleExpression(pattern, entry.FileName, ignoreCase: true);

    /// <summary>Target of a link, null for everything else. Reading only the attributes is much faster on network drives.</summary>
    private static string? LinkIn(string path) => new DirectoryInfo(path) is var info && info.Attributes.HasFlag(FileAttributes.ReparsePoint) ? info.LinkTarget : null;

    /// <summary>The path without any links in it.</summary>
    private static string RealPath(string path, int links)
    {
        if (links > MaxLinks) throw new IOException(T($"{path} has too many links."));
        if (Path.GetDirectoryName(path) is not { } parent) return path;
        string folder = RealPath(parent, links), full = Path.Combine(folder, Path.GetFileName(path));
        return LinkIn(full) is { } target ? RealPath(Path.TrimEndingDirectorySeparator(Path.GetFullPath(target, folder)), links + 1) : full;
    }

    private static bool IsSameOrBelow(string path, string folder)
        => path.Equals(folder, PathComparison) || path.StartsWith(Path.EndsInDirectorySeparator(folder) ? folder : folder + Path.DirectorySeparatorChar, PathComparison);
}
