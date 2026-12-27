using System.Text.RegularExpressions;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Packages;

namespace PSMultiTools.Features.Ps5Packages;

/// <summary>Builds a package from a project, with the own builder or with the publishing tools of the user.</summary>
internal static partial class PackageBuild
{
    private const string FinishedText = "Create image Process finished";

    /// <summary>The own builder with LibProsperoPkg.</summary>
    public static Ps5BuildResult Run(Ps5Project project, string target, bool compress, Operation operation) => Ps5PackageBuilder.Build(project, target, compress, operation);

    /// <summary>prospero-pub-cmd.exe of the official tool kit.</summary>
    public static async Task<Ps5BuildResult> RunPublishingToolsAsync(OwnedProgram program, Ps5Project project, string target, Operation operation)
    {
        project.ListFiles(out _);
        string folder = Path.GetDirectoryName(Path.GetFullPath(target))!, name = Guid.NewGuid().ToString("N");
        Folders.Create(folder);
        // The program gets a copy of the project with full paths, and a new name for the package, so an old one stays when the build fails.
        string projectFile = Path.Combine(AppPaths.CacheFolder("Packages"), name + ".gp5"), part = Path.Combine(folder, $".{name}.pkg");
        var notes = new List<string>();
        try
        {
            OutputFile.WriteAllBytes(projectFile, project.ToBytes(OwnedProgram.PathFor));
            operation.Begin(T("Building the package"));
            var run = await program.RunAsync(["img_create", "--oformat", "nwonly", OwnedProgram.PathFor(projectFile), OwnedProgram.PathFor(part)], operation, line =>
            {
                if (Percent().Match(line) is { Success: true } match)
                    operation.Report(int.Parse(match.Groups[1].Value, System.Globalization.CultureInfo.InvariantCulture), 100, T("Building the package"));
                else if (line.Contains("[Warn]", StringComparison.OrdinalIgnoreCase)) notes.Add(line[(line.IndexOf(']') + 1)..].Trim());
            });
            if (!run.Succeeded || !File.Exists(part) || !run.Output.Contains(FinishedText, StringComparison.OrdinalIgnoreCase)
                || run.Output.Contains("finished with error", StringComparison.OrdinalIgnoreCase))
            {
                string reason = (run.Output + "\n" + run.Errors).Split('\n').FirstOrDefault(l => l.Contains("[Error]", StringComparison.OrdinalIgnoreCase)) ?? run.LastLine;
                throw new UserException(Sentences(T("The publishing tools could not build the package."), reason[(reason.IndexOf(']') + 1)..].Trim()));
            }
            long size = ByteSize.OfFile(part);
            File.Move(part, target, overwrite: true);
            return new Ps5BuildResult(target, size, notes);
        }
        finally
        {
            File.Delete(projectFile);
            File.Delete(part);
            File.Delete(part + ".naps_metric.json");
        }
    }

    [GeneratedRegex(@"\b(\d{1,3})\s?%", RegexOptions.CultureInvariant)]
    private static partial Regex Percent();
}
