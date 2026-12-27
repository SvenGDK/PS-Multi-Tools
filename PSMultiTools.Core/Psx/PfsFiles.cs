using System.Globalization;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Psx.Drives;

namespace PSMultiTools.Core.Psx;

/// <summary>Files inside of a PFS partition. Every call opens the partition once with pfsshell.</summary>
/// <param name="partitionSize">Size of the partition in bytes. With it the free space is checked before files are copied.</param>
public sealed class PfsFiles(IDriveHost host, Ps2Drive drive, string partition, long? partitionSize = null)
{
    /// <summary>The first 4 MB of a partition belong to the header, the rest is for the file system itself.</summary>
    internal const long Reserve = 5L << 20;
    private const int Zone = 8192;

    public string Partition => partition;

    /// <summary>Content of a folder, for example "/res".</summary>
    public async Task<IReadOnlyList<PfsEntry>> ListAsync(string folder, Operation operation)
        => (await ListManyAsync([folder], operation).ConfigureAwait(false)).GetValueOrDefault(folder) ?? [];

    /// <summary>Copies files and folders to the computer.</summary>
    /// <param name="folder">Folder in the partition that contains the entries.</param>
    /// <returns>Path of the first copied entry.</returns>
    public async Task<string> DownloadAsync(string folder, IReadOnlyList<PfsEntry> entries, string target, Operation operation)
    {
        var groups = new List<(string Folder, IReadOnlyList<PfsEntry> Files)> { (folder, [.. entries.Where(e => !e.IsFolder)]) };
        foreach (var (path, content) in await FindFoldersAsync(folder, entries, operation).ConfigureAwait(false)) groups.Add((path, [.. content.Where(e => !e.IsFolder)]));
        long total = groups.Sum(g => g.Files.Sum(f => f.Size));
        using var work = new WorkFolder();
        Folders.Create(target);
        DiskSpace.Require(target, total);
        DiskSpace.Require(work.Path, total);

        // Files arrive in numbered folders, because names of the console can be forbidden for folders of the computer.
        List<ShellStep> steps = [ShellStep.Mount(partition)];
        for (int i = 0; i < groups.Count; i++)
        {
            string number = i.ToString(CultureInfo.InvariantCulture);
            Folders.Create(work[number]);
            steps.AddRange([ShellStep.ChangeFolder(groups[i].Folder), ShellStep.LocalFolder(i == 0 ? number : $"../{number}")]);
            steps.AddRange(groups[i].Files.Select(f => ShellStep.Get(f.Name, f.Size)));
        }
        steps.Add(ShellStep.Unmount());
        await host.PfsShellAsync(drive, steps, work.Path, operation).ConfigureAwait(false);

        for (int i = 0; i < groups.Count; i++)
        {
            string local = FileNames.CombineInside(target, Relative(folder, groups[i].Folder));
            Folders.Create(local);
            foreach (var file in groups[i].Files)
            {
                string source = Path.Combine(work[i.ToString(CultureInfo.InvariantCulture)], file.Name);
                if (!File.Exists(source) || ByteSize.OfFile(source) != file.Size) throw new UserException(T($"{file.Name} was not copied completely."));
                string path = FileNames.CombineInside(local, file.Name);
                MoveOwned(source, path);
                if (file.Modified is { } time) File.SetLastWriteTime(path, time);
            }
        }
        return FileNames.CombineInside(target, entries[0].Name);
    }

