using PSMultiTools.Core.Common;
using PSMultiTools.Core.Discs;
using PSMultiTools.Core.Formats;

namespace PSMultiTools.Core.Files;

/// <summary>What a search looks for.</summary>
public sealed record FindOptions(bool Folders = true, bool Packages = true, bool DiscImages = true, bool SubFolders = true);

/// <summary>Finds backups and packages below a folder and reads their details.</summary>
public static class BackupFinder
{
    private const int Readers = 4;
    private static readonly string[] ImageExtensions = [".iso", ".cso", ".zso", ".dax", ".bin", ".img", ".cue"];

    /// <summary>All entries of a folder, sorted by path. Folders without access are left out.</summary>
    public static IReadOnlyList<RenameItem> Find(string folder, FindOptions options, Operation operation) => Find([folder], options, operation);

    /// <summary>All entries of several folders and files.</summary>
    public static IReadOnlyList<RenameItem> Find(IReadOnlyList<string> paths, FindOptions options, Operation operation)
    {
        operation.Begin(T("Searching"));
        var found = new List<Candidate>();
        foreach (string folder in paths.Where(p => !File.Exists(p)))
        {
            if (!Directory.Exists(folder)) throw new UserException(T($"The folder {folder} does not exist."));
            Search(Path.GetFullPath(folder), options, operation, found);
        }
        foreach (var files in paths.Where(File.Exists).Select(Path.GetFullPath).GroupBy(f => Path.GetDirectoryName(f)!)) AddFiles(files.Key, options, found, new HashSet<string>(files, RenameFiles.PathComparer));
        return ReadAll(found, operation);
    }

    private static void Search(string folder, FindOptions options, Operation operation, List<Candidate> found)
    {
        var waiting = new Stack<string>([folder]);
        while (waiting.TryPop(out string? current))
        {
            operation.ThrowIfCancelled();
            var kind = FileInspector.Identify(current);
            // The files of an unpacked backup are never renamed one by one.
            if (kind is not (FileKind.OtherFolder or FileKind.Unknown))
            {
                if (options.Folders && Path.GetDirectoryName(current) is not null) found.Add(new Candidate(current, kind));
                continue;
            }
            AddFiles(current, options, found, null);
            if (options.SubFolders || current == folder)
                foreach (string next in Directory.EnumerateDirectories(current, "*", FileNames.TopFiles))
                    if (!FolderTree.LeadsBack(next) && (options.SubFolders || (options.Folders && FileInspector.Identify(next) is not (FileKind.OtherFolder or FileKind.Unknown)))) waiting.Push(next);
        }
    }

    private static IReadOnlyList<RenameItem> ReadAll(List<Candidate> found, Operation operation)
    {
        var items = new RenameItem?[found.Count];
        int done = 0;
        Parallel.For(0, found.Count, new ParallelOptions { MaxDegreeOfParallelism = Readers, CancellationToken = operation.Token }, i =>
        {
            items[i] = ReadDetails(found[i]);
            operation.Report(Interlocked.Increment(ref done), found.Count, Path.GetFileName(found[i].Path));
        });
        return [.. items.OfType<RenameItem>().OrderBy(i => i.Path, StringComparer.CurrentCultureIgnoreCase)];
    }

