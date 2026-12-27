using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Psx.Projects;

/// <summary>A project file that could not be read.</summary>
public sealed record BrokenProject(string File, string Reason);

/// <summary>The folder with all project files. Projects of earlier versions next to the program are found as well.</summary>
public sealed class PsxProjectStore
{
    public PsxProjectStore(string folder) => Folder = folder;

    /// <summary>Folder for new projects.</summary>
    public string Folder { get; }

    /// <summary>Where versions before 17 kept their projects.</summary>
    public static string LegacyFolder => Path.Combine(AppPaths.Base, "Projects");

    /// <summary>The old folder when it exists, otherwise a folder in the documents of the user.</summary>
    public static string DefaultFolder
    {
        get
        {
            if (Directory.Exists(LegacyFolder)) return LegacyFolder;
            string documents = Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments);
            return Path.Combine(documents.Length > 0 ? documents : AppPaths.UserData, "PSX Projects");
        }
    }

    /// <summary>Reads all projects, sorted by name.</summary>
    public (IReadOnlyList<PsxProject> Projects, IReadOnlyList<BrokenProject> Broken) Load()
    {
        var projects = new List<PsxProject>();
        var broken = new List<BrokenProject>();
        foreach (string folder in new[] { Folder, LegacyFolder }.Distinct(StringComparer.OrdinalIgnoreCase).Where(Directory.Exists))
        {
            foreach (string file in Directory.EnumerateFiles(folder, "*" + PsxProject.FileExtension, FileNames.TopFiles))
            {
                try { projects.Add(PsxProject.Load(file)); }
                catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or UserException)
                {
                    AppLog.Error($"The project {file} could not be read", ex);
                    broken.Add(new BrokenProject(file, UserException.Describe(ex)));
                }
            }
        }
        projects.Sort((a, b) => string.Compare(a.Name, b.Name, StringComparison.CurrentCultureIgnoreCase));
        return (projects, broken);
    }

    /// <summary>Path of the file for a new project. A name that is taken gets a number.</summary>
    public string FileFor(string name) => FileNames.MakeUnique(Path.Combine(Folder, FileNames.Clean(name, "Project") + PsxProject.FileExtension));

    /// <summary>Suggested project folder: "Gran Turismo 4 [SLUS-20946]".</summary>
    public string FolderFor(string name, string titleId) => Path.Combine(Folder, FileNames.Clean(titleId.Length > 0 ? $"{name} [{titleId}]" : name, "Project"));

    /// <summary>Deletes the project file and, when wanted, its folder. A folder that contains other files than those of a project stays.</summary>
    /// <returns>False when the folder was kept because it has other files.</returns>
    public static bool Delete(PsxProject project, bool withFolder)
    {
        bool complete = true;
        if (withFolder && Directory.Exists(project.Folder))
        {
            foreach (string name in (string[])["SYSTEM.CNF", "icon.sys", PsxProject.IconFile, PsxProject.ProgramFile, "DISCS.TXT", .. Enumerable.Range(0, PsxProject.MaxDiscs).Select(PsxProject.DiscName)])
                File.Delete(project.PathOf(name));
            // The old installer left a copy of hdl_dump in every project folder.
            File.Delete(project.PathOf("hdl_dump.exe"));
            foreach (string name in (string[])["info.sys", "man.xml", "jkt_001.png", "jkt_002.png", "jkt_cp.png", "notice.jpg", "image/0.png", "image/1.png", "image/2.png"])
                if (Directory.Exists(Path.GetDirectoryName(project.PathOf(["res", .. name.Split('/')])))) File.Delete(project.PathOf(["res", .. name.Split('/')]));
            foreach (string folder in (string[])[project.PathOf("res", "image"), project.PathOf("res"), project.Folder])
                if (Directory.Exists(folder) && !Directory.EnumerateFileSystemEntries(folder).Any()) Directory.Delete(folder);
            complete = !Directory.Exists(project.Folder);
        }
        if (project.File.Length > 0) File.Delete(project.File);
        return complete;
    }
}
