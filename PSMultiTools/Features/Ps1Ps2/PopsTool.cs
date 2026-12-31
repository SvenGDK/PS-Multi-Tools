using PSMultiTools.Core.Common;
using PSMultiTools.Core.Discs;
using PSMultiTools.Dialogs;
using PSMultiTools.Services;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps1Ps2;

/// <summary>Converts PS1 dumps to VCD files for POPS on the PS2 and PSX, and back.</summary>
public sealed class PopsTool : FormTool
{
    private static readonly FileType Dumps = new(Mark("CUE sheets and BIN files"), "*.cue", "*.bin", "*.img");
    private static readonly FileType Images = new(Mark("VCD files for POPS"), "*.vcd");
    private readonly ChoiceField direction = new(T("Direction"), [new Choice(T("BIN/CUE to VCD"), true), new Choice(T("VCD to BIN/CUE"), false)]) { AsButtons = true };
    private readonly FileField dump = new(T("CUE sheet or BIN file"), Dumps)
    {
        IsRequired = true, DialogKey = "disc.dumps", Help = T("Disc images with one BIN file per track work too. The tracks are merged along the way."),
    };
    private readonly FileField image = new(T("VCD file"), Images) { IsRequired = true, DialogKey = "disc.converted", IsVisible = false };
    private readonly SaveField newImage = new(T("Save VCD file to"), Images)
    {
        IsRequired = true, DialogKey = "disc.converted", Help = T("POPS on the PSX and on a PS2 hard disk needs the name IMAGE0.VCD. POPStarter takes any name."),
    };
    private readonly SaveField newSheet = new(T("Save CUE sheet to"), new FileType(T("CUE sheets"), "*.cue"))
    {
        IsRequired = true, DialogKey = "disc.dumps", Help = T("The BIN file gets the same name."), IsVisible = false,
    };
    private readonly ChoiceField gap = new(T("Start of the tracks"),
    [
        new Choice(T("As on the disc"), 0, T("For all games that play the music at the right moment.")),
        new Choice(T("2 seconds later (gap++)"), 2, T("If the music starts too early, for example with some disc images made by CDRWIN.")),
        new Choice(T("2 seconds earlier (gap--)"), -2, T("If the music starts too late.")),
    ]);
    private readonly CheckField video = new(T("Change the video mode to NTSC and move the picture (vmode)"))
    {
        Help = T("For PAL games that show a shifted or black picture. Not every game can be changed. The log shows what was done."),
    };
    private readonly CheckField cheats = new(T("Enable cheats (trainer)")) { Help = T("Opens a hidden test menu for saving. Only for SCES-00344, SCUS-94900 and SCPS-10031.") };
    private readonly FormSection options;
    private string target = "";

    public PopsTool()
    {
        gap.Help = gap.Selected!.Help;
        AddSection(null, direction, dump, newImage, image, newSheet);
        options = AddSection(T("Options"), gap, video, cheats);
        var imageTarget = new TargetSuggestion(newImage);
        var sheetTarget = new TargetSuggestion(newSheet);
        dump.Changed += path => imageTarget.SetNextTo(path, ".VCD");
        image.Changed += path => sheetTarget.SetNextTo(path, ".cue");
        direction.Changed += _ => ShowFields();
        ShowFields();
    }

    private bool IsToVcd => direction.ValueAs<bool>();

    public override void UseFiles(IReadOnlyList<string> files)
    {
        string file = CueSheet.WithoutOwnFiles(files)[0];
        direction.Select(!Images.Matches(file));
        (IsToVcd ? dump : image).TryDrop(file);
    }

    protected override async Task<string?> ValidateAsync()
    {
        if (IsToVcd)
        {
            if (await AppHost.Dialogs.ResolveTargetAsync(newImage.Value) is not { } path) return "";
            target = path;
            return null;
        }
        target = Path.ChangeExtension(newSheet.Value, ".cue");
        string? existing = new[] { target, BinOf(target) }.FirstOrDefault(File.Exists);
        if (existing is null) return null;
        switch (await AppHost.Dialogs.ConfirmOverwriteAsync(existing))
        {
            case OverwriteChoice.Cancel: return "";
            case OverwriteChoice.KeepBoth:
                string stem = Path.Combine(Path.GetDirectoryName(target)!, Path.GetFileNameWithoutExtension(target));
                for (int i = 2; File.Exists(target) || File.Exists(BinOf(target)); i++) target = $"{stem} ({i}).cue";
                break;
        }
        return null;
    }

    protected override Task<ToolResult?> ExecuteAsync(Operation operation)
    {
        if (!IsToVcd)
        {
            string bin = PopsImage.Extract(image.Value, target, operation);
            return Task.FromResult<ToolResult?>(new ToolResult(T($"{Path.GetFileName(bin)} and its CUE sheet are ready.")) { OutputPath = target });
        }
        var sheet = CueSheet.Open(dump.Value);
        operation.Log(ListOf([T(sheet.Tracks.Count, $"{sheet.Tracks.Count} track", $"{sheet.Tracks.Count} tracks"), Msf.Format(sheet.SectorCount)]));
        PopsImage.Create(sheet, target, new PopsOptions { GapSeconds = gap.ValueAs<int>(), PatchVideoMode = video.IsChecked, EnableCheats = cheats.IsChecked }, operation);
        var actions = AppHost.Tools.Find("psx.ps1-project") is null ? [] : new[] { new ResultAction(T("Create PSX project"), () => AppHost.Navigator.OpenTool("psx.ps1-project", [target])) };
        return Task.FromResult<ToolResult?>(new ToolResult(T($"{Path.GetFileName(target)} is ready for POPS.")) { OutputPath = target, Actions = actions });
    }

    private static string BinOf(string sheet) => Path.ChangeExtension(sheet, ".bin");

    private void ShowFields()
    {
        dump.IsVisible = newImage.IsVisible = options.IsVisible = IsToVcd;
        image.IsVisible = newSheet.IsVisible = !IsToVcd;
        RunLabel = T("Convert");
    }
}
