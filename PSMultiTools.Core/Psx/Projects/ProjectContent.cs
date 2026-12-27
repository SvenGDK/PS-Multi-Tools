using PSMultiTools.Core.Common;
using PSMultiTools.Core.Formats;
using PSMultiTools.Core.Imaging;

namespace PSMultiTools.Core.Psx.Projects;

/// <summary>A picture of a project.</summary>
public enum ProjectPicture
{
    Cover,
    Background,
    Screenshot1,
    Screenshot2,
}

/// <summary>
/// Everything a project consists of besides its settings: texts, pictures, icon and discs. Loads them from the project folder and
/// writes all files that the console needs.
/// </summary>
public sealed class ProjectContent
{
    private readonly Dictionary<ProjectPicture, byte[]> pictures = [];
    private readonly HashSet<ProjectPicture> changed = [];

    private ProjectContent(PsxProject project) => Project = project;

    public PsxProject Project { get; }

    public IconSys Icon { get; private set; } = new();

    public InfoSys Info { get; private set; } = new();

    /// <summary>Chosen icon file (PS2 icon, not a Windows icon). Empty for none.</summary>
    public string IconSource { get; set; } = "";

    /// <summary>Reads what is there. A new project or a missing folder gives empty values.</summary>
    public static ProjectContent Load(PsxProject project)
    {
        var content = new ProjectContent(project);
        if (project.Folder.Length == 0 || !Directory.Exists(project.Folder)) return content;
        if (Find(project.PathOf("icon.sys")) is { } icon) content.Icon = IconSys.Parse(File.ReadAllBytes(icon));
        if (Find(project.PathOf("res", "info.sys")) is { } info) content.Info = InfoSys.Parse(File.ReadAllBytes(info));
        if (Find(project.PathOf(PsxProject.IconFile)) is { } list) content.IconSource = list;
        foreach (var picture in Enum.GetValues<ProjectPicture>())
            if (Find(PathOf(project, picture)) is { } file) content.pictures[picture] = File.ReadAllBytes(file);
        return content;

        static string? Find(string path) => File.Exists(path) ? path : null;
    }

    /// <summary>The picture as it was chosen or as it lies in the project folder.</summary>
    public byte[]? Picture(ProjectPicture picture) => pictures.GetValueOrDefault(picture);

    /// <summary>Takes over a picture in any format, or removes it with null.</summary>
    public void SetPicture(ProjectPicture picture, byte[]? data)
    {
        if (data is null) pictures.Remove(picture);
        else
        {
            Pictures.SizeOf(data);
            pictures[picture] = data;
        }
        changed.Add(picture);
    }

    /// <summary>Which pictures this kind of project has. Programs only have a cover.</summary>
    public static IReadOnlyList<ProjectPicture> PicturesOf(PsxProjectKind kind) => kind == PsxProjectKind.Homebrew ? [ProjectPicture.Cover] : Enum.GetValues<ProjectPicture>();

    /// <summary>Size of the large cover, and of the small one for lists.</summary>
    public static ((int Width, int Height) Large, (int Width, int Height) Small) CoverSizes(PsxProjectKind kind) => kind switch
    {
        PsxProjectKind.Homebrew => ((74, 108), (74, 108)),
        PsxProjectKind.Ps1Game => ((90, 200), (102, 108)),
        _ => ((140, 200), (74, 108)),
    };

    /// <summary>What is wrong with the values, or null. Checks everything that can be checked before files are written.</summary>
    public string? FindProblem()
    {
        var project = Project;
        if (project.Name.Trim().Length == 0) return T("Enter a name for the project.");
        if (project.Folder.Length == 0 || !Path.IsPathFullyQualified(project.Folder)) return T("Choose a folder for the project.");
        if (Icon.Remaining < 0) return T($"Title, subtitle and uninstall message together are {-Icon.Remaining} bytes too long. The console has room for {IconSys.MaxSize} bytes.");
        if (IconSource.Length > 0 && CheckIcon(IconSource) is { } iconProblem) return iconProblem;
        return project.Kind switch
        {
            PsxProjectKind.Homebrew => CheckProgram(project),
            PsxProjectKind.Ps1Game => CheckDiscs(project),
            _ when project.Source.Length == 0 => T("Choose the disc image of the game."),
            _ when PsxProject.ToStartFile(project.Id).Length == 0 => T("Enter the game ID in the form SLUS_123.45. The game cannot be installed without it."),
            _ => CheckImage(project),
        };
    }

