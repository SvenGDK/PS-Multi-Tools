using LibProsperoPkg.Content;
using LibProsperoPkg.PKG;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Packages;

/// <summary>What the check of an app folder has found.</summary>
/// <param name="CanBePacked">The app starts from a package that is built from this folder.</param>
/// <param name="HasUnsigned">There are programs without a signature.</param>
public sealed record Ps5LaunchReport(CheckReport Report, bool CanBePacked, bool HasUnsigned);

/// <summary>Tells whether the app in a folder can start, from a package and from the folder itself. Built on LibProsperoPkg.</summary>
public static class Ps5LaunchCheck
{
    private const string MainProgram = "eboot.bin";
    private const string CopiesFolder = "decrypted/";
    private const int MostLines = 10;

    public static Ps5LaunchReport Run(string folder, Operation operation)
    {
        operation.Begin(T("Reading the programs"));
        folder = Path.GetFullPath(folder);
        List<CheckLine> lines = [];
        var param = ReadParam(folder, lines);
        var report = ProsperoLaunchReadiness.InspectFiles(folder, FindPrograms(folder, operation));
        var replaced = param is null ? [] : Ps5Project.FromFolder(folder).ReplacedPrograms.ToHashSet(StringComparer.OrdinalIgnoreCase);

        // The package builder signs plain programs. A console does not do that for a folder.
        var unsigned = report.Modules.Where(m => m.Kind == ModuleAuthorityKind.RawElf).ToList();
        var copied = report.Modules.Where(m => !m.WillRunOnDebugConsole && replaced.Contains(m.Path)).ToList();
        var others = report.Modules.Except(unsigned).Except(copied).ToList();

        lines.AddRange(DescribeStart(report, param, param is { Category: null }));
        lines.AddRange(DescribePrograms(others, operation));
        if (unsigned.Count > 0) lines.Add(new CheckLine(CheckState.Warning, T("Not signed"), Sentences(Sentence(Names(unsigned)), T("Building a package signs them. For a folder, use \"Fake sign programs\"."))));
        if (copied.Count > 0) lines.Add(new CheckLine(CheckState.Warning, T("Encrypted"), Sentences(Sentence(Names(copied)), T("A package uses their readable copies from the folder \"decrypted\"."))));
        if (report.HasParamSfo) lines.Add(new CheckLine(CheckState.Warning, "param.sfo", T("The PS5 does not start apps that contain this file. A package leaves it out.")));
        foreach (var module in unsigned.Concat(copied)) operation.Log(Titled(module.Path, FromLibrary(module.Note)));

        bool canBePacked = lines.All(l => l.State != CheckState.Wrong), canStart = canBePacked && unsigned.Count + copied.Count == 0 && !report.HasParamSfo;
        var (state, summary) = canStart ? (CheckState.Right, T("All programs can start from a package and from the folder."))
            : canBePacked ? (CheckState.Warning, T("All programs can start from a package, but not from the folder.")) : (CheckState.Wrong, T("The app cannot start."));
        // Add-ons and links have nothing that could start.
        if (canStart && !report.HasEboot) summary = T("Everything is ready for a package.");
        return new Ps5LaunchReport(new CheckReport(state, summary, lines), canBePacked, unsigned.Count > 0);
    }

    /// <summary>The programs of a project that cannot start from its package, as a text for the user. Null when all of them can.</summary>
    public static string? FindProblem(Ps5Project project)
    {
        var wrong = ProsperoLaunchReadiness.InspectFiles("", project.ReadContent()).Modules.Where(m => !m.WillRunOnDebugConsole).ToList();
        return wrong.Count == 0 ? null : wrong.Count == 1 ? Titled(wrong[0].Path, FromLibrary(wrong[0].Note)) : Sentences(T(wrong.Count, $"{Names(wrong)} cannot start.", $"{Names(wrong)} cannot start."), T("Such programs are usually still encrypted."));
    }

