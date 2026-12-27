namespace PSMultiTools.Core.Common;

/// <summary>Copies files and folders with progress in bytes.</summary>
public static class FileCopy
{
    /// <summary>Copies files and folders into a folder. Existing files are replaced, partial files are removed on errors.</summary>
    /// <returns>Path of the first copied file or folder.</returns>
    public static string CopyInto(IReadOnlyList<string> sources, string targetFolder, Operation operation)
    {
        var files = new List<(string Source, string Target, long Size)>();
        var folders = new List<string>();
        string root = Path.GetFullPath(targetFolder);
        foreach (string entry in sources)
        {
            string source = Path.TrimEndingDirectorySeparator(Path.GetFullPath(entry));
            string target = Path.Combine(root, Path.GetFileName(source));
            if (source == target) throw new UserException(T("Source and target are the same folder."));
            if (Directory.Exists(source))
            {
                if ((root + Path.DirectorySeparatorChar).StartsWith(source + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase)) throw new UserException(T("The target folder is inside of the source folder."));
                folders.Add(target);
                foreach (string folder in FolderTree.Folders(source)) folders.Add(Path.Combine(target, Path.GetRelativePath(source, folder)));
                foreach (string file in FolderTree.Paths(source)) files.Add((file, Path.Combine(target, Path.GetRelativePath(source, file)), ByteSize.OfFile(file)));
            }
            else files.Add((source, target, ByteSize.OfFile(source)));
        }

        long total = files.Sum(f => f.Size), done = 0;
        Folders.Create(root);
        DiskSpace.Require(root, total);
        foreach (string folder in folders) Folders.Create(folder);
        foreach (var (source, target, size) in files)
        {
            using var input = new FileStream(source, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 20, FileOptions.SequentialScan);
            using var output = new OutputFile(target);
            input.CopyBytesTo(output.Stream, size, operation, done, Math.Max(1, total), T($"Copying {Path.GetFileName(source)}"));
            output.Commit();
            File.SetLastWriteTimeUtc(target, File.GetLastWriteTimeUtc(source));
            done += size;
        }
        operation.Report(1, 1);
        return Path.Combine(root, Path.GetFileName(Path.TrimEndingDirectorySeparator(sources[0])));
    }
}
