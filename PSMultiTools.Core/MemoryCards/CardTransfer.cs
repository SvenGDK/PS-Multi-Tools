using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.MemoryCards;

/// <summary>Copies files and complete folders between the computer and a memory card.</summary>
public static class CardTransfer
{
    private const int MaxDepth = 16;

    /// <summary>Copies entries of the card into a folder. Folders are copied with everything inside.</summary>
    /// <returns>Number of files.</returns>
    public static async Task<int> ExtractAsync(IMemoryCard card, IReadOnlyList<CardEntry> entries, string targetFolder, Operation operation)
    {
        var folders = new List<string> { targetFolder };
        var files = new List<(CardEntry Entry, string Target)>();
        // Each entry needs a page of the card. More of them can only come from damaged folders that lead back to each other.
        long most = entries.Any(e => e.IsFolder) ? (await card.ReadInfoAsync(operation).ConfigureAwait(false)).Size / CardImage.PageSize : long.MaxValue;
        operation.Begin(T("Reading the folders"));
        await CollectAsync(entries, targetFolder, 0).ConfigureAwait(false);
        foreach (string folder in folders) Folders.Create(folder);
        for (int i = 0; i < files.Count; i++)
        {
            operation.Report(i, files.Count, T($"Extracting {files[i].Entry.Name}"));
            await card.ExtractAsync(files[i].Entry, files[i].Target, operation).ConfigureAwait(false);
        }
        operation.Report(1, 1);
        return files.Count;

        async Task CollectAsync(IEnumerable<CardEntry> list, string folder, int depth)
        {
            foreach (var entry in list)
            {
                operation.ThrowIfCancelled();
                if (folders.Count + files.Count > most) throw new UserException(T("The memory card image is damaged."));
                string target = Path.Combine(folder, FileNames.Clean(entry.Name));
                if (!entry.IsFolder)
                {
                    files.Add((entry, target));
                }
                else if (depth < MaxDepth)
                {
                    folders.Add(target);
                    await CollectAsync(await card.ListAsync(entry.Path, operation).ConfigureAwait(false), target, depth + 1).ConfigureAwait(false);
                }
            }
        }
    }

    /// <summary>Copies files and folders of the computer into a folder of the card. Files with the same name are replaced.</summary>
    /// <returns>Number of files.</returns>
    public static async Task<int> AddAsync(IMemoryCard card, IReadOnlyList<string> sources, string folder, Operation operation)
    {
        var folders = new List<string>();
        var groups = new List<(string Folder, List<string> Files)>();
        Collect(sources, CardPath.Clean(folder), 0);
        foreach (string path in folders.Concat(groups.SelectMany(g => g.Files))) CardPath.CheckName(Path.GetFileName(path));

        int total = groups.Sum(g => g.Files.Count), done = 0;
        var known = new Dictionary<string, HashSet<string>>(StringComparer.OrdinalIgnoreCase);
        foreach (string path in folders)
        {
            var (parent, name) = CardPath.Split(path);
            if (!known.TryGetValue(parent, out var names))
            {
                var entries = await card.ListAsync(parent, operation).ConfigureAwait(false);
                known[parent] = names = entries.Where(e => e.IsFolder).Select(e => e.Name).ToHashSet(StringComparer.OrdinalIgnoreCase);
            }
            if (names.Contains(name)) continue;
            await card.CreateFolderAsync(path, operation).ConfigureAwait(false);
            known[path] = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        }
        foreach (var (target, files) in groups)
        {
            await card.AddAsync(files, target, operation.Part((double)done / total, (double)(done + files.Count) / total)).ConfigureAwait(false);
            done += files.Count;
        }
        operation.Report(1, 1);
        return total;

        void Collect(IEnumerable<string> paths, string target, int depth)
        {
            if (depth > MaxDepth) return;
            var files = new List<string>();
            foreach (string path in paths)
            {
                if (!Directory.Exists(path)) { files.Add(path); continue; }
                string inside = CardPath.Join(target, Path.GetFileName(Path.TrimEndingDirectorySeparator(path)));
                folders.Add(inside);
                Collect(ContentOf(path).Order(StringComparer.OrdinalIgnoreCase), inside, depth + 1);
            }
            if (files.Count > 0) groups.Add((target, files));
        }
    }

    private static IEnumerable<string> ContentOf(string folder) => Directory.EnumerateFileSystemEntries(folder, "*", FileNames.TopFiles).Where(e => !FolderTree.LeadsBack(e));

    /// <summary>Space that files and folders need on a card: complete clusters, plus one entry each in the list of the folder.</summary>
    public static long SpaceFor(IEnumerable<string> sources)
    {
        const int Cluster = 1024, Entry = 512;
        long space = 0;
        foreach (string source in sources)
        {
            if (Directory.Exists(source)) space += Cluster + Entry + SpaceFor(ContentOf(source));
            else space += ((ByteSize.OfFile(source) + Cluster - 1) / Cluster * Cluster) + Entry;
        }
        return space;
    }
}
