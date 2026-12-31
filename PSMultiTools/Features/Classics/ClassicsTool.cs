using PSMultiTools.Core.Classics;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Discs;
using PSMultiTools.Core.Formats;
using PSMultiTools.Core.Packages;
using PSMultiTools.Services;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Classics;

/// <summary>Packs PS1, PS2 and PSP games together with an emulator into packages for PS4 and PS5.</summary>
public sealed class ClassicsTool : FormTool
{
    private const string FolderKey = "classics.emulators", ToolKey = "classics.publishing-tool", BuilderKey = "classics.builder", CompressKey = "classics.compress", OwnTool = "own", ConsoleKey = "classics.console";
    private readonly ClassicForm[] forms = [new Ps1Form(), new Ps2Form(), new PspForm()];
    private readonly ChoiceField console = new(T("Console of the game"), [new("PS1", ClassicConsole.Ps1), new("PS2", ClassicConsole.Ps2), new("PSP", ClassicConsole.Psp)]) { AsButtons = true };
    private readonly NoteField emulatorNote = new("", NoteKind.Warning);
    private readonly FolderField emulatorFolder = new(T("Folder with the emulators")) { MustExist = true, DialogKey = FolderKey };
    private readonly FormSection emulatorSection;
    private readonly FolderField output = new(T("Output folder")) { DialogKey = "classics.output", Help = T("Empty: next to the first disc.") };
    private readonly CheckField compress = new(T("Compress the package"), true) { Help = T("Blocks that get smaller are stored compressed. Needs free space for a temporary file.") };
    private readonly ChoiceField builder = new(T("Create the package with"), [new(AppInfo.Name, ""), new(T("Your publishing tool"), OwnTool)]) { AsButtons = true };
    private readonly FileField publishingTool = new(T("Publishing tool"), new FileType("orbis-pub-cmd", "*.exe")) { IsRequired = true, DialogKey = ToolKey, IsVisible = false, Help = T("Your copy of orbis-pub-cmd.exe. On Linux and macOS it runs through Wine.") };
    private string target = "";
    private int loading;

    public ClassicsTool()
    {
        RunLabel = T("Create package");
        AddSection(null, console);
        emulatorSection = AddSection(T("Emulator files"), emulatorNote, emulatorFolder);
        foreach (var form in forms) foreach (var section in form.Sections) Sections.Add(section);
        AddSection(T("Package"), output, compress, builder, publishingTool);

        var values = AppHost.Settings.Values;
        emulatorFolder.Path = values.GetValueOrDefault(FolderKey) ?? "";
        compress.IsChecked = values.GetValueOrDefault(CompressKey) != "off";
        publishingTool.Path = values.GetValueOrDefault(ToolKey) ?? (File.Exists(PublishingTool.DefaultPath) ? PublishingTool.DefaultPath : "");
        builder.Select(values.GetValueOrDefault(BuilderKey) ?? "");
        if (Enum.TryParse<ClassicConsole>(values.GetValueOrDefault(ConsoleKey), out var last)) console.Select(last);
        publishingTool.IsVisible = builder.Selected?.Value is OwnTool;

        console.Changed += _ => ShowConsole();
        builder.Changed += choice => publishingTool.IsVisible = choice?.Value is OwnTool;
        emulatorFolder.Changed += path => _ = LoadEmulatorsAsync();
        ShowConsole();
    }

    private ClassicForm Form => forms[(int)console.ValueAs<ClassicConsole>()];

    protected override string JobTitle => T($"Package for {Form.Title.Value}");

    public override void UseFiles(IReadOnlyList<string> files)
    {
        files = CueSheet.WithoutOwnFiles(files);
        var kind = FileInspector.Identify(files[0]);
        ClassicConsole? found = kind switch
        {
            FileKind.Cue or FileKind.RawImage or FileKind.Ps1Iso => ClassicConsole.Ps1,
            FileKind.Ps2Iso => ClassicConsole.Ps2,
            FileKind.PspIso => ClassicConsole.Psp,
            // Compressed images are used for PSP and PS2 games. The disc tells which one it is.
            FileKind.CompressedIso => IsPspImage(files[0]) ? ClassicConsole.Psp : ClassicConsole.Ps2,
            _ => null,
        };
        if (found is { } value) console.Select(value);
        Form.UseDiscs(files);
    }

