using PSMultiTools.Core.Common;
using PSMultiTools.Core.External;
using PSMultiTools.Core.Packages;
using PSMultiTools.Services;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Vita;

/// <summary>Unpacks PS Vita packages with the external program pkg2zip. The zRIF license key is typed by the user.</summary>
public sealed class VitaPkgTool : FormTool
{
    private readonly FileField pkg = new(T("PS Vita package"), new FileType(T("Packages"), "*.pkg")) { IsRequired = true, DialogKey = "vita.pkg" };
    private readonly FolderField target = new(T("Output folder")) { IsRequired = true, DialogKey = "vita.pkg.out", Help = T("The files are written here.") };
    private readonly TextField zrif = new(T("zRIF key (optional)")) { IsCode = true, IsMultiline = true, Placeholder = T("Paste the zRIF key of the game"), Help = T("A Vita game needs its zRIF key to be usable. PSP, PS1 and theme packages need none. PS Multi Tools does not look up keys.") };
    private readonly InfoField info = new(T("Package"));

    public VitaPkgTool()
    {
        RunLabel = T("Extract");
        AddSection(null, pkg, target);
        AddSection(T("License"), zrif);
        packageSection = AddSection(T("Package"), info);
        packageSection.IsVisible = false;
        pkg.Changed += _ => ReadInfo();
    }

    public override void UseFiles(IReadOnlyList<string> files)
    {
        if (files.Count > 0 && pkg.TryDrop(files[0])) ReadInfo();
    }

    protected override Task<string?> ValidateAsync()
    {
        if (!Pkg2Zip.Exists) return Task.FromResult<string?>(T($"The program {Path.GetFileName(Pkg2Zip.Path)} is missing. Put it into {Path.GetDirectoryName(Pkg2Zip.Path)}."));
        if (zrif.Value.Length > 0 && zrif.Value.Any(char.IsWhiteSpace)) zrif.Text = new string([.. zrif.Value.Where(c => !char.IsWhiteSpace(c))]);
        return Task.FromResult<string?>(null);
    }

    protected override async Task<ToolResult?> ExecuteAsync(Operation operation)
    {
        Folders.Create(target.Value);
        // pkg2zip writes below its working directory, so it is set to the output folder.
        var arguments = zrif.Value.Length > 0 ? new[] { "-x", pkg.Value, zrif.Value } : ["-x", pkg.Value];
        operation.Begin(T("Extracting the package"));
        var run = await Pkg2Zip.RunAsync(arguments, operation, new ToolRunOptions { WorkingDirectory = target.Value }).ConfigureAwait(false);
        bool done = run.Output.Contains("done!", StringComparison.OrdinalIgnoreCase);
        if (!done)
        {
            if (run.LastLine.Contains("zRIF content id", StringComparison.OrdinalIgnoreCase)) throw new UserException(T("The zRIF key belongs to another game. Use the key of this package."));
            throw new UserException(T($"pkg2zip could not extract the package. {run.LastLine}"));
        }
        return new ToolResult(T($"The package was extracted into {Path.GetFileName(target.Value)}.")) { OutputPath = target.Value };
    }

    private static ExternalTool Pkg2Zip => ExternalTool.Bundled("pkg2zip");

    private readonly FormSection packageSection;

    private void ReadInfo()
    {
        info.Text = "";
        packageSection.IsVisible = !pkg.IsEmpty && File.Exists(pkg.Value);
        if (pkg.IsEmpty || !File.Exists(pkg.Value)) return;
        try
        {
            using var package = NpPackage.Open(pkg.Value);
            string title = package.ReadSfo()?.Text("TITLE") ?? "";
            info.Text = ListOf([title, package.TitleId, T($"{package.Platform} package"), package.IsComplete ? "" : T("incomplete")]);
        }
        catch (Exception ex) when (ex is UserException or IOException) { info.Text = UserException.Describe(ex); }
    }
}
