using PSMultiTools.Core.Common;
using PSMultiTools.Core.Formats;
using PSMultiTools.Core.Packages;
using PSMultiTools.Core.Ps3;
using PSMultiTools.Services;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps3;

/// <summary>Extracts packages of PS3 and PSP.</summary>
public sealed class Ps3PackageTool : FormTool
{
    private readonly FileField package = new(T("Package"), new FileType(T("Packages"), "*.pkg")) { IsRequired = true, DialogKey = "ps3.pkg" };
    private readonly GameCardField card = new();
    private readonly FolderField target = new(T("Save to")) { DialogKey = "ps3.extracted", Help = T("Empty: a folder with the name of the package next to it.") };

    public Ps3PackageTool()
    {
        RunLabel = T("Extract");
        AddSection(null, package, card, target);
        package.Changed += path => _ = card.ShowAsync(path, () => Read(path), T("This is not a package for PS3 or PSP."));
    }

    protected override string JobTitle => T($"Extract {Path.GetFileName(package.Value)}");

    private string Folder => target.IsEmpty ? Path.Combine(Path.GetDirectoryName(Path.GetFullPath(package.Value))!, Path.GetFileNameWithoutExtension(package.Value)) : target.Value;

    public override void UseFiles(IReadOnlyList<string> files)
    {
        Result = null;
        package.TryDrop(files[0]);
    }

    /// <summary>Opens the page with a package and starts at once.</summary>
    internal static void Extract(string path) => AppHost.Navigator.OpenTool("ps3.pkg", tool =>
    {
        tool.UseFiles([path]);
        ((Ps3PackageTool)tool).RunCommand.Execute(null);
    });

    protected override async Task<string?> ValidateAsync()
        => await Questions.CanFillAsync(Folder, T("Extract")) ? null : "";

    protected override Task<ToolResult?> ExecuteAsync(Operation operation)
    {
        string folder = Folder;
        using var file = Open(package.Value);
        file.Extract(folder, operation);
        int count = file.Entries.Count(e => !e.IsFolder);
        return Task.FromResult<ToolResult?>(new ToolResult(T(count, $"{count} file was extracted.", $"{count} files were extracted.")) { OutputPath = folder });
    }

    private static GameCard Read(string path)
    {
        using var file = Open(path);
        var sfo = file.ReadSfo();
        string title = Ps3GameFolder.TitleOf(sfo), firmware = sfo is null ? "" : SfoKeys.Firmware(sfo);
        int count = file.Entries.Count(e => !e.IsFolder);
        string[] facts = [file.ContentId, ByteSize.Format(file.Size), count > 0 ? Counts.Files(count) : "", firmware.Length > 0 ? T($"needs firmware {firmware}") : ""];
        string description = ListOf(facts);
        if (file.FilesProblem is { } problem) description += "\n" + problem;
        else if (!file.IsComplete) description += "\n" + T($"The package is incomplete: {ByteSize.Format(file.Size)} of {ByteSize.Format(file.ExpectedSize)}.");
        return new GameCard(title.Length > 0 ? title : Path.GetFileName(path), description, file.ReadFile("ICON0.PNG", 8 << 20));
    }

    private static NpPackage Open(string path)
    {
        var file = NpPackage.Open(path);
        if (file.Platform != NpPlatform.Vita) return file;
        file.Dispose();
        throw new UserException(T("This package is for the PS Vita. Use the tool \"PS Vita package extractor\"."));
    }
}
