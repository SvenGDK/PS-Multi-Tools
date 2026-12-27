using PSMultiTools.Core.Common;
using PSMultiTools.Core.Formats;
using PSMultiTools.Core.Library;
using PSMultiTools.Core.Packages;
using PSMultiTools.Services;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Psp;

/// <summary>Unpacks a PBP file into its eight parts and builds a PBP file from single files.</summary>
public sealed class PbpTool : FormTool
{
    private static readonly IReadOnlyList<(string Name, FileType Type)> Parts =
    [
        ("PARAM.SFO", new FileType("PARAM.SFO", "*.sfo")), ("ICON0.PNG", new FileType(Mark("PNG pictures"), "*.png")), ("ICON1.PMF", new FileType(Mark("PMF videos"), "*.pmf")),
        ("PIC0.PNG", new FileType(Mark("PNG pictures"), "*.png")), ("PIC1.PNG", new FileType(Mark("PNG pictures"), "*.png")), ("SND0.AT3", new FileType(Mark("ATRAC3 sound"), "*.at3")),
        ("DATA.PSP", new FileType(Mark("PSP programs"), "*.psp")), ("DATA.PSAR", new FileType(Mark("PSAR data"), "*.psar", "*.bin")),
    ];

    private readonly ChoiceField mode = new(T("What to do"), [new Choice(T("Unpack a PBP"), "unpack"), new Choice(T("Build a PBP"), "pack")], 0) { AsButtons = true };
    private readonly FileField source = new(T("PBP file"), new FileType(T("PBP files"), "*.pbp")) { DialogKey = "psp.pbp" };
    private readonly FolderField unpackTarget = new(T("Output folder")) { DialogKey = "psp.pbp.out", Help = T("Empty: a folder next to the PBP with its name.") };
    private readonly InfoField content = new(T("Content")) { IsVisible = false };
    private readonly List<FileField> partFields = [.. Parts.Select(p => new FileField(p.Name is "PARAM.SFO" or "DATA.PSP" ? p.Name : T($"{p.Name} (optional)"), p.Type, FileType.Any) { DialogKey = "psp.pbp.part", IsRequired = p.Name is "PARAM.SFO" or "DATA.PSP" })];
    private readonly SaveField packTarget;

    public PbpTool()
    {
        packTarget = new SaveField(T("Save the PBP as"), new FileType(T("PBP files"), "*.pbp")) { DialogKey = "psp.pbp.save", SuggestName = SuggestPbpName };
        RunLabel = T("Unpack");
        AddSection(null, mode, source, unpackTarget, content);
        var pack = AddSection(null, [mode, .. partFields.Cast<Field>(), packTarget]);
        pack.IsVisible = false;
        mode.Changed += _ => UpdateMode();
        source.Changed += _ => ReadInfo();
        UpdateMode();
    }

    public override void UseFiles(IReadOnlyList<string> files)
    {
        if (files.FirstOrDefault(f => FileNames.HasExtension(f, ".pbp")) is { } pbp) { mode.Select("unpack"); source.TryDrop(pbp); ReadInfo(); }
    }

    protected override async Task<string?> ValidateAsync()
    {
        if (IsUnpack)
        {
            if (source.Check() is { } error) return error;
            chosenFolder = unpackTarget.IsEmpty ? FileNames.MakeUnique(Path.Combine(Path.GetDirectoryName(Path.GetFullPath(source.Value))!, Path.GetFileNameWithoutExtension(source.Value))) : unpackTarget.Value;
            if (Directory.Exists(chosenFolder) && Directory.EnumerateFileSystemEntries(chosenFolder).Any()
                && !await AppHost.Dialogs.ConfirmAsync(T("Folder is not empty"), T($"{chosenFolder} already contains files. Files with the same name are replaced."), T("Unpack here"))) return "";
            return null;
        }

        foreach (var field in partFields.Where(f => !f.IsEmpty))
            if (PbpFile.CheckPart(Parts[partFields.IndexOf(field)].Name, field.Value) is { } problem) return Titled(field.Label, problem);
        chosenFile = await AppHost.Dialogs.ResolveTargetAsync(packTarget.Value);
        return chosenFile is null ? "" : null;
    }

    protected override Task<ToolResult?> ExecuteAsync(Operation operation)
    {
        if (IsUnpack)
        {
            using var pbp = PbpFile.Open(source.Value);
            var written = pbp.Extract(chosenFolder, operation);
            return Task.FromResult<ToolResult?>(new ToolResult(T(written.Count, $"{written.Count} part was written: {ListOf(written.Select(s => s.Name))}.", $"{written.Count} parts were written: {ListOf(written.Select(s => s.Name))}.")) { OutputPath = chosenFolder });
        }
        PbpFile.Pack([.. partFields.Select(f => f.IsEmpty ? null : f.Value)], chosenFile!, operation);
        return Task.FromResult<ToolResult?>(new ToolResult(T($"{Path.GetFileName(chosenFile)} was built ({ByteSize.Format(ByteSize.OfFile(chosenFile!))}).")) { OutputPath = chosenFile });
    }

    private string chosenFolder = "";
    private string? chosenFile;

    private bool IsUnpack => mode.ValueAs<string>() == "unpack";

    private void UpdateMode()
    {
        bool unpack = IsUnpack;
        RunLabel = unpack ? T("Unpack") : T("Build");
        Sections[0].IsVisible = unpack;
        Sections[1].IsVisible = !unpack;
    }

    private void ReadInfo()
    {
        content.Text = "";
        content.IsVisible = false;
        if (source.IsEmpty || !File.Exists(source.Value)) return;
        try
        {
            using var pbp = PbpFile.Open(source.Value);
            string parts = ListOf(pbp.Sections.Where(s => !s.IsEmpty).Select(s => $"{s.Name} ({ByteSize.Format(s.Size)})"));
            content.Text = T($"{PbpFile.Describe(pbp.Content)}. Parts: {parts}");
            content.IsVisible = true;
        }
        catch (Exception ex) when (ex is UserException or IOException) { content.Text = UserException.Describe(ex); content.IsVisible = true; }
    }

    private string SuggestPbpName()
        => partFields[0].Value.Length > 0 && SfoFile.TryParse(ReadSafe(partFields[0].Value)) is { } sfo && sfo.Text("TITLE") is { Length: > 0 } title
            ? FileNames.Clean(TitleTexts.OneLine(title)) + ".PBP" : "game.PBP";

    private static byte[] ReadSafe(string path)
    {
        try { return File.ReadAllBytes(path); }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { return []; }
    }
}