    /// <summary>Copies files and folders into a folder of the partition. Existing files are replaced.</summary>
    /// <param name="sources">Files and folders that lie in the same folder of the computer.</param>
    public async Task UploadAsync(IReadOnlyList<string> sources, string folder, Operation operation)
    {
        string start = Path.GetDirectoryName(Path.GetFullPath(sources[0]))!;
        if (sources.Any(s => Path.GetDirectoryName(Path.GetFullPath(s)) != start)) throw new UserException(T("Choose files and folders from one folder only."));
        // A missing folder would send the files to another place, so it is checked first.
        if (!(await ListManyAsync([folder], operation).ConfigureAwait(false)).ContainsKey(folder)) throw new UserException(T($"The folder {folder} does not exist in {partition}."));

        List<ShellStep> steps = [ShellStep.Mount(partition), ShellStep.ChangeFolder(folder)];
        foreach (string source in sources)
        {
            if (Directory.Exists(source)) AddFolder(steps, "", new DirectoryInfo(source));
            else AddFile(steps, "", new FileInfo(source));
        }
        steps.Add(ShellStep.Unmount());
        await RequireSpaceAsync(steps.Where(s => s.Verb == ShellVerb.Put).ToDictionary(s => Join(folder, s.Arguments[0]), s => s.Size), operation).ConfigureAwait(false);
        await host.PfsShellAsync(drive, steps, ToolPaths.WithoutDriveLetter(start), operation).ConfigureAwait(false);
        await CheckAsync(steps.Where(s => s.Verb == ShellVerb.Put).Select(s => (Join(folder, s.Arguments[0]), s.Size)), operation).ConfigureAwait(false);
    }

    /// <summary>Deletes files and complete folders.</summary>
    public async Task DeleteAsync(string folder, IReadOnlyList<PfsEntry> entries, Operation operation)
    {
        var folders = await FindFoldersAsync(folder, entries, operation).ConfigureAwait(false);
        List<ShellStep> steps = [ShellStep.Mount(partition)];
        steps.AddRange(entries.Where(e => !e.IsFolder).Select(e => ShellStep.Remove(FromRoot(Join(folder, e.Name)))));
        steps.AddRange(folders.SelectMany(f => f.Value.Where(e => !e.IsFolder).Select(e => ShellStep.Remove(FromRoot(Join(f.Key, e.Name))))));
        // Only empty folders can be deleted, so the deepest ones come first.
        steps.AddRange(folders.Keys.OrderByDescending(f => f.Count(c => c == '/')).Select(f => new ShellStep(ShellVerb.RemoveFolder, [FromRoot(f)])));
        steps.Add(ShellStep.Unmount());
        await host.PfsShellAsync(drive, steps, Path.GetTempPath(), operation).ConfigureAwait(false);
    }

    public Task CreateFolderAsync(string folder, string name, Operation operation)
        => host.PfsShellAsync(drive, [ShellStep.Mount(partition), ShellStep.MakeFolder(FromRoot(Join(folder, name))), ShellStep.Unmount()], Path.GetTempPath(), operation);

    public Task RenameAsync(string folder, string name, string newName, Operation operation)
        => host.PfsShellAsync(drive, [ShellStep.Mount(partition), new ShellStep(ShellVerb.Rename, [FromRoot(Join(folder, name)), FromRoot(Join(folder, newName))]), ShellStep.Unmount()], Path.GetTempPath(), operation);

    /// <summary>What is wrong with a name inside of a partition, or null.</summary>
    public static string? CheckName(string name) => name.Length == 0 ? T("Enter a name.")
        : name.Contains('/') || name.Contains('\\') ? T("Slashes are not allowed.")
        : name.Any(c => c is < ' ' or > '~') ? T("Use only digits, simple symbols and letters without accents.")
        : name.Contains('"') ? T("Quotation marks are not allowed.")
        : name.Length > 100 ? T("The name is too long.") : null;

    /// <summary>Space a file needs in a partition, with its administration.</summary>
    internal static long SpaceOf(long fileSize) => ((fileSize + Zone - 1) / Zone * Zone) + (2 * Zone);

    /// <summary>pfsshell never ends when a partition gets full, so the space is calculated before.</summary>
    private async Task RequireSpaceAsync(IReadOnlyDictionary<string, long> newFiles, Operation operation)
    {
        if (partitionSize is not { } size) return;
        var root = await ListAsync("/", operation).ConfigureAwait(false);
        var folders = await FindFoldersAsync("/", root, operation).ConfigureAwait(false);
        folders["/"] = root;
        long used = folders.Sum(f => f.Value.Sum(e => newFiles.ContainsKey(Join(f.Key, e.Name)) ? 0 : SpaceOf(e.IsFolder ? 0 : e.Size)));
        long needed = newFiles.Values.Sum(SpaceOf), free = Math.Max(0, size - Reserve - used);
        if (needed > free) throw new UserException(T($"There is not enough space in {partition}. Needed: {ByteSize.Format(needed)}, free: {ByteSize.Format(free)}."));
    }