    /// <summary>PS2 icons start like Windows icons, but have the number 1.0 at byte 12. They must fit into the header of the partition.</summary>
    public static string? CheckIcon(string path)
    {
        if (!File.Exists(path)) return T($"The icon {path} does not exist.");
        using var file = File.OpenRead(path);
        if (file.Length > Drives.PartitionHeader.MaxIconSize) return T($"The icon is too large. The maximum is {ByteSize.Format(Drives.PartitionHeader.MaxIconSize)}.");
        var head = file.ReadUpTo(0, 16).Bytes;
        return head.Length < 16 || head.U32Le(0) != 0x00010000 || head.U32Le(12) != 0x3F800000 ? T("This is not a PS2 icon. Windows icons do not work here. Choose an icon from a PS2 memory card.") : null;
    }

    /// <summary>Writes the project file and all files in the project folder. Discs of PS1 games are copied.</summary>
    public void Save(Operation operation)
    {
        if (FindProblem() is { } problem) throw new UserException(problem);
        var project = Project;
        operation.Begin(T("Saving the project"));
        Folders.Create(project.PathOf("res"));
        if (project.Kind != PsxProjectKind.Homebrew) Folders.Create(project.PathOf("res", "image"));

        SaveIcon();
        if (project.Kind == PsxProjectKind.Ps1Game) DiscCopies.Update(project, operation);
        OutputFile.WriteAllBytes(project.PathOf("SYSTEM.CNF"), ProjectTexts.SystemCnf);
        OutputFile.WriteAllBytes(project.PathOf("icon.sys"), Icon.ToBytes());
        OutputFile.WriteAllBytes(project.PathOf("res", "info.sys"), Info.ToBytes());
        foreach (var picture in changed) SavePicture(picture);
        changed.Clear();
        if (project.Kind != PsxProjectKind.Homebrew) SaveManual();
        project.Save();
    }

    private void SaveIcon()
    {
        string target = Project.PathOf(PsxProject.IconFile);
        if (IconSource.Length == 0) File.Delete(target);
        else if (!IsSameFile(IconSource, target)) OutputFile.WriteAllBytes(target, File.ReadAllBytes(IconSource));
        if (IconSource.Length > 0) IconSource = target;
    }

    private void SavePicture(ProjectPicture picture)
    {
        var project = Project;
        var sizes = CoverSizes(project.Kind);
        (string Path, (int Width, int Height) Size)[] targets = picture == ProjectPicture.Cover
            ? [(project.PathOf("res", "jkt_001.png"), sizes.Large), (project.PathOf("res", "jkt_002.png"), sizes.Small)]
            : [(PathOf(project, picture), (640, 350))];
        foreach (var (path, size) in targets)
        {
            if (!pictures.TryGetValue(picture, out byte[]? data)) { File.Delete(path); continue; }
            using var source = Pictures.Decode(data);
            using var sized = Pictures.Resize(source, size.Width, size.Height, PictureMode.Stretch, withoutTransparency: false);
            OutputFile.WriteAllBytes(path, PalettePng.Encode(sized));
        }
    }

    /// <summary>A manual without a page would show an error on the console, so it is only written when there is a screenshot.</summary>
    private void SaveManual()
    {
        string path = Project.PathOf("res", "man.xml");
        string[] pages = [.. new[] { "1.png", "2.png" }.Where(p => File.Exists(Project.PathOf("res", "image", p)))];
        if (pages.Length > 0) OutputFile.WriteAllBytes(path, ProjectTexts.Manual(Info.Title, pages));
        else File.Delete(path);
    }

    private static string PathOf(PsxProject project, ProjectPicture picture) => picture switch
    {
        // Programs were always edited through the small cover, both have the same size.
        ProjectPicture.Cover => project.PathOf("res", project.Kind == PsxProjectKind.Homebrew && !File.Exists(project.PathOf("res", "jkt_001.png")) ? "jkt_002.png" : "jkt_001.png"),
        ProjectPicture.Background => project.PathOf("res", "image", "0.png"),
        ProjectPicture.Screenshot1 => project.PathOf("res", "image", "1.png"),
        _ => project.PathOf("res", "image", "2.png"),
    };

    private static string? CheckProgram(PsxProject project)
    {
        string path = project.Source;
        if (path.Length == 0) return T("Choose the ELF file of the program.");
        // The prepared copy is enough when the original file was deleted.
        if (!File.Exists(path)) return ProjectPreparer.IsPrepared(project) ? null : T($"The program {path} does not exist.");
        return FileInspector.Identify(path) == FileKind.Elf || ProjectPreparer.IsWrapped(path) ? null : T($"{Path.GetFileName(path)} is not a PS2 program (ELF or KELF).");
    }

