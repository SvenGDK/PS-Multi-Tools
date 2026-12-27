using System.Runtime.InteropServices;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.App;

/// <summary>
/// All folders the program uses. Bundled files are found next to the program, never through the working directory.
/// </summary>
public static class AppPaths
{
    private const string WindowsFolder = "PS Multi Tools";
    private const string UnixFolder = "ps-multi-tools";
    private static string? userData;
    private static string? cache;

    /// <summary>Folder of the program itself.</summary>
    public static string Base { get; } = AppContext.BaseDirectory;

    /// <summary>
    /// macOS starts a downloaded program from a write-protected copy until the user has moved it with the Finder. Updates and own files in
    /// the folder Tools do not work there.
    /// </summary>
    public static bool IsTemporaryCopy => OperatingSystem.IsMacOS() && Base.Contains("/AppTranslocation/", StringComparison.Ordinal);

    /// <summary>External programs and their data files.</summary>
    public static string Tools { get; set; } = Path.Combine(AppContext.BaseDirectory, "Tools");

    /// <summary>Optional emulators in the layout of earlier versions.</summary>
    public static string Emulators { get; set; } = Path.Combine(AppContext.BaseDirectory, "Emulators");

    /// <summary>Settings and logs of the current user.</summary>
    public static string UserData => Ensure(userData ??= DefaultUserData());

    /// <summary>Data that can be deleted at any time, such as covers.</summary>
    public static string Cache => Ensure(cache ??= DefaultCache());

    public static string Logs => Ensure(Path.Combine(UserData, "Logs"));

    public static string SettingsFile => Path.Combine(UserData, "settings.json");

    /// <summary>The Downloads folder of the operating system.</summary>
    public static string SystemDownloads => FindDownloads();

    /// <summary>Redirects user data and cache, used by tests.</summary>
    public static void Redirect(string userDataFolder, string cacheFolder) => (userData, cache) = (userDataFolder, cacheFolder);

    /// <summary>A file below the Tools folder.</summary>
    public static string Tool(params ReadOnlySpan<string> parts) => Path.Combine([Tools, .. parts]);

    /// <summary>A folder below the cache, created when missing.</summary>
    public static string CacheFolder(params ReadOnlySpan<string> parts) => Ensure(Path.Combine([Cache, .. parts]));

    private static string Ensure(string folder)
    {
        Folders.Create(folder);
        return folder;
    }

    private static string Home => Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);

    private static string DefaultUserData()
    {
        if (OperatingSystem.IsWindows()) return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), WindowsFolder);
        if (OperatingSystem.IsMacOS()) return Path.Combine(Home, "Library", "Application Support", WindowsFolder);
        return Path.Combine(FromEnvironment("XDG_CONFIG_HOME") ?? Path.Combine(Home, ".config"), UnixFolder);
    }

    private static string DefaultCache()
    {
        if (OperatingSystem.IsWindows()) return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), WindowsFolder, "Cache");
        if (OperatingSystem.IsMacOS()) return Path.Combine(Home, "Library", "Caches", WindowsFolder);
        return Path.Combine(FromEnvironment("XDG_CACHE_HOME") ?? Path.Combine(Home, ".cache"), UnixFolder);
    }

    private static string? FromEnvironment(string name) => Environment.GetEnvironmentVariable(name) is { Length: > 0 } value && Path.IsPathRooted(value) ? value : null;

    private static string FindDownloads()
    {
        string fallback = Path.Combine(Home, "Downloads");
        if (OperatingSystem.IsWindows())
        {
            var id = new Guid("374DE290-123F-4565-9164-39C4925E467B");
            if (SHGetKnownFolderPath(in id, 0, 0, out nint pointer) != 0) return fallback;
            try { return Marshal.PtrToStringUni(pointer) ?? fallback; }
            finally { Marshal.FreeCoTaskMem(pointer); }
        }
        if (OperatingSystem.IsMacOS()) return fallback;

        string file = Path.Combine(FromEnvironment("XDG_CONFIG_HOME") ?? Path.Combine(Home, ".config"), "user-dirs.dirs");
        if (!File.Exists(file)) return fallback;
        foreach (string line in File.ReadLines(file))
        {
            const string key = "XDG_DOWNLOAD_DIR=";
            if (!line.StartsWith(key, StringComparison.Ordinal)) continue;
            string value = line[key.Length..].Trim().Trim('"').Replace("$HOME", Home, StringComparison.Ordinal);
            if (Path.IsPathRooted(value)) return value;
        }
        return fallback;
    }

    [DllImport("shell32.dll", ExactSpelling = true)]
    private static extern int SHGetKnownFolderPath(in Guid id, uint flags, nint token, out nint path);
}
