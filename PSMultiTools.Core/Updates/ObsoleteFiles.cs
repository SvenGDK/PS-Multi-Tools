using System.Reflection;
using PSMultiTools.Core.App;

namespace PSMultiTools.Core.Updates;

/// <summary>
/// Removes the files of versions before 17 after an update. They were about 300 files next to the program, now it is one.
/// Only names of the list Data/obsolete.txt are deleted. Files the user added are never touched.
/// </summary>
public static class ObsoleteFiles
{
    /// <summary>Every installation before version 17 has this file, version 17 has not.</summary>
    private const string Mark = "PSMultiTools.runtimeconfig.json";

    /// <summary>Cleans the folder of the program when an old version was there. Files that are in use stay until the next start.</summary>
    public static void RemoveOnce(string folder)
    {
        // During development the program itself consists of these files.
        if (!IsSingleFile || !File.Exists(Path.Combine(folder, Mark))) return;
        int count = Remove(folder);
        AppLog.Info($"{count} files of an earlier version are removed from {folder}");
    }

    internal static int Remove(string folder)
    {
        int count = 0;
        foreach (string name in ReadList().Where(n => n != Mark))
        {
            string path = Path.Combine(folder, name.TrimEnd('/'));
            try
            {
                if (name.EndsWith('/') && Directory.Exists(path)) Directory.Delete(path, recursive: true);
                else if (File.Exists(path)) File.Delete(path);
                else continue;
                count++;
                RemoveEmptyParents(path, folder);
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { AppLog.Error($"{name} of an earlier version could not be deleted", ex); }
        }
        // The mark goes last, so an interrupted run is repeated.
        try { File.Delete(Path.Combine(folder, Mark)); }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { AppLog.Error($"{Mark} could not be deleted", ex); }
        return count;
    }

    private static void RemoveEmptyParents(string path, string folder)
    {
        string root = Path.TrimEndingDirectorySeparator(Path.GetFullPath(folder));
        for (string? parent = Path.GetDirectoryName(Path.GetFullPath(path)); parent is not null && parent.Length > root.Length && !Directory.EnumerateFileSystemEntries(parent).Any(); parent = Path.GetDirectoryName(parent)) Directory.Delete(parent);
    }

    internal static IReadOnlyList<string> ReadList()
    {
        using var stream = Assembly.GetExecutingAssembly().GetManifestResourceStream("PSMultiTools.Core.Data.obsolete.txt") ?? throw new InvalidOperationException("obsolete.txt is not part of the program.");
        using var reader = new StreamReader(stream);
        var names = reader.ReadToEnd().Split('\n', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries).ToList();
        // Linux and macOS got the VLC files of Windows as well.
        if (!OperatingSystem.IsWindows()) names.Add("libvlc/win-x64/");
        return names;
    }

    /// <summary>Assemblies inside of a single program file have no location.</summary>
#pragma warning disable IL3000
    private static bool IsSingleFile => typeof(ObsoleteFiles).Assembly.Location.Length == 0;
#pragma warning restore IL3000
}
