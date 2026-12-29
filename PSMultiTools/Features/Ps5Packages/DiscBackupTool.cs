using PSMultiTools.Core.Common;
using PSMultiTools.Core.Packages;
using PSMultiTools.Services;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps5Packages;

/// <summary>Joins and checks the parts of a PS5 disc.</summary>
public sealed class DiscBackupTool : FormTool
{
    private readonly FolderField source = new(T("Folder or drive"))
    {
        IsRequired = true, MustExist = true, DialogKey = "ps5.disc", Help = T("The drive with the disc, the copy of a complete disc, or the folder with app.json, app_0.pkg and app_sc.pkg."),
    };
    private readonly ChoiceField list = new(T("App on the disc"), [], -1) { IsVisible = false };
    private readonly AppInfoField app = new();
    private readonly InfoField parts = new(T("Parts")) { IsVisible = false };
    private readonly ChoiceField work = new(T("What to do"), [new(T("Join into one package"), true), new(T("Only check"), false)]) { AsButtons = true };
    private readonly SaveField target;
    private Ps5DiscBackup? backup;
    private CancellationTokenSource? reading;
    private string contentId = "";

    public DiscBackupTool()
    {
        RunLabel = T("Join");
        target = new SaveField(T("Save the package as"), new FileType(T("PS5 packages"), "*.pkg")) { IsRequired = true, DialogKey = "pkg.merged", SuggestName = () => (contentId.Length > 0 ? contentId : "disc") + ".pkg" };
        AddSection(null, source, list, app, parts);
        AddSection(T("Options"), work, target);
        source.Changed += path => _ = FindAsync();
        list.Changed += choice => _ = ShowAsync();
        work.Changed += _ => (target.IsVisible, RunLabel) = (IsJoining, IsJoining ? T("Join") : T("Check"));
    }

    protected override string JobTitle => IsJoining ? T("Joining the parts") : T("Checking the parts");

    /// <summary>Takes the folder or app.json.</summary>
    public override void UseFiles(IReadOnlyList<string> files) => source.TryDrop(Directory.Exists(files[0]) ? files[0] : Path.GetDirectoryName(Path.GetFullPath(files[0])) ?? "");

    protected override async Task<string?> ValidateAsync()
    {
        // Read again, because parts can have been copied since the folder was chosen.
        if (list.Selected is null) await FindAsync();
        if (list.Selected?.Value is not string path) return source.HasError ? "" : T("There is no app.json with the parts of a package in this folder.");
        backup = await Task.Run(() => Ps5DiscBackup.Open(path));
        return IsJoining && File.Exists(Target) && !await AppHost.Dialogs.ConfirmAsync(T("Replace the package?"), T($"{Path.GetFileName(Target)} is already in {Path.GetDirectoryName(Target)}."), T("Replace")) ? "" : null;
    }

    protected override Task<ToolResult?> ExecuteAsync(Operation operation)
    {
        if (!IsJoining) return Task.FromResult<ToolResult?>(ToolResult.Of(backup!.Check(operation)));
        string path = Target;
        backup!.Join(path, operation);
        return Task.FromResult<ToolResult?>(new ToolResult(Sentences(T(backup.Parts.Count, $"{backup.Parts.Count} part was joined ({ByteSize.Format(backup.Size)}).", $"{backup.Parts.Count} parts were joined ({ByteSize.Format(backup.Size)})."),
            backup.HasChecksums ? T("All of them are undamaged.") : T("They were not checked, because app.crc is missing.")))
        {
            OutputPath = path, IsWarning = !backup.HasChecksums, Actions = [new ResultAction(T("Show package"), () => AppHost.Navigator.OpenTool("ps5.pkg.viewer", [path])), new ResultAction(T("Send to console"), () => AppHost.Navigator.OpenTool("ps5.pkg-sender", [path]))],
        });
    }

    private bool IsJoining => work.ValueAs<bool>();

    private string Target => FileNames.HasExtension(target.Value, ".pkg") ? target.Value : target.Value + ".pkg";

    /// <summary>Looks for lists in the folder. A disc can have more than one app.</summary>
    private async Task FindAsync()
    {
        reading?.Cancel();
        var stop = reading = new CancellationTokenSource();
        string folder = source.Value;
        Result = null;
        list.Reset([]);
        list.IsVisible = false;
        if (!Directory.Exists(folder)) return;
        try
        {
            var found = await Task.Run(() => Ps5DiscBackup.Find(folder));
            if (stop.IsCancellationRequested) return;
            list.Reset(found.Select(f => new Choice(Path.GetRelativePath(folder, Path.GetDirectoryName(f)!), f)));
            list.IsVisible = found.Count > 1;
            if (found.Count == 0) source.Error = T("There is no app.json with the parts of a package in this folder.");
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { if (!stop.IsCancellationRequested) source.Error = UserException.Describe(ex); }
    }

    /// <summary>Shows the app of the chosen list.</summary>
    private async Task ShowAsync()
    {
        app.Clear();
        (parts.IsVisible, contentId) = (false, "");
        if (list.Selected?.Value is not string path) return;
        try
        {
            var (opened, id) = await Task.Run(() =>
            {
                var read = Ps5DiscBackup.Open(path);
                return (read, read.ReadContentId());
            });
            if (list.Selected?.Value as string != path) return;
            contentId = id;
            (parts.Text, parts.IsVisible) = (opened.HasChecksums ? T($"{opened.Parts.Count}, {ByteSize.Format(opened.Size)} in total") : T($"{opened.Parts.Count}, {ByteSize.Format(opened.Size)} in total, without checksums (app.crc)"), true);
            await app.ShowPackageAsync(opened.Parts[0], opened.Size);
        }
        catch (Exception ex) when (ex is UserException or InvalidDataException or IOException or UnauthorizedAccessException)
        {
            if (list.Selected?.Value as string == path) source.Error = UserException.Describe(ex);
        }
    }
}
