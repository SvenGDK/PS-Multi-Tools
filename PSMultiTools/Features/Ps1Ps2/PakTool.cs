using System.Globalization;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Ps2;
using PSMultiTools.Services;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps1Ps2;

/// <summary>PAK archives of PS2 utility discs and PSX update discs.</summary>
public sealed class PakTool : ArchiveTool
{
    private static readonly FileType Paks = new(Mark("PAK archives"), "*.pak");
    private readonly FileField manifest = new(T("Manifest"), new FileType(T("Manifests"), "*.txt", "*.lst", "*.csv"))
    {
        IsRequired = true, DialogKey = "archive.manifests",
        Help = T("Text file with one line per file: path, semicolon and four letters, for example \"IMG/LOGO.GF;DATA\". \"Save manifest\" writes such a file for an existing archive."),
    };
    private readonly FolderField source = new(T("Folder with the files"))
    {
        MustExist = true, DialogKey = "ps2.pak.extracted", Help = T("The paths in the manifest start here. Empty: the folder of the manifest."),
    };
    private readonly SaveField target = new(T("Save archive to"), Paks) { IsRequired = true, DialogKey = "ps2.pak" };
    private string output = "";

    public PakTool() : base(Paks, "ps2.pak")
    {
        AddFields(manifest, source, target);
        var suggestion = new TargetSuggestion(target);
        manifest.Changed += path => suggestion.SetNextTo(path, ".pak");
    }

    public override bool HasKinds => true;

    protected override IReadOnlyList<ArchiveRow> ReadRows(string path)
    {
        using var archive = PakArchive.Open(path);
        return [.. archive.Entries.Select(e => new ArchiveRow(e.Path, e.Ident, e.Size, e.Crc32.ToString("X8", CultureInfo.InvariantCulture)))];
    }

    protected override IReadOnlyList<string> TargetsIn(string path, string targetFolder)
    {
        using var archive = PakArchive.Open(path);
        return archive.TargetsIn(targetFolder);
    }

    protected override ToolResult Extract(string path, string targetFolder, IReadOnlySet<int>? positions, Operation operation)
    {
        using var archive = PakArchive.Open(path);
        int errors = archive.Extract(targetFolder, operation, positions), count = positions?.Count ?? archive.Entries.Count;
        // Names with ".." move the folder that the manifest refers to.
        string start = archive.BaseFolder(targetFolder);
        if (start != targetFolder) operation.Log(T($"The names in the manifest start in {start}"));
        string text = T(count, $"{count} file was extracted.", $"{count} files were extracted.");
        if (errors > 0) text = Sentences(text, T(errors, $"{errors} of them has a wrong checksum. The archive is damaged. The log shows which one.", $"{errors} of them have a wrong checksum. The archive is damaged. The log shows which ones."));
        return new ToolResult(text) { IsWarning = errors > 0, OutputPath = targetFolder };
    }

    protected override string ReadManifest(string path)
    {
        using var archive = PakArchive.Open(path);
        return archive.CreateManifest();
    }

    protected override async Task<string?> ValidateCreateAsync()
    {
        if (await AppHost.Dialogs.ResolveTargetAsync(target.Value) is not { } path) return "";
        output = path;
        return null;
    }

    protected override ToolResult Create(Operation operation)
    {
        var sources = PakArchive.ReadManifest(manifest.Value);
        PakArchive.Create(output, sources, source.IsEmpty ? Path.GetDirectoryName(Path.GetFullPath(manifest.Value))! : source.Value, operation);
        return new ToolResult(T(sources.Count, $"{Path.GetFileName(output)} with {sources.Count} file was created.", $"{Path.GetFileName(output)} with {sources.Count} files was created.")) { OutputPath = output };
    }
}
