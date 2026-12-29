using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Packages;
using PSMultiTools.Services;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps5Packages;

/// <summary>Builds a PS5 package from the folder of an app or from a GP5 project.</summary>
public sealed class Ps5BuilderTool : FormTool
{
    private const string EngineKey = "ps5pkg.build.with";
    private static readonly FileType Projects = new(Mark("PS5 package projects"), "*.gp5");
    private readonly ChoiceField source = new(T("Build from"), [new(T("App folder"), false), new(T("GP5 project"), true)]) { AsButtons = true };
    private readonly FolderField folder = new(T("Folder of the app or game"))
    {
        IsRequired = true, MustExist = true, DialogKey = "ps5.app", Help = T("Backups (.esbak) and files that belong to an old package are left out. Encrypted programs are replaced by their readable copies from the folder \"decrypted\"."),
    };
    private readonly FileField file = new(T("GP5 project"), Projects) { IsRequired = true, DialogKey = "ps5.gp5", IsVisible = false };
    private readonly AppInfoField app = new();
    private readonly InfoField content = new(T("Content")) { IsVisible = false };
    private readonly NoteField programs = new("", NoteKind.Warning) { IsVisible = false };
    private readonly SaveField target;
    private readonly TextField passcode = new(T("Passcode"))
    {
        IsRequired = true, IsCode = true, MaxLength = 32, Text = Ps5Project.DefaultPasscode, Validate = Ps5Project.CheckPasscode,
        Help = T("Encrypts the network files and licenses in the package. 32 zeros are usual."),
    };
    private readonly ChoiceField engine = new(T("Build with"), [new(AppInfo.Name, false), new(T("Publishing tools"), true)]) { AsButtons = true };
    private readonly CheckField compress = new(T("Compress files"), true) { Help = T("Makes the package smaller, in the same way as the publishing tools. The build takes longer.") };
    private readonly OwnedProgram program = new("prospero-pub-cmd.exe", T("The publishing tools of the PS5 development kit. They are not part of PS Multi Tools."));
    private Ps5Project? project;
    private CancellationTokenSource? checking;

    public Ps5BuilderTool()
    {
        RunLabel = T("Build package");
        target = new SaveField(T("Save the package as"), new FileType(T("PS5 packages"), "*.pkg")) { IsRequired = true, DialogKey = "ps5.built", SuggestName = SuggestName };
        AddSection(null, source, folder, file, app, content, programs, target);
        AddSection(T("Options"), passcode, engine, compress, program.Field);
        engine.Select(AppHost.Settings.Values.GetValueOrDefault(EngineKey) == "tools" && program.Exists);
        source.Changed += _ => ShowSource();
        engine.Changed += _ => ShowEngine();
        folder.Changed += path => _ = CheckSourceAsync();
        file.Changed += path => _ = CheckSourceAsync();
        ShowSource();
        ShowEngine();
    }

    protected override string JobTitle => T("Building the package");

    /// <summary>Takes a folder or a project.</summary>
    public override void UseFiles(IReadOnlyList<string> files)
    {
        bool isProject = Projects.Matches(files[0]);
        source.Select(isProject);
        if (isProject) file.TryDrop(files[0]);
        else folder.TryDrop(files[0]);
    }

    protected override async Task<string?> ValidateAsync()
    {
        AppHost.SettingsStore.Update(s => s.Values[EngineKey] = UsesTools ? "tools" : "own");
        // Read again, because files can have changed since the source was chosen.
        project = await Task.Run(Read);
        project.Passcode = passcode.Value;
        string path = Target;
        if (Path.GetDirectoryName(Path.GetFullPath(path)) is { } place && !IsProject
            && Path.GetFullPath(place).StartsWith(Path.GetFullPath(folder.Value), StringComparison.OrdinalIgnoreCase))
            return T("Save the package outside of the app folder, otherwise it becomes part of the next package.");
        return File.Exists(path) && !await AppHost.Dialogs.ConfirmAsync(T("Replace the package?"), T($"{Path.GetFileName(path)} is already in {Path.GetDirectoryName(path)}."),
            T("Replace")) ? "" : null;
    }

