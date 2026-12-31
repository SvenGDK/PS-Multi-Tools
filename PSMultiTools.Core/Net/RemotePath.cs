namespace PSMultiTools.Core.Net;

/// <summary>Paths on a console. They always use "/" and start at the root, on every operating system.</summary>
public static class RemotePath
{
    /// <summary>
    /// Full path without double and trailing slashes: "data//homebrew/" becomes "/data/homebrew". Spaces stay, because a name can end with one.
    /// Text that the user has typed has to be trimmed first.
    /// </summary>
    public static string Clean(string path) => "/" + string.Join('/', path.Split('/', StringSplitOptions.RemoveEmptyEntries).Where(p => p != "."));

    /// <summary>Joins a folder and a name or relative path. Backslashes of a local relative path are converted.</summary>
    public static string Combine(string folder, string name) => Clean(folder + "/" + (Path.DirectorySeparatorChar == '\\' ? name.Replace('\\', '/') : name));

    /// <summary>The folder a file or folder is in. The root is its own parent.</summary>
    public static string FolderOf(string path)
    {
        string clean = Clean(path);
        int slash = clean.LastIndexOf('/');
        return slash <= 0 ? "/" : clean[..slash];
    }

    /// <summary>Last part of a path, "" for the root.</summary>
    public static string NameOf(string path)
    {
        string clean = Clean(path);
        return clean[(clean.LastIndexOf('/') + 1)..];
    }

    /// <summary>Path below a folder: "/data" and "/data/a/b" give "a/b".</summary>
    public static string Relative(string folder, string path)
    {
        string root = Clean(folder), full = Clean(path), prefix = root == "/" ? "/" : root + "/";
        return full.StartsWith(prefix, StringComparison.Ordinal) ? full[prefix.Length..] : throw new ArgumentException($"{path} is not below {folder}.", nameof(path));
    }
}
