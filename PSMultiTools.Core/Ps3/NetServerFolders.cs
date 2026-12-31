using System.Text;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Ps3;

/// <summary>A folder that webMAN MOD looks for on a ps3netsrv server.</summary>
public sealed record NetServerContent(string Name, string Description)
{
    public string Description { get => T(field); init; } = Description;
}

/// <summary>
/// The INI files with which ps3netsrv joins several folders to one. "PS3ISO.INI" next to the folder "PS3ISO" lists the folders whose content appears there, too.
/// </summary>
public sealed class NetServerFolders(string root)
{
    /// <summary>ps3netsrv reads only the start of the files. The last byte has to stay empty.</summary>
    public const int MaxFileSize = 2047;

    /// <summary>All folders webMAN MOD knows.</summary>
    public static IReadOnlyList<NetServerContent> Contents { get; } =
    [
        new("GAMES", Mark("PS3 games as folders")),
        new("PS3ISO", Mark("PS3 disc images")),
        new("PS2ISO", Mark("PS2 disc images")),
        new("PSXISO", Mark("PS1 disc images")),
        new("PSPISO", Mark("PSP disc images")),
        new("ROMS", Mark("Games for emulators")),
        new("GAMEI", Mark("Installed PS3 games")),
        new("PKG", Mark("Packages")),
        new("REDKEY", Mark("Keys for encrypted PS3 images")),
        new("BDISO", Mark("Blu-ray movies")),
        new("DVDISO", Mark("DVD movies")),
        new("PICTURE", Mark("Pictures")),
        new("MOVIES", Mark("Movies")),
        new("MUSIC", Mark("Music")),
    ];

    /// <summary>Folder that is shared when the lists are used. It holds the INI files and an empty folder for each of them.</summary>
    public string Root => root;