    protected override async Task<ToolResult?> ExecuteAsync(Operation operation)
    {
        foreach (string name in project!.ReplacedPrograms) operation.Log(T($"{name} is encrypted. The package uses its readable copy."));
        var result = UsesTools ? await PackageBuild.RunPublishingToolsAsync(program, project, Target, operation)
            : PackageBuild.Run(project, Target, compress.IsChecked, operation);
        foreach (string note in result.Notes) operation.Log(note);
        string text = T($"The package was built ({ByteSize.Format(result.Size)}).");
        // The publishing tools always warn about their connection and the master submission. Their notes are only in the log.
        bool hasNotes = result.Notes.Count > 0 && !UsesTools;
        if (hasNotes) text = Sentences([text, .. result.Notes]);
        return new ToolResult(text)
        {
            OutputPath = result.Path, IsWarning = hasNotes,
            Actions = [new ResultAction(T("Show package"), () => AppHost.Navigator.OpenTool("ps5.pkg.viewer", [result.Path])), new ResultAction(T("Send to console"), () => AppHost.Navigator.OpenTool("ps5.pkg-sender", [result.Path]))],
        };
    }

    private bool IsProject => source.ValueAs<bool>();

    private bool UsesTools => engine.ValueAs<bool>();

    private string Target => FileNames.HasExtension(target.Value, ".pkg") ? target.Value : target.Value + ".pkg";

    private Ps5Project Read() => IsProject ? Ps5Project.Load(file.Value) : Ps5Project.FromFolder(folder.Value);

    private string SuggestName()
    {
        string name = IsProject ? Path.GetFileNameWithoutExtension(file.Value) : Path.GetFileName(Path.TrimEndingDirectorySeparator(folder.Value));
        return (name.Length > 0 ? name : "package") + ".pkg";
    }

    private void ShowSource()
    {
        folder.IsVisible = !IsProject;
        file.IsVisible = IsProject;
        _ = CheckSourceAsync();
    }

    private void ShowEngine()
    {
        engine.Help = UsesTools ? T("Packages from the publishing tools are encrypted. Only consoles for developers can install them. kstuff refuses them.")
            : T("The package is fake-signed, with all of its programs. A console needs kstuff to install and start it.");
        program.Field.IsVisible = UsesTools;
        compress.IsVisible = !UsesTools;
    }

    /// <summary>Shows what will be packed.</summary>
    private async Task CheckSourceAsync()
    {
        checking?.Cancel();
        var stop = checking = new CancellationTokenSource();
        content.IsVisible = programs.IsVisible = false;
        app.Clear();
        PathField field = IsProject ? file : folder;
        if (field.IsEmpty || (!File.Exists(field.Value) && !Directory.Exists(field.Value))) return;
        try
        {
            var (count, size, param, code, problem) = await Task.Run(() =>
            {
                var read = Read();
                var files = read.ListFiles(out _);
                return (files.Count, files.Sum(f => f.Size), files.FirstOrDefault(f => f.Target.Equals("sce_sys/param.json", StringComparison.OrdinalIgnoreCase))?.Source,
                    read.Passcode, Ps5LaunchCheck.FindProblem(read));
            }, stop.Token);
            if (stop.IsCancellationRequested) return;
            (content.Text, content.IsVisible) = (ListOf([Counts.Files(count), ByteSize.Format(size)]), true);
            (programs.Text, programs.IsVisible) = (problem ?? "", problem is not null);
            if (IsProject) passcode.Text = code;
            if (param is null) field.Error = T("sce_sys/param.json is missing. Every package needs it.");
            else if (Path.GetDirectoryName(Path.GetDirectoryName(param)) is { } root) await app.ShowFolderAsync(root, withSize: false);
        }
        catch (OperationCanceledException) { /* Another source was chosen. */ }
        catch (Exception ex) when (ex is UserException or IOException or UnauthorizedAccessException)
        {
            if (!stop.IsCancellationRequested) field.Error = UserException.Describe(ex);
        }
    }
}
