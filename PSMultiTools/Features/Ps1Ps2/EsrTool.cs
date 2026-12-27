using Avalonia.Threading;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Discs;
using PSMultiTools.Services;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps1Ps2;

/// <summary>Adds the ESR patch to PS2 DVD images and removes it.</summary>
public sealed class EsrTool : FormTool
{
    private static readonly FileType Images = new(Mark("Disc images"), "*.iso");
    private readonly FileField image = new(T("PS2 disc image"), Images) { IsRequired = true, DialogKey = "ps2.images", Help = T("Only DVD games. ESR cannot start CD games from a burned disc.") };
    private readonly InfoField state = new(T("State")) { IsVisible = false };
    private readonly ChoiceField task = new(T("Task"),
    [
        new Choice(T("Add the patch"), true, T("A burned disc of the image looks like a video DVD, so ESR can start it.")),
        new Choice(T("Remove the patch"), false, T("Brings back the original image.")),
    ]) { AsButtons = true };
    private readonly CheckField copy = new(T("Keep the original and change a copy"))
    {
        Help = T("Off: the file itself is changed. 14 sectors at its start are different then. The patch can be removed again at any time."),
    };
    private readonly SaveField target = new(T("Save copy to"), Images) { IsRequired = true, DialogKey = "ps2.images", IsVisible = false };
    private readonly TargetSuggestion suggestion;
    private EsrState? known;
    private string output = "";

    public EsrTool()
    {
        RunLabel = T("Add patch");
        task.Help = task.Selected!.Help;
        suggestion = new TargetSuggestion(target);
        AddSection(null, image, state, task, copy, target);
        image.Changed += path => _ = ReadStateAsync(path);
        task.Changed += _ => ShowFields();
        copy.Changed += _ => ShowFields();
    }

    private bool IsAdding => task.ValueAs<bool>();

    public override void UseFiles(IReadOnlyList<string> files) => image.TryDrop(files[0]);

    protected override async Task<string?> ValidateAsync()
    {
        string path = image.Value;
        var found = await Task.Run(() => EsrPatch.Check(path));
        if (found.IsPatched == IsAdding) return IsAdding ? T("This image is already patched.") : T("This image is not patched.");
        string lost = T("The patch replaces data in the sectors 14, 15 and 128 to 139 of this image. It can be removed later, but this data stays lost. Keep a copy of the original.");
        if (!found.IsAreaFree && !await AppHost.Dialogs.ConfirmAsync(T("The image has data where the patch goes"), lost, T("Add patch"), dangerous: true)) return "";
        if (!copy.IsChecked) { output = path; return null; }
        if (string.Equals(Path.GetFullPath(target.Value), Path.GetFullPath(path), StringComparison.OrdinalIgnoreCase)) return T("The copy needs a different name or folder than the original.");
        if (await AppHost.Dialogs.ResolveTargetAsync(target.Value) is not { } chosen) return "";
        output = chosen;
        return null;
    }

    protected override Task<ToolResult?> ExecuteAsync(Operation operation)
    {
        bool isCopy = copy.IsChecked;
        if (isCopy)
        {
            using var source = new FileStream(image.Value, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 20, FileOptions.SequentialScan);
            using var target = new OutputFile(output, source.Length);
            source.CopyBytesTo(target.Stream, source.Length, operation, status: T($"Copying {Path.GetFileName(source.Name)}"));
            target.Commit();
        }
        operation.Begin(IsAdding ? T("Adding the patch") : T("Removing the patch"));
        try
        {
            if (IsAdding) EsrPatch.Apply(output);
            else EsrPatch.Remove(output);
        }
        catch when (isCopy) { File.Delete(output); throw; }
        if (!isCopy) Dispatcher.UIThread.Post(() => _ = ReadStateAsync(output));
        string message = IsAdding ? T($"{Path.GetFileName(output)} was patched. Burn it to a DVD and start it with ESR.") : T($"The patch was removed from {Path.GetFileName(output)}.");
        return Task.FromResult<ToolResult?>(new ToolResult(message) { OutputPath = output });
    }

    /// <summary>Shows whether the image is patched and selects the task that fits.</summary>
    private async Task ReadStateAsync(string path)
    {
        known = null;
        state.IsVisible = false;
        if (!File.Exists(path)) return;
        try
        {
            var found = await Task.Run(() => EsrPatch.Check(path));
            if (image.Value != path) return;
            known = found;
            state.Text = found.IsPatched ? T("Patched for ESR") : found.IsAreaFree ? T("Not patched") : T("Not patched. The sectors for the patch contain data.");
            state.IsVisible = true;
            task.Select(!found.IsPatched);
        }
        catch (Exception ex) when (ex is UserException or IOException or UnauthorizedAccessException) { if (image.Value == path) image.Error = UserException.Describe(ex); }
        ShowFields();
    }

    private void ShowFields()
    {
        RunLabel = IsAdding ? T("Add patch") : T("Remove patch");
        target.IsVisible = copy.IsChecked;
        if (known is not null) suggestion.SetNextTo(image.Value, IsAdding ? " (ESR).iso" : " (original).iso");
    }
}
