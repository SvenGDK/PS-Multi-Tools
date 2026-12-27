using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Library;

/// <summary>Searches a folder tree for backups and reads them on several threads.</summary>
public static class BackupWalk
{
    private const int MaxDepth = 16;

    /// <summary>
    /// Finds files with one of the extensions and folders that are a backup. Backup folders are not searched any further,
    /// because a game can have thousands of files.
    /// </summary>
    public static List<string> Find(string root, Func<string, bool> isBackup, IReadOnlyList<string> extensions, Operation operation)
    {
        var found = new List<string>();
        var waiting = new Stack<(string Folder, int Depth)>([(root, 0)]);
        operation.Begin(T("Searching for backups"));
        while (waiting.TryPop(out var current))
        {
            operation.ThrowIfCancelled();
            if (isBackup(current.Folder)) { found.Add(current.Folder); continue; }
            foreach (string file in Directory.EnumerateFiles(current.Folder, "*", FileNames.TopFiles))
                if (FileNames.HasExtension(file, [.. extensions])) found.Add(file);
            if (current.Depth == MaxDepth) continue;
            foreach (var folder in new DirectoryInfo(current.Folder).EnumerateDirectories("*", FileNames.TopFiles))
                if (!FolderTree.LeadsBack(folder)) waiting.Push((folder.FullName, current.Depth + 1));
        }
        found.Sort(StringComparer.CurrentCultureIgnoreCase);
        return found;
    }

    /// <summary>Reads all backups. One that cannot be read is reported and does not stop the others.</summary>
    /// <param name="read">Returns the entry, or null to leave the file out without a message.</param>
    public static void Read(IReadOnlyList<string> paths, int threads, Func<string, LibraryItem?> read, ILibrarySink sink, Operation operation)
    {
        int done = 0;
        var gate = new Lock();
        try
        {
            Parallel.ForEach(paths, new ParallelOptions { MaxDegreeOfParallelism = Math.Clamp(threads, 1, 64), CancellationToken = operation.Token }, path =>
            {
                try { if (read(path) is { } item) sink.Add(item); }
                catch (Exception ex) when (ex is UserException or IOException or UnauthorizedAccessException or InvalidDataException or ArgumentException) { sink.Skip(path, UserException.Describe(ex)); }
                lock (gate) operation.Report(++done, paths.Count, Path.GetFileName(path));
            });
        }
        catch (AggregateException ex) when (ex.InnerExceptions.OfType<OperationCanceledException>().Any()) { operation.ThrowIfCancelled(); throw; }
    }

    /// <summary>A file below a folder, whatever the case of its letters is. Null when it is missing.</summary>
    public static string? FileIn(string folder, params ReadOnlySpan<string> parts)
    {
        string path = folder;
        for (int i = 0; i < parts.Length; i++)
        {
            string next = Path.Combine(path, parts[i]);
            bool isLast = i == parts.Length - 1;
            if (!(isLast ? File.Exists(next) : Directory.Exists(next)))
            {
                // Windows and macOS do not care about upper and lower case, Linux does.
                if (OperatingSystem.IsWindows()) return null;
                string? other = (isLast ? Directory.EnumerateFiles(path, parts[i], FileNames.TopFiles) : Directory.EnumerateDirectories(path, parts[i], FileNames.TopFiles)).FirstOrDefault();
                if (other is null) return null;
                next = other;
            }
            path = next;
        }
        return path;
    }
}
