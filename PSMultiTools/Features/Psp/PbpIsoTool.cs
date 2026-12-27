using PSMultiTools.Core.Common;
using PSMultiTools.Core.Packages;
using PSMultiTools.Services;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Psp;

/// <summary>Packs a PSP disc image into a signed EBOOT.PBP and extracts the image from such a PBP, with the external IsoPbpConverter.</summary>
public sealed class PbpIsoTool : FormTool
{
    private readonly ChoiceField mode = new(T("What to do"), [new Choice(T("Disc image to PBP"), "topbp"), new Choice(T("PBP to disc image"), "toiso")], 0) { AsButtons = true };
    private readonly FileField iso = new(T("Disc image"), new FileType(T("ISO images"), "*.iso")) { DialogKey = "psp.iso" };
    private readonly FileField startPicture = new(T("Start picture (optional)"), new FileType(T("Pictures"), "*.png", "*.jpg", "*.jpeg", "*.bmp")) { DialogKey = "psp.startdat", Help = T("Shown while the game starts. It is scaled to fit 480 x 272 pixels.") };
    private readonly FileField pbp = new(T("PBP file"), new FileType(T("PBP files"), "*.pbp")) { DialogKey = "psp.pbp" };
    private readonly FolderField target = new(T("Output folder")) { DialogKey = "psp.pbp.out", Help = T("Empty: next to the input file.") };
    private readonly NoteField onlyWindows = new(T("This conversion uses the program IsoPbpConverter, which only runs on Windows."), NoteKind.Warning) { IsVisible = !OperatingSystem.IsWindows() };

    public PbpIsoTool()
    {
        RunLabel = T("Convert");
        AddSection(null, mode, onlyWindows, iso, startPicture, pbp, target);
        mode.Changed += _ => UpdateMode();
        UpdateMode();
    }

    public override void UseFiles(IReadOnlyList<string> files)
    {
        if (files.FirstOrDefault(File.Exists) is not { } path) return;
        if (FileNames.HasExtension(path, ".pbp")) { mode.Select("toiso"); pbp.TryDrop(path); }
        else { mode.Select("topbp"); iso.TryDrop(path); }
    }

    protected override Task<string?> ValidateAsync()
    {
        if (!OperatingSystem.IsWindows()) return Task.FromResult<string?>(T("This conversion needs the program IsoPbpConverter, which only runs on Windows."));
        if (!PbpIsoConverter.Tool.Exists) return Task.FromResult<string?>(T($"The program {Path.GetFileName(PbpIsoConverter.Tool.Path)} is missing. Put it into {Path.GetDirectoryName(PbpIsoConverter.Tool.Path)}."));
        var input = IsToPbp ? iso : pbp;
        if (input.Check() is { } error) return Task.FromResult<string?>(error);
        folder = target.IsEmpty ? Path.GetDirectoryName(Path.GetFullPath(input.Value))! : target.Value;
        return Task.FromResult<string?>(null);
    }

    protected override async Task<ToolResult?> ExecuteAsync(Operation operation)
    {
        string result = IsToPbp
            ? await PbpIsoConverter.ToPbpAsync(iso.Value, startPicture.IsEmpty ? null : startPicture.Value, folder, operation)
            : await PbpIsoConverter.ToIsoAsync(pbp.Value, folder, operation);
        return new ToolResult(T($"{Path.GetFileName(result)} was saved ({ByteSize.Format(ByteSize.OfFile(result))}).")) { OutputPath = result };
    }

    private string folder = "";

    private bool IsToPbp => mode.ValueAs<string>() == "topbp";

    private void UpdateMode()
    {
        bool toPbp = IsToPbp;
        iso.IsVisible = startPicture.IsVisible = toPbp;
        pbp.IsVisible = !toPbp;
    }
}