    /// <summary>Compares the size of written files. pfsshell does not report every write error.</summary>
    internal async Task CheckAsync(IEnumerable<(string Path, long Size)> files, Operation operation)
    {
        operation.Begin(T("Checking the files"));
        var expected = files.ToList();
        var folders = await ListManyAsync([.. expected.Select(f => Parent(f.Path)).Distinct()], operation).ConfigureAwait(false);
        foreach (var (path, size) in expected)
        {
            long found = folders.GetValueOrDefault(Parent(path))?.FirstOrDefault(e => Join(Parent(path), e.Name) == path)?.Size ?? 0;
            if (found != size) throw new UserException(T($"{path} is not complete on the drive ({found} of {size} bytes)."));
        }
    }

    internal static string Join(string folder, string name) => folder == "/" ? "/" + name : $"{folder}/{name}";

    internal static string Parent(string path) => path.LastIndexOf('/') is > 0 and var cut ? path[..cut] : "/";

    /// <summary>Path for a command that is sent while the start folder of the partition is open.</summary>
    internal static string FromRoot(string path) => path[1..];

    private static string Relative(string folder, string path) => folder == "/" ? path[1..] : path[folder.Length..].TrimStart('/');

    internal async Task<IReadOnlyDictionary<string, IReadOnlyList<PfsEntry>>> ListManyAsync(IReadOnlyCollection<string> folders, Operation operation)
    {
        List<ShellStep> steps = [ShellStep.Mount(partition)];
        foreach (string folder in folders) steps.AddRange([ShellStep.ChangeFolder(folder), ShellStep.List()]);
        steps.Add(ShellStep.Unmount());
        return PfsShellOutput.ParseFolders(await host.PfsShellAsync(drive, steps, Path.GetTempPath(), operation).ConfigureAwait(false));
    }

    /// <summary>All folders below the entries with their content, one level after the other.</summary>
    private async Task<Dictionary<string, IReadOnlyList<PfsEntry>>> FindFoldersAsync(string folder, IReadOnlyList<PfsEntry> entries, Operation operation)
    {
        var found = new Dictionary<string, IReadOnlyList<PfsEntry>>();
        var next = entries.Where(e => e.IsFolder).Select(e => Join(folder, e.Name)).ToList();
        while (next.Count > 0)
        {
            var level = await ListManyAsync(next, operation).ConfigureAwait(false);
            next = [];
            foreach (var (path, content) in level)
            {
                found[path] = content;
                next.AddRange(content.Where(e => e.IsFolder).Select(e => Join(path, e.Name)));
            }
        }
        return found;
    }

    private static void AddFolder(List<ShellStep> steps, string parent, DirectoryInfo source)
    {
        if (CheckName(source.Name) is { } problem) throw new UserException(Titled(source.Name, problem));
        string path = parent + source.Name;
        steps.Add(ShellStep.MakeFolder(path) with { MayFail = true });
        foreach (var file in source.EnumerateFiles()) AddFile(steps, path + "/", file);
        foreach (var child in source.EnumerateDirectories().Where(d => !FolderTree.LeadsBack(d))) AddFolder(steps, path + "/", child);
    }

    private static void AddFile(List<ShellStep> steps, string parent, FileInfo file)
    {
        if (CheckName(file.Name) is { } problem) throw new UserException(Titled(file.Name, problem));
        // pfsshell does not shorten a longer file that exists already.
        steps.Add(ShellStep.Remove(parent + file.Name) with { MayFail = true });
        steps.Add(ShellStep.Put(parent + file.Name, file.Size));
    }

    /// <summary>On Linux and macOS the helper creates files as root. A copy belongs to the user.</summary>
    private static void MoveOwned(string source, string target)
    {
        if (OperatingSystem.IsWindows()) { File.Move(source, target, overwrite: true); return; }
        File.Copy(source, target, overwrite: true);
        File.Delete(source);
    }
}