    /// <summary>Tells whether the app has a program to start.</summary>
    internal static IEnumerable<CheckLine> DescribeStart(ProsperoLaunchReadinessReport report, Ps5ParamInfo? param, bool isAddOn)
    {
        if (report.HasEboot && !report.Modules.Any(m => m.Path.Equals(MainProgram, StringComparison.OrdinalIgnoreCase))) yield return new CheckLine(CheckState.Wrong, MainProgram, T("This is not a program."));
        else if (report.HasEboot) yield break;
        else if (param is { DeeplinkUri.Length: > 0 }) yield return new CheckLine(CheckState.Right, T("Address"), T($"The app opens {param.DeeplinkUri} and needs no program."));
        else if (isAddOn) yield return new CheckLine(CheckState.Right, T("Add-on"), T("It belongs to a game and needs no program."));
        else yield return new CheckLine(CheckState.Wrong, MainProgram, T("The file is missing. It is the program of the app."));
    }

    /// <summary>One line for all programs that are right, one for all that are encrypted, and one for each of the others.</summary>
    internal static IEnumerable<CheckLine> DescribePrograms(IReadOnlyList<ModuleLaunchReadiness> programs, Operation operation)
    {
        foreach (var program in programs) operation.Log(Titled(program.Path, FromLibrary(program.Note)));
        int right = programs.Count(p => p.WillRunOnDebugConsole);
        if (right > 0) yield return new CheckLine(CheckState.Right, T("Programs"), T(right, $"{right} program is fake-signed.", $"{right} programs are fake-signed."));
        // Games from a disc or from the store have all of their programs encrypted.
        var encrypted = programs.Where(p => p.Kind == ModuleAuthorityKind.SignedEncrypted).ToList();
        if (encrypted.Count > 0) yield return new CheckLine(CheckState.Wrong, T("Encrypted"), T(encrypted.Count, $"{Names(encrypted)} cannot start.", $"{Names(encrypted)} cannot start."));
        var wrong = programs.Where(p => !p.WillRunOnDebugConsole).Except(encrypted).ToList();
        foreach (var program in wrong.Take(MostLines)) yield return new CheckLine(CheckState.Wrong, program.Path, FromLibrary(program.Note));
        if (wrong.Count > MostLines) yield return new CheckLine(CheckState.Wrong, T("More programs"), T(wrong.Count - MostLines, $"{wrong.Count - MostLines} more cannot start. The log names it.", $"{wrong.Count - MostLines} more cannot start. The log names them."));
    }

    private static Ps5ParamInfo? ReadParam(string folder, List<CheckLine> lines)
    {
        string path = Path.Combine(folder, "sce_sys", "param.json");
        try
        {
            if (!File.Exists(path)) throw new UserException(T("The file is missing from the folder sce_sys. The console needs it."));
            var param = Ps5ParamInfo.Parse(File.ReadAllText(path));
            lines.Add(new CheckLine(CheckState.Right, "param.json", $"{(param.Title.Length > 0 ? param.Title : T("No title"))}, {param.TitleId}"));
            return param;
        }
        catch (UserException ex)
        {
            lines.Add(new CheckLine(CheckState.Wrong, "param.json", ex.Message));
            return null;
        }
    }

    /// <summary>All programs and libraries that the console would load, and the two files that decide about the start.</summary>
    private static ProsperoSourceTree FindPrograms(string folder, Operation operation)
    {
        List<ProsperoSourceFile> files = [];
        foreach (string path in FolderTree.Paths(folder))
        {
            operation.ThrowIfCancelled();
            string name = Path.GetRelativePath(folder, path).Replace(Path.DirectorySeparatorChar, '/');
            if (!name.StartsWith(CopiesFolder, StringComparison.OrdinalIgnoreCase)
                && (FileNames.HasExtension(name, ".prx", ".sprx") || name.ToLowerInvariant() is MainProgram or "sce_sys/param.json" or "sce_sys/param.sfo")) files.Add(new ProsperoSourceFile(name, path));
        }
        return new ProsperoSourceTree([], files);
    }

    private static string Names(List<ModuleLaunchReadiness> programs)
        => FirstOf([.. programs.Select(p => p.Path)], 5);
}