    /// <summary>The lists of this user. At the first call the lists of earlier versions are taken over from Tools/ps3netsrv.</summary>
    public static NetServerFolders OpenDefault()
    {
        string folder = Path.Combine(AppPaths.UserData, "ps3netsrv");
        var lists = new NetServerFolders(folder);
        if (Directory.Exists(folder)) return lists;
        Folders.Create(folder);
        var old = new NetServerFolders(AppPaths.Tool("ps3netsrv"));
        foreach (var content in Contents)
        {
            try { if (old.Load(content.Name) is { Count: > 0 } folders) lists.Save(content.Name, folders); }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or UserException)
            {
                AppLog.Error($"{content.Name}.INI of the earlier version could not be taken over", ex);
            }
        }
        return lists;
    }

    public string FileOf(string name) => Path.Combine(root, name + ".INI");

    /// <summary>The folders of a list. A missing file is an empty list.</summary>
    public IReadOnlyList<string> Load(string name)
    {
        string file = FileOf(name);
        return File.Exists(file) ? Parse(File.ReadAllBytes(file)) : [];
    }

    /// <summary>Writes a list. Fails when ps3netsrv could not read it.</summary>
    public void Save(string name, IReadOnlyList<string> folders)
    {
        OutputFile.WriteAllBytes(FileOf(name), Encode(folders));
        // Without a folder of this name ps3netsrv shows the first folder of the list in its place and hides the others.
        string joined = Path.Combine(root, name);
        if (folders.Count > 0) Folders.Create(joined);
        else if (Directory.Exists(joined) && !Directory.EnumerateFileSystemEntries(joined).Any()) Directory.Delete(joined);
    }

    /// <summary>True when at least one list has a folder.</summary>
    public bool HasFolders => Contents.Any(c => File.Exists(FileOf(c.Name)) && Load(c.Name).Count > 0);

    /// <summary>
    /// The local file or folder behind a path on the server, found with the rules of ps3netsrv. Null when there is none.
    /// </summary>
    /// <param name="shared">The shared folder.</param>
    /// <param name="path">Path on the server, for example "/PS3ISO/game.iso".</param>
    public static string? Resolve(string shared, string path)
    {
        string[] parts = path.Split('/', StringSplitOptions.RemoveEmptyEntries);
        if (parts.Any(p => p is "." or "..")) return null;
        string direct = Path.Combine([shared, .. parts]);
        if (File.Exists(direct) || Directory.Exists(direct)) return direct;
        for (int count = parts.Length; count > 0; count--)
        {
            string file = Path.Combine([shared, .. parts[..count]]) + ".INI";
            if (!File.Exists(file)) continue;
            foreach (string folder in Parse(File.ReadAllBytes(file)))
            {
                string found = Path.Combine([folder, .. parts[count..]]);
                if (File.Exists(found) || Directory.Exists(found)) return found;
            }
            return null;
        }
        return null;
    }

    /// <summary>
    /// The path a local file has on the server, for example "/PS3ISO/game.iso". Null when the file is in no shared folder.
    /// </summary>
    public static string? ServerPathOf(string shared, string local)
    {
        if (Below(shared, local) is { } direct) return direct;
        var lists = new NetServerFolders(shared);
        return Contents.SelectMany(c => lists.Load(c.Name).Select(f => Below(f, local) is { } path ? $"/{c.Name}{path}" : null)).FirstOrDefault(p => p is not null);
    }

    /// <summary>Like <see cref="ServerPathOf"/>, escaped for web addresses.</summary>
    public static string? WebPathOf(string shared, string local) => ServerPathOf(shared, local) is { } path ? EscapeForServer(path) : null;

    /// <summary>A path on a server of this computer for web addresses. The server for Windows does not use UTF-8.</summary>
    internal static string EscapeForServer(string path)
    {
        try { return WebManPath.Escape(ServerEncoding().GetBytes(path)); }
        catch (EncoderFallbackException) { return WebManPath.Escape(path); }
    }

    /// <summary>"/sub/file" when the path is below the folder.</summary>
    private static string? Below(string folder, string path)
    {
        string root = Path.TrimEndingDirectorySeparator(Path.GetFullPath(folder)) + Path.DirectorySeparatorChar;
        // The root of a drive ends with a separator already.
        root = root.Replace($"{Path.DirectorySeparatorChar}{Path.DirectorySeparatorChar}", $"{Path.DirectorySeparatorChar}", StringComparison.Ordinal);
        path = Path.GetFullPath(path);
        return path.StartsWith(root, OperatingSystem.IsWindows() ? StringComparison.OrdinalIgnoreCase : StringComparison.Ordinal)
            ? "/" + path[root.Length..].Replace(Path.DirectorySeparatorChar, '/') : null;
    }

    /// <summary>Creates the folders that webMAN MOD looks for.</summary>
    /// <returns>Names of the folders that did not exist.</returns>
    public static IReadOnlyList<string> CreateStructure(string folder)
    {
        var created = new List<string>();
        foreach (var content in Contents)
        {
            string path = Path.Combine(folder, content.Name);
            if (Directory.Exists(path)) continue;
            Folders.Create(path);
            created.Add(content.Name);
        }
        return created;
    }

    /// <summary>One folder per line. Earlier versions wrote UTF-8 with a mark at the start, ps3netsrv for Windows needs the code page of the system.</summary>
    internal static IReadOnlyList<string> Parse(byte[] data)
    {
        string text;
        try { text = new UTF8Encoding(false, throwOnInvalidBytes: true).GetString(data); }
        catch (DecoderFallbackException) { text = ServerEncoding().GetString(data); }
        // Like ps3netsrv. A name can end with a space, except on Windows.
        return [.. text.TrimStart('\uFEFF').Split('\n').Select(l => OperatingSystem.IsWindows() ? l.Trim() : l.TrimStart().TrimEnd('\r')).Where(l => l.Length > 0).Distinct(PathComparer)];
    }

    internal static byte[] Encode(IReadOnlyList<string> folders)
    {
        var encoding = ServerEncoding();
        using var data = new MemoryStream();
        foreach (string folder in folders)
        {
            try { data.Write(encoding.GetBytes(folder + "\n")); }
            catch (EncoderFallbackException ex)
            {
                throw new UserException(T($"ps3netsrv cannot open {folder}, because the name has characters that the system language of Windows does not support. Rename the folder."), ex);
            }
        }
        return data.Length <= MaxFileSize ? data.ToArray()
            : throw new UserException(T($"The list is too long. ps3netsrv reads only {MaxFileSize} characters of it, which is about 40 folders. Move some backups into one folder."));
    }

    private static StringComparer PathComparer => OperatingSystem.IsWindows() ? StringComparer.OrdinalIgnoreCase : StringComparer.Ordinal;

    /// <summary>ps3netsrv for Windows opens files with the code page of the system, the others with UTF-8.</summary>
    private static Encoding ServerEncoding()
    {
        var pages = CodePagesEncodingProvider.Instance;
        return OperatingSystem.IsWindows() && pages.GetEncoding(0) is { } system
            && pages.GetEncoding(system.CodePage, EncoderFallback.ExceptionFallback, DecoderFallback.ReplacementFallback) is { } strict ? strict : new UTF8Encoding(false);
    }
}