    /// <param name="wanted">Only these files, null for all.</param>
    private static void AddFiles(string folder, FindOptions options, List<Candidate> found, HashSet<string>? wanted)
    {
        int first = found.Count;
        var files = Directory.EnumerateFiles(folder, "*", FileNames.TopFiles).Order(StringComparer.OrdinalIgnoreCase).ToList();
        // Track files belong to their sheet, and only the first file of a split package or image is an entry.
        var taken = new HashSet<string>(RenameFiles.PathComparer);
        if (options.DiscImages)
        {
            foreach (string sheet in files.Where(f => FileNames.HasExtension(f, ".cue")))
            {
                CueSheet? cue = null;
                string? problem = null;
                try { cue = CueSheet.Load(sheet); }
                catch (Exception ex) when (ex is UserException or IOException or UnauthorizedAccessException) { problem = UserException.Describe(ex); }
                found.Add(new Candidate(sheet, FileKind.Cue) { Parts = cue?.Files ?? [], Problem = problem });
                taken.Add(sheet);
                foreach (string file in cue?.Files ?? []) taken.Add(file);
            }
        }
        foreach (string file in files)
        {
            bool isPackage = FileNames.HasExtension(file, ".pkg");
            bool isImage = FileNames.HasExtension(file, ImageExtensions) || file.EndsWith(".iso.0", StringComparison.OrdinalIgnoreCase);
            if (taken.Contains(file) || !(isPackage ? options.Packages : options.DiscImages && isImage)) continue;
            var parts = RenameFiles.PartsOf(file, files);
            // The details of a split PS5 package are in its last part.
            string main = parts.FirstOrDefault(p => p.EndsWith("_sc.pkg", StringComparison.OrdinalIgnoreCase)) ?? parts.FirstOrDefault() ?? file;
            foreach (string part in parts) taken.Add(part);
            found.Add(new Candidate(main, FileKind.Unknown) { Parts = parts });
        }
        if (wanted is not null) found.RemoveAll(c => !c.IsFolder && Path.GetDirectoryName(c.Path) == folder && !wanted.Contains(c.Path) && !c.Parts.Any(wanted.Contains));
        for (int i = first; i < found.Count; i++)
            if (found[i] is var entry && !FileNames.HasExtension(entry.Path, ".pkg"))
                found[i] = entry with { Companions = [.. RenameFiles.CompanionsOf(Path.GetFileName(entry.Path), entry.Stem, files).Where(f => !taken.Contains(f))] };
    }

    /// <summary>Null for files that have nothing to do with backups, such as payloads with the extension .bin.</summary>
    private static RenameItem? ReadDetails(Candidate candidate)
    {
        var kind = candidate.Kind == FileKind.Unknown ? FileInspector.Identify(candidate.Path) : candidate.Kind;
        if (kind is not (FileKind.RawImage or FileKind.Ps1Iso or FileKind.Ps2Iso) && FileNames.HasExtension(candidate.Path, ".bin", ".img")) return null;
        BackupInfo? info = null;
        string? problem = candidate.Problem;
        if (kind == FileKind.Ps3Folder && !Directory.Exists(Path.Combine(candidate.Path, "PS3_GAME"))) problem = T("This is an installed game. The PS3 finds it by the name of its folder.");
        else if (kind is FileKind.Unknown or FileKind.OtherIso) problem = kind == FileKind.OtherIso ? T("This is not a disc for a PlayStation console.") : T("The file is damaged or is not a package.");
        if (problem is null)
        {
            try { info = BackupInfo.Read(candidate.Path, kind); }
            catch (Exception ex) when (ex is UserException or IOException or UnauthorizedAccessException or InvalidDataException) { problem = UserException.Describe(ex); }
        }
        long size = candidate.IsFolder ? 0 : ByteSize.OfFile(candidate.Path);
        return new RenameItem { Path = candidate.Path, Stem = candidate.Stem, Kind = kind, IsFolder = candidate.IsFolder, Info = info, Problem = problem, Parts = [.. candidate.Parts.Where(p => p != candidate.Path)], Companions = candidate.Companions, Size = size };
    }

    private sealed record Candidate(string Path, FileKind Kind)
    {
        public IReadOnlyList<string> Parts { get; init; } = [];
        public IReadOnlyList<string> Companions { get; init; } = [];
        public string? Problem { get; init; }

        public bool IsFolder => Kind is FileKind.Ps3Folder or FileKind.Ps4Folder or FileKind.Ps5Folder or FileKind.PspFolder or FileKind.VitaFolder;

        public string Stem => IsFolder ? System.IO.Path.GetFileName(Path)
            : Kind != FileKind.Cue && Parts.Count > 0 ? RenameFiles.StemOfPart(System.IO.Path.GetFileName(Path))! : System.IO.Path.GetFileNameWithoutExtension(Path);
    }
}
