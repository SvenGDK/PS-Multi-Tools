using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.External;
using PSMultiTools.Core.Formats;

namespace PSMultiTools.Core.Psx.Projects;

/// <summary>
/// Puts the program into the project folder that the console starts: the wrapped homebrew, POPSTARTER for PS1 games or OPL-Launcher for PS2 games.
/// </summary>
public static class ProjectPreparer
{
    public const string PopStarter = "POPSTARTER.KELF";
    public const string WrappedLauncher = "EXECUTE.KELF";
    public const string Launcher = "OPL-Launcher.elf";
    public const string WrapperData = "KRYPTO.KHN";
    public const string LauncherUrl = "https://github.com/ps2homebrew/OPL-Launcher/releases/download/latest/OPL-Launcher.elf";

    /// <summary>Folder for files that were downloaded or chosen later, because the program folder can be write-protected.</summary>
    public static string OwnFiles => Path.Combine(AppPaths.UserData, "PSX");

    /// <summary>A data file in the tools folder or in the folder of the user, or null.</summary>
    public static string? FindFile(string name) => new[] { AppPaths.Tool(name), Path.Combine(OwnFiles, name) }.FirstOrDefault(File.Exists);

    /// <summary>The PS2 launcher is missing in both forms and has to be downloaded or chosen first.</summary>
    public static bool NeedsLauncher => FindFile(WrappedLauncher) is null && FindFile(Launcher) is null;

    /// <summary>True when the project folder has everything the console starts.</summary>
    public static bool IsPrepared(PsxProject project) => project.IsPrepared && File.Exists(project.PathOf(PsxProject.ProgramFile));

    /// <summary>Creates EXECUTE.KELF and marks the project as prepared.</summary>
    public static async Task PrepareAsync(PsxProject project, Operation operation)
    {
        string target = project.PathOf(PsxProject.ProgramFile);
        if (!Directory.Exists(project.Folder)) throw new UserException(T($"The project folder {project.Folder} does not exist. Edit and save the project first."));
        switch (project.Kind)
        {
            case PsxProjectKind.Ps1Game:
                Copy(FindFile(PopStarter) ?? throw Missing(PopStarter, T("It starts PS1 games on the console.")), target);
                break;
            case PsxProjectKind.Ps2Game when FindFile(WrappedLauncher) is { } ready:
                Copy(ready, target);
                break;
            case PsxProjectKind.Ps2Game:
                await WrapAsync(FindFile(Launcher) ?? throw Missing(Launcher, T("It starts PS2 games on the console.")), target, operation).ConfigureAwait(false);
                break;
            default:
                if (!File.Exists(project.Source)) throw new UserException(T($"The program {project.Source} does not exist."));
                if (IsWrapped(project.Source)) Copy(project.Source, target);
                else await WrapAsync(project.Source, target, operation).ConfigureAwait(false);
                break;
        }
        project.IsPrepared = true;
        project.Save();
        operation.Log(T($"{target} was created."));
    }

    /// <summary>A program that is wrapped already: the header names its own length.</summary>
    public static bool IsWrapped(string path)
    {
        using var file = File.OpenRead(path);
        if (file.Length < 0x100) return false;
        var head = file.ReadAt(0, 0x20).Bytes;
        return head[0] == 1 && head.U16Le(0x14) is >= 0x40 and <= 0x800 && (head.U32Le(0x10) + head.U16Le(0x14) == file.Length || FileNames.HasExtension(path, ".kelf"));
    }

    /// <summary>SCEDoormat needs the data file in its own folder and reports errors only as text.</summary>
    private static async Task WrapAsync(string elf, string target, Operation operation)
    {
        if (FileInspector.Identify(elf) != FileKind.Elf) throw new UserException(T($"{Path.GetFileName(elf)} is not an ELF program."));
        var tool = ExternalTool.Bundled("SCEDoormat_NoME");
        tool.Require();
        if (!File.Exists(AppPaths.Tool(WrapperData))) throw Missing(WrapperData, T("Programs cannot be wrapped for the console without it."));
        operation.Begin(T($"Wrapping {Path.GetFileName(elf)}"));
        string temporary = Path.Combine(Path.GetDirectoryName(target)!, $".{Guid.NewGuid():N}.part");
        try
        {
            var run = await tool.RunAsync([elf, temporary], operation).ConfigureAwait(false);
            if (!File.Exists(temporary) || ByteSize.OfFile(temporary) < ByteSize.OfFile(elf)) throw new UserException(Sentences(T($"{Path.GetFileName(elf)} could not be wrapped."), run.LastLine));
            File.Move(temporary, target, overwrite: true);
        }
        finally { File.Delete(temporary); }
    }

    private static void Copy(string source, string target)
    {
        if (!ProjectContent.IsSameFile(source, target)) OutputFile.WriteAllBytes(target, File.ReadAllBytes(source));
    }

    private static UserException Missing(string name, string purpose) => new(T($"{name} is missing. {purpose} Put the file into {AppPaths.Tools} or {OwnFiles}."));
}
