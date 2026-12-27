using PSMultiTools.Core.Common;
using PSMultiTools.Core.Ps2;
using PSMultiTools.Services;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps1Ps2;

/// <summary>Wraps PS2 programs into KELF containers.</summary>
public sealed class KelfTool : FormTool
{
    private readonly FileField elf = new(T("PS2 program"), new FileType(T("PS2 programs"), "*.elf")) { IsRequired = true, DialogKey = "ps2.programs" };
    private readonly ChoiceField console = new(T("Console"),
    [
        new Choice("PS2", KelfTarget.Retail, T("For all retail models of the PS2.")),
        new Choice(T("PSX (DVR)"), KelfTarget.Psx, T("For the menu of the PSX. The container is not marked for the master boot record.")),
        new Choice(T("All", "consoles"), KelfTarget.All, T("For the PS2, test consoles and the PSX. Uses the container of a program with hard disk support.")),
    ]) { AsButtons = true };
    private readonly SaveField target = new(T("Save KELF file to"), new FileType(T("KELF files"), "*.kelf"))
    {
        IsRequired = true, DialogKey = "ps2.programs", Help = T("The PSX and the PS2 hard disk look for the name EXECUTE.KELF."),
    };
    private string output = "";

    public KelfTool()
    {
        RunLabel = T("Wrap");
        console.Help = console.Selected!.Help;
        AddSection(null, elf, console, target);
        var suggestion = new TargetSuggestion(target);
        elf.Changed += path => { if (File.Exists(path)) suggestion.Set(Path.Combine(Path.GetDirectoryName(Path.GetFullPath(path))!, "EXECUTE.KELF")); };
    }

    public override void UseFiles(IReadOnlyList<string> files) => elf.TryDrop(files[0]);

    protected override async Task<string?> ValidateAsync()
    {
        if (await AppHost.Dialogs.ResolveTargetAsync(target.Value) is not { } path) return "";
        output = path;
        return null;
    }

    protected override async Task<ToolResult?> ExecuteAsync(Operation operation)
    {
        await KelfWrapper.WrapAsync(elf.Value, output, console.ValueAs<KelfTarget>(), operation);
        return new ToolResult(T($"{Path.GetFileName(elf.Value)} was wrapped as {Path.GetFileName(output)}.")) { OutputPath = output };
    }
}
