using PSMultiTools.Core.Common;
using PSMultiTools.Core.Ps3;
using PSMultiTools.Services;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps3;

/// <summary>Takes resource files of PS3 and PSP apart and builds them again.</summary>
public sealed class Ps3RcoTool : FormTool
{
    private static readonly FileType Resources = new(Mark("Resource files"), "*.rco"), Structures = new(Mark("Structure files"), "*.xml");

    private readonly ChoiceField job = new(T("What to do"),
    [
        new Choice(T("Dump"), false, T("Writes the structure as XML and all pictures, sounds, models and texts into a folder.")),
        new Choice(T("Build"), true, T("Builds a resource file from a structure file and its folder.")),
    ]) { AsButtons = true, Help = T("Writes the structure as XML and all pictures, sounds, models and texts into a folder.") };

    private readonly FileField source = new(T("Resource file"), Resources) { IsRequired = true, DialogKey = "ps3.rco" };
    private readonly FolderField target = new(T("Save to")) { DialogKey = "ps3.rco.files", Help = T("Empty: next to the resource file.") };
    private readonly CheckField sounds = new(T("Convert sounds to WAV"));
    private readonly CheckField scripts = new(T("Convert scripts (VSMX) to text"));
    private readonly CheckField texts = new(T("One file for every text")) { Help = T("Otherwise there is one XML file per language.") };

    private readonly FileField structure = new(T("Structure file"), Structures) { IsRequired = true, DialogKey = "ps3.rco.files",
        Help = T("The XML file that was written while dumping. Its folder has to be next to it.") };
    private readonly SaveField newFile = new(T("Save to"), Resources) { IsRequired = true, DialogKey = "ps3.rco" };
    private readonly CheckField compress = new(T("Compress header and texts"), true) { Help = T("As in the files of the PS3 firmware.") };
    private readonly FormSection dump, options, build;

    public Ps3RcoTool()
    {
        AddSection(null, job);
        dump = AddSection(T("Dump a resource file"), source, target);
        options = AddSection(T("Options"), sounds, scripts, texts);
        build = AddSection(T("Build a resource file"), structure, newFile, compress);
        job.Changed += _ =>
        {
            if (!IsBusy) { Result = null; ClearLogCommand.Execute(null); }
            ShowJob();
        };
        structure.Changed += path => { if (File.Exists(path) && newFile.IsEmpty) newFile.Path = Path.ChangeExtension(path, null) + "_new.rco"; };
        ShowJob();
    }

    private bool IsBuilding => job.ValueAs<bool>();

    private string StructureFile => Path.Combine(target.IsEmpty ? Path.GetDirectoryName(Path.GetFullPath(source.Value))! : target.Value,
        Path.GetFileNameWithoutExtension(source.Value) + ".xml");

    protected override string JobTitle => IsBuilding ? T($"Build {Path.GetFileName(newFile.Value)}") : T($"Dump {Path.GetFileName(source.Value)}");

    public override void UseFiles(IReadOnlyList<string> files)
    {
        Result = null;
        bool isStructure = FileNames.HasExtension(files[0], ".xml");
        job.Select(isStructure);
        (isStructure ? structure : source).TryDrop(files[0]);
    }

    protected override async Task<string?> ValidateAsync()
    {
        if (IsBuilding)
            return await Questions.CanSaveAsync(newFile) ? null : "";
        string folder = Path.ChangeExtension(StructureFile, null);
        if (!File.Exists(StructureFile) && !Directory.Exists(folder)) return null;
        string text = T($"The file {Path.GetFileName(StructureFile)} and the folder {Path.GetFileName(folder)} are already in {Path.GetDirectoryName(StructureFile)}. Both will be replaced.");
        return await AppHost.Dialogs.ConfirmAsync(T("Replace earlier dump"), text, T("Replace"), dangerous: true) ? null : "";
    }

    protected override async Task<ToolResult?> ExecuteAsync(Operation operation)
    {
        if (IsBuilding)
        {
            await RcoTool.CompileAsync(structure.Value, newFile.Value, compress.IsChecked, operation);
            return new ToolResult(T("The resource file was built.")) { OutputPath = newFile.Value };
        }
        Folders.Create(Path.GetDirectoryName(StructureFile)!);
        var result = await RcoTool.DumpAsync(source.Value, StructureFile, new RcoDumpOptions(sounds.IsChecked, scripts.IsChecked, texts.IsChecked), operation);
        string message = T(result.Files, $"{result.Files} resource and the structure were saved.", $"{result.Files} resources and the structure were saved.");
        if (result.Warnings > 0) message = Sentences(message, T(result.Warnings, $"{result.Warnings} resource could not be read. See the log.", $"{result.Warnings} resources could not be read. See the log."));
        return new ToolResult(message) { OutputPath = result.Structure, IsWarning = result.Warnings > 0 };
    }

    private void ShowJob()
    {
        dump.IsVisible = options.IsVisible = !IsBuilding;
        build.IsVisible = IsBuilding;
        RunLabel = IsBuilding ? T("Build") : T("Dump");
    }
}
