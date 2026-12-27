using PSMultiTools.Core.Common;
using PSMultiTools.Core.Ps2;
using PSMultiTools.Services;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps1Ps2;

/// <summary>STAR packages of the PSX package manager.</summary>
public sealed class StarTool : ArchiveTool
{
    private static readonly FileType Stars = new(Mark("STAR packages"), "*.star");
    private readonly FolderField source = new(T("Folder with the files"))
    {
        IsRequired = true, MustExist = true, DialogKey = "ps2.star.extracted", Help = T("metadata.xml and install.txt of a package belong directly in this folder."),
    };
    private readonly SaveField target = new(T("Save package to"), Stars) { IsRequired = true, DialogKey = "ps2.star" };
    private string output = "";

    public StarTool() : base(Stars, "ps2.star")
    {
        AddFields(source, target);
        var suggestion = new TargetSuggestion(target);
        source.Changed += path =>
        {
            if (!Directory.Exists(path)) return;
            string folder = Path.TrimEndingDirectorySeparator(Path.GetFullPath(path)), name = Path.GetFileName(folder);
            if (name.EndsWith("_extracted", StringComparison.OrdinalIgnoreCase)) name = name[..^"_extracted".Length];
            if (name.Length > 0 && Path.GetDirectoryName(folder) is { } parent) suggestion.Set(Path.Combine(parent, name + ".star"));
        };
    }

    protected override IReadOnlyList<ArchiveRow> ReadRows(string path) => [.. StarArchive.Read(path).Select(e => new ArchiveRow(e.Path, "", e.Size, e.Sha1))];

    protected override IReadOnlyList<string> TargetsIn(string path, string targetFolder) => [.. StarArchive.Read(path).Select(e => FileNames.CombineInside(targetFolder, e.Path))];

    protected override ToolResult Extract(string path, string targetFolder, IReadOnlySet<int>? positions, Operation operation)
    {
        int count = StarArchive.Extract(path, targetFolder, operation, positions);
        return new ToolResult(T(count, $"{count} file was extracted and checked.", $"{count} files were extracted and checked.")) { OutputPath = targetFolder };
    }

    protected override async Task<string?> ValidateCreateAsync()
    {
        if (await AppHost.Dialogs.ResolveTargetAsync(target.Value) is not { } path) return "";
        output = path;
        return null;
    }

    protected override ToolResult Create(Operation operation)
    {
        int count = StarArchive.Create(source.Value, output, operation);
        return new ToolResult(T(count, $"{Path.GetFileName(output)} with {count} file was created.", $"{Path.GetFileName(output)} with {count} files was created.")) { OutputPath = output };
    }
}