    private static string? CheckImage(PsxProject project)
    {
        // The texts and pictures of an installed game can change without its disc image.
        if (!File.Exists(project.Source)) return project.Partition.Length > 0 ? null : T($"The disc image {project.Source} does not exist.");
        try { return GameImage.Open(project.Source).Problem is { } problem ? T($"{Path.GetFileName(project.Source)} cannot be installed. {problem}") : null; }
        catch (UserException ex) { return ex.Message; }
    }

    private static string? CheckDiscs(PsxProject project)
    {
        if (project.Discs.Count == 0) return T("Choose at least one VCD file.");
        if (project.Discs.Count > PsxProject.MaxDiscs) return T($"A game can have at most {PsxProject.MaxDiscs} discs.");
        if (project.Discs.Distinct(StringComparer.OrdinalIgnoreCase).Count() != project.Discs.Count) return T("The same VCD file is in the list twice.");
        for (int i = 0; i < project.Discs.Count; i++)
        {
            string disc = project.Discs[i];
            if (!File.Exists(disc))
            {
                // The copy in the project folder is enough when the original file was deleted.
                if (File.Exists(project.PathOf(PsxProject.DiscName(i)))) continue;
                return T($"The file {disc} does not exist.");
            }
            if (FileInspector.Identify(disc) != FileKind.PopsImage) return T($"{Path.GetFileName(disc)} is not a VCD file. Convert the BIN and CUE files of the game to VCD first.");
        }
        return null;
    }

    internal static bool IsSameFile(string a, string b) => Path.GetFullPath(a).Equals(Path.GetFullPath(b), OperatingSystem.IsLinux() ? StringComparison.Ordinal : StringComparison.OrdinalIgnoreCase);
}

/// <summary>Keeps the copies IMAGE0.VCD to IMAGE3.VCD in the project folder up to date.</summary>
internal static class DiscCopies
{
    public static void Update(PsxProject project, Operation operation)
    {
        var discs = project.Discs;
        var copies = new List<(string Source, string Target, long Size)>();
        for (int i = 0; i < discs.Count; i++)
        {
            string target = project.PathOf(PsxProject.DiscName(i));
            if (File.Exists(discs[i]) && !ProjectContent.IsSameFile(discs[i], target) && !IsCopyOf(target, discs[i])) copies.Add((discs[i], target, ByteSize.OfFile(discs[i])));
        }

        // A new order can use one copy as the source of another. Writing all new files first keeps the sources readable.
        var finished = new List<OutputFile>();
        try
        {
            long total = copies.Sum(c => c.Size), done = 0;
            if (total > 0) DiskSpace.Require(project.Folder, total);
            foreach (var (source, target, size) in copies)
            {
                using var input = new FileStream(source, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 20, FileOptions.SequentialScan);
                var output = new OutputFile(target);
                finished.Add(output);
                input.CopyBytesTo(output.Stream, size, operation, done, total, T($"Copying {Path.GetFileName(source)}"));
                done += size;
            }
            for (int i = 0; i < copies.Count; i++)
            {
                finished[i].Commit();
                File.SetLastWriteTimeUtc(copies[i].Target, File.GetLastWriteTimeUtc(copies[i].Source));
            }
        }
        finally { foreach (var output in finished) output.Dispose(); }

        for (int i = discs.Count; i < PsxProject.MaxDiscs; i++)
        {
            string old = project.PathOf(PsxProject.DiscName(i));
            if (File.Exists(old) && !discs.Any(d => ProjectContent.IsSameFile(d, old))) File.Delete(old);
        }
        OutputFile.WriteAllBytes(project.PathOf("DISCS.TXT"), ProjectTexts.DiscsTxt(discs.Count));
    }

    /// <summary>A copy has the size and the time of its source, and the same data at some places. Discs of one game can have equal sizes.</summary>
    private static bool IsCopyOf(string target, string source)
    {
        var (a, b) = (new FileInfo(target), new FileInfo(source));
        if (!a.Exists || a.Size != b.Size || Math.Abs((a.LastWriteTimeUtc - b.LastWriteTimeUtc).TotalSeconds) > 3) return false;
        const int Block = 1 << 16, Places = 16;
        using var first = a.OpenRead();
        using var second = b.OpenRead();
        long last = Math.Max(0, a.Size - Block);
        for (int i = 0; i <= Places; i++)
            if (!first.ReadUpTo(last * i / Places, Block).AsSpan().SequenceEqual(second.ReadUpTo(last * i / Places, Block))) return false;
        return true;
    }
}