    protected override async Task<string?> ValidateAsync()
    {
        var form = Form;
        if (form.Emulator.Selected?.Value is not ClassicEmulator emulator) return T($"The emulator for {console.Selected!.Label} games is missing. Choose the folder that contains {ClassicEmulator.NamesOf(form.Console)}.");
        string folder = output.IsEmpty ? Path.GetDirectoryName(Path.GetFullPath(form.Discs[0]))! : output.Value;
        string name = new ClassicProject { Emulator = emulator, Title = form.Title.Value, TitleId = form.TitleId, GameId = form.GameId, Discs = form.Discs }.PackageName;
        if (await AppHost.Dialogs.ResolveTargetAsync(Path.Combine(folder, name)) is not { } path) return "";
        target = path;
        AppHost.SettingsStore.Update(s =>
        {
            (s.Values[CompressKey], s.Values[BuilderKey], s.Values[ConsoleKey]) = (compress.IsChecked ? "on" : "off", builder.ValueAs<string>(), form.Console.ToString());
            if (!publishingTool.IsEmpty) s.Values[ToolKey] = publishingTool.Value;
        });
        return null;
    }

    protected override async Task<ToolResult?> ExecuteAsync(Operation operation)
    {
        var form = Form;
        operation.Begin(T("Reading the files"));
        var project = form.CreateProject((ClassicEmulator)form.Emulator.Selected!.Value!);
        operation.Log(T($"Emulator: {project.Emulator.Name}"));
        var files = await project.CollectFilesAsync(operation).ConfigureAwait(false);
        operation.Log(T($"Content ID: {project.ContentId}"));
        if (builder.Selected?.Value is OwnTool) await PublishingTool.WriteAsync(publishingTool.Value, target, project.ContentId, files, compress.IsChecked, operation).ConfigureAwait(false);
        else Ps4PackageWriter.Write(target, project.ContentId, files, compress.IsChecked, operation);

        // The finished file has to be readable before it is reported as done.
        using (var package = Ps4Package.Open(target))
            if (package.ContentId != project.ContentId || package.ReadSfo() is null) throw new UserException(T($"{Path.GetFileName(target)} was written, but it cannot be read back."));
        long size = ByteSize.OfFile(target), source = files.Sum(f => f.Size);
        operation.Log(T($"Package: {ByteSize.Format(size)}, files: {ByteSize.Format(source)}"));
        return new ToolResult(Sentences(T($"The package for {project.Title} is ready ({ByteSize.Format(size)})."), project.Warning))
        {
            IsWarning = project.Warning is not null,
            OutputPath = target,
            Actions = AppHost.Tools.Find("pkg.info") is null ? [] : [new ResultAction(T("Show package"), () => AppHost.Navigator.OpenTool("pkg.info", [target]))],
        };
    }

    private void ShowConsole()
    {
        foreach (var form in forms) foreach (var section in form.Sections) section.IsVisible = form == Form;
        _ = LoadEmulatorsAsync();
    }

    /// <summary>Looks for the emulators of the chosen console. The card with the folder is only shown when it is needed.</summary>
    private async Task LoadEmulatorsAsync()
    {
        int version = ++loading;
        var form = Form;
        string folder = emulatorFolder.Value;
        IReadOnlyList<ClassicEmulator> found = await Task.Run(() =>
        {
            try { return ClassicEmulator.Find(form.Console, folder); }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { return []; }
        });
        if (version != loading) return;
        form.Emulator.Reset(found.Select(e => new Choice(e.Name, e)));
        form.Emulator.IsVisible = found.Count > 1 || form.Console == ClassicConsole.Ps2;
        emulatorNote.IsVisible = found.Count == 0;
        emulatorNote.Text = T($"The emulator for {console.Selected!.Label} games is missing. It is not part of PS Multi Tools. The folder {ClassicEmulator.NamesOf(form.Console)} is needed in {ClassicEmulator.DefaultFolder}. You can also choose another folder that contains it.");
        emulatorSection.IsVisible = found.Count == 0 || folder.Length > 0;
        if (found.Count > 0 && AppHost.Settings.Values.GetValueOrDefault(FolderKey, "") != folder) AppHost.SettingsStore.Update(s => s.Values[FolderKey] = folder);
    }

    private static bool IsPspImage(string path)
    {
        using var disc = Core.Discs.DiscImage.TryOpen(path);
        return disc?.FolderExists("PSP_GAME") == true;
    }
}
