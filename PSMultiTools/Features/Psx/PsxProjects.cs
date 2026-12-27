using PSMultiTools.Core.Common;
using PSMultiTools.Core.Psx.Projects;
using PSMultiTools.Dialogs;
using PSMultiTools.Services;

namespace PSMultiTools.Features.Psx;

/// <summary>The folder with the projects and what can be done with one, for all pages.</summary>
internal static class PsxProjects
{
    private const string FolderKey = "psx.projects";

    /// <summary>Raised after a project was saved, prepared, installed or deleted.</summary>
    public static PageEvent<bool> Changed { get; } = new();

    public static PsxProjectStore Store => new(AppHost.Settings.Values.GetValueOrDefault(FolderKey) is { Length: > 0 } folder ? folder : PsxProjectStore.DefaultFolder);

    public static void NotifyChanged() => Changed.Raise(true);

    public static void UseFolder(string folder)
    {
        AppHost.SettingsStore.Update(s => s.Values[FolderKey] = folder);
        NotifyChanged();
    }

    /// <summary>Id of the page that edits this kind of project.</summary>
    public static string EditorOf(PsxProjectKind kind) => kind switch { PsxProjectKind.Homebrew => "psx.app-project", PsxProjectKind.Ps1Game => "psx.ps1-project", _ => "psx.ps2-project" };

    public static void Edit(PsxProject project) => AppHost.Navigator.OpenTool(EditorOf(project.Kind), page => ((ProjectTool)page).Open(project));

    public static void OpenInstaller(PsxProject project) => AppHost.Navigator.OpenTool("psx.install", page => ((InstallTool)page).Show(project.File));

    /// <summary>Creates the program that the console starts. Offers to get the launcher for PS2 games when it is missing.</summary>
    public static async Task<bool> PrepareAsync(PsxProject project)
    {
        if (!await RequireLauncherAsync(project.Kind)) return false;
        var item = new ActivityItem { Title = T($"Prepare {project.Name}"), Icon = "Icon.PackageCheck", Detail = project.Folder };
        bool done = await AppHost.Activity.RunAsync(item, async operation =>
        {
            await ProjectPreparer.PrepareAsync(project, operation);
            return null;
        }, notify: false);
        if (done) AppHost.Toasts.Success(T($"{project.Name} is prepared and can be installed."));
        else if (item.IsFailed) await AppHost.Dialogs.MessageAsync(T("Project not prepared"), item.Status);
        NotifyChanged();
        return done;
    }

    /// <summary>OPL-Launcher starts PS2 games. It is not part of every download of the program.</summary>
    public static async Task<bool> RequireLauncherAsync(PsxProjectKind kind)
    {
        if (kind != PsxProjectKind.Ps2Game || !ProjectPreparer.NeedsLauncher) return true;
        string? answer = await AppHost.Dialogs.ChooseAsync(T("OPL-Launcher is missing"), T($"PS2 games are started by OPL-Launcher. The file is not in the Tools folder. Download it from GitHub or choose a file on this computer."),
            new DialogChoice("cancel", T("Cancel")), new DialogChoice("choose", T("Choose file")), new DialogChoice("download", T("Download"), IsPrimary: true));
        string target = Path.Combine(ProjectPreparer.OwnFiles, ProjectPreparer.Launcher);
        switch (answer)
        {
            case "download":
                Folders.Create(ProjectPreparer.OwnFiles);
                var result = await AppHost.Downloads.StartAsync(new DownloadRequest(ProjectPreparer.LauncherUrl, "OPL-Launcher") { Folder = ProjectPreparer.OwnFiles, FileName = ProjectPreparer.Launcher, Overwrite = true });
                return result.Path is not null && File.Exists(target);
            case "choose" when await AppHost.Files.OpenFileAsync("OPL-Launcher", "psx.launcher", new FileType(T("PS2 programs"), "*.elf", "*.kelf")) is { } file:
                // A wrapped file keeps its other name, so it is used without wrapping it again.
                if (ProjectPreparer.IsWrapped(file)) target = Path.Combine(ProjectPreparer.OwnFiles, ProjectPreparer.WrappedLauncher);
                OutputFile.WriteAllBytes(target, await File.ReadAllBytesAsync(file));
                return true;
            default: return false;
        }
    }

    /// <summary>Deletes a project after a question. The folder is only deleted when the user wants it.</summary>
    public static async Task<bool> DeleteAsync(PsxProject project)
    {
        bool hasFolder = Directory.Exists(project.Folder);
        string? answer = await AppHost.Dialogs.ChooseAsync(T("Delete project"), hasFolder
            ? T($"Delete the project {project.Name}? You can keep its folder {project.Folder} with the texts, pictures and copies of discs, or delete it, too. An installed game stays on the drive of the console.")
            : T($"Delete the project {project.Name}? An installed game stays on the drive of the console."),
            [new DialogChoice("cancel", T("Cancel")), new DialogChoice("project", hasFolder ? T("Delete project only") : T("Delete project"), IsDangerous: true), .. hasFolder ? new[] { new DialogChoice("all", T("Delete project and folder"), IsDangerous: true) } : []]);
        if (answer is not ("project" or "all")) return false;
        try
        {
            bool complete = await Task.Run(() => PsxProjectStore.Delete(project, withFolder: answer == "all"));
            AppHost.Toasts.Success(complete ? T($"{project.Name} was deleted.") : T($"{project.Name} was deleted. {project.Folder} has other files and was kept."));
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { await AppHost.Dialogs.ErrorAsync(T("Project not deleted"), ex); }
        NotifyChanged();
        return true;
    }
}
