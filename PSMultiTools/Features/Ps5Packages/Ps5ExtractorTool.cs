using PSMultiTools.Core.Common;
using PSMultiTools.Core.Packages;
using PSMultiTools.Services;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps5Packages;

/// <summary>Extracts PS5 packages: everything from fake-signed ones and packages for debug mode, the metadata from packages of the store.</summary>
public sealed class Ps5ExtractorTool : FormTool
{
    private readonly FileField source = new(T("PS5 package"), new FileType(T("Packages"), "*.pkg")) { IsRequired = true, DialogKey = "ps5.pkg" };
    private readonly InfoField title = new(T("Title")) { IsVisible = false };
    private readonly InfoField kind = new(T("Kind")) { IsVisible = false };
    private readonly FolderField target = new(T("Extract to"))
    {
        IsRequired = true, DialogKey = "ps5.extracted", Help = T("A new folder with the name of the package is created there."),
    };
    private readonly TextField passcode = new(T("Passcode"))
    {
        IsRequired = true, IsCode = true, MaxLength = 32, Text = Ps5Project.DefaultPasscode, Validate = Ps5Project.CheckPasscode,
        Help = T("Fake-signed packages only need it for their network files and licenses. Most other packages use 32 zeros."),
    };
    private readonly CheckField installationData = new(T("Also extract the installation data (sce_suppl)"))
    {
        Help = T("Tables for the installer. They are not needed to run or repack the app."),
    };
    private readonly NoteField storeNote = new(T("The game files of store packages are encrypted with a key that only a console has. Only param.json, pictures, trophies and tables can be extracted from this package.")) { IsVisible = false };
    private Ps5PackageType? type;

    public Ps5ExtractorTool()
    {
        RunLabel = T("Extract");
        AddSection(null, source, title, kind, storeNote, target);
        AddSection(T("Options"), passcode, installationData);
        source.Changed += Show;
    }

    protected override string JobTitle => T("Extracting the package");

    public override void UseFiles(IReadOnlyList<string> files) => source.TryDrop(files[0]);

    protected override async Task<string?> ValidateAsync()
    {
        string folder = Folder;
        if (Directory.Exists(folder) && Directory.EnumerateFileSystemEntries(folder).Any()
            && !await AppHost.Dialogs.ConfirmAsync(T("Extract into the existing folder?"), T($"{folder} is not empty. Files with the same name are replaced."), T("Extract"))) return "";
        return null;
    }

    protected override Task<ToolResult?> ExecuteAsync(Operation operation)
    {
        var result = Ps5Extractor.Extract(source.Value, Folder, new Ps5ExtractOptions(passcode.Value, type == Ps5PackageType.Debug, installationData.IsChecked), operation);
        string text = Sentences(T(result.Files, $"{result.Files} file was extracted.", $"{result.Files} files were extracted."), type == Ps5PackageType.Debug ? null : T("The game files are encrypted and were left out."));
        return Task.FromResult<ToolResult?>(new ToolResult(text) { OutputPath = Folder });
    }

    private string Folder => Path.Combine(target.Value, FileNames.Clean(Path.GetFileNameWithoutExtension(source.Value)));

    private void Show(string path)
    {
        title.IsVisible = kind.IsVisible = storeNote.IsVisible = false;
        type = null;
        if (!File.Exists(path)) return;
        try
        {
            using var package = Ps5Package.Open(path);
            type = package.Type;
            title.Text = $"{package.Title} ({package.TitleId})";
            string origin = type switch { Ps5PackageType.Debug => package.IsFakeSigned ? T("fake-signed") : T("for debug mode"), Ps5PackageType.Retail => T("from the store"), _ => T("metadata only") };
            kind.Text = ListOf([T(package.Kind), origin, ByteSize.Format(package.Size)]);
            title.IsVisible = kind.IsVisible = true;
        }
        catch (Exception ex) when (ex is UserException or IOException or UnauthorizedAccessException) { source.Error = UserException.Describe(ex); }
        storeNote.IsVisible = type is Ps5PackageType.Retail or Ps5PackageType.Metadata;
        passcode.IsEnabled = installationData.IsEnabled = type is null or Ps5PackageType.Debug;
    }
}
