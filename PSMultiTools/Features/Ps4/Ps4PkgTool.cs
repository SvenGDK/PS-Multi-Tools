using Avalonia.Media.Imaging;
using CommunityToolkit.Mvvm.ComponentModel;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Library;
using PSMultiTools.Core.Packages;
using PSMultiTools.Services;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps4;

/// <summary>Extracts the files of a PS4 fake package, or of a retail package when the passcode is known.</summary>
public sealed partial class Ps4PkgTool : FormTool
{
    private readonly FileField pkg = new(T("PS4 package"), new FileType(T("PS4 packages"), "*.pkg")) { IsRequired = true, DialogKey = "ps4.pkg" };
    private readonly FolderField target = new(T("Output folder")) { DialogKey = "ps4.extract", Help = T("Empty: a folder next to the package with its name.") };
    private readonly TextField passcode = new(T("Passcode (only for a retail package)")) { IsCode = true, MaxLength = 32, Placeholder = T("32 characters"), Help = T("Fake packages need none. A retail package only opens with the passcode it was built with.") };
    private readonly ChoiceField layout = new(T("Folder layout"), [new Choice(T("One app folder (sce_sys inside)"), Ps4ExtractLayout.Application, T("The layout a PS4 uses. Emulators and the library read it.")), new Choice(T("Image0 and Sc0"), Ps4ExtractLayout.ImageAndSystem, T("The two folders of the PS4 publishing tools."))], 0) { AsButtons = true };

    public Ps4PkgTool()
    {
        RunLabel = T("Extract");
        AddSection(null, pkg, target);
        AddSection(T("Options"), passcode, layout);
        pkg.Changed += _ => ReadInfo();
    }

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasInfo))]
    public partial string PackageTitle { get; private set; } = "";

    public bool HasInfo => PackageTitle.Length > 0;

    [ObservableProperty]
    public partial string ContentId { get; private set; } = "";

    [ObservableProperty]
    public partial string Kind { get; private set; } = "";

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasCover))]
    public partial Bitmap? Cover { get; private set; }

    public bool HasCover => Cover is not null;

    public override void UseFiles(IReadOnlyList<string> files)
    {
        if (files.Count > 0 && pkg.TryDrop(files[0])) ReadInfo();
    }

    protected override async Task<string?> ValidateAsync()
    {
        string folder = target.IsEmpty ? DefaultFolder() : target.Value;
        if (Directory.Exists(folder) && Directory.EnumerateFileSystemEntries(folder).Any()
            && !await AppHost.Dialogs.ConfirmAsync(T("Folder is not empty"), T($"{folder} already contains files. New files are added. Files with the same name are replaced."), T("Extract here"))) return "";
        chosenFolder = folder;
        return null;
    }

    protected override Task<ToolResult?> ExecuteAsync(Operation operation)
    {
        using var extractor = Ps4PackageExtractor.Open(pkg.Value, passcode.Value.Length > 0 ? passcode.Value : null);
        extractor.Extract(chosenFolder, layout.ValueAs<Ps4ExtractLayout>(), operation);
        var actions = new List<ResultAction>();
        if (AppHost.Tools.Find("sfo.editor") is not null && FindSfo(chosenFolder) is { } sfo) actions.Add(new ResultAction(T("Open PARAM.SFO"), () => AppHost.Navigator.OpenTool("sfo.editor", [sfo])));
        return Task.FromResult<ToolResult?>(new ToolResult(T($"The package was extracted into {Path.GetFileName(chosenFolder)}.")) { OutputPath = chosenFolder, Actions = actions });
    }

    private string chosenFolder = "";

    private string DefaultFolder() => FileNames.MakeUnique(Path.Combine(Path.GetDirectoryName(Path.GetFullPath(pkg.Value))!, Path.GetFileNameWithoutExtension(pkg.Value)));

    private static string? FindSfo(string folder) => BackupWalk.FileIn(folder, "sce_sys", "param.sfo") ?? BackupWalk.FileIn(folder, "Sc0", "param.sfo");

    private void ReadInfo()
    {
        PackageTitle = ContentId = Kind = "";
        Cover = null;
        if (pkg.IsEmpty || !File.Exists(pkg.Value)) return;
        try
        {
            using var package = Ps4Package.Open(pkg.Value);
            ContentId = package.ContentId;
            Kind = ListOf([T(package.Kind), package.IsFake ? T("fake package") : T("retail package")]);
            PackageTitle = package.ReadSfo()?.Text("TITLE") is { Length: > 0 } name ? name : package.TitleId;
            passcode.IsVisible = !package.IsFake;
            if (package.ReadEntry("icon0.png") is { Length: > 0 } icon) Cover = Decode(icon);
        }
        catch (Exception ex) when (ex is UserException or IOException) { PackageTitle = UserException.Describe(ex); }
    }

    private static Bitmap? Decode(byte[] data)
    {
        try { using var stream = new MemoryStream(data); return Bitmap.DecodeToWidth(stream, 256, BitmapInterpolationMode.HighQuality); }
        catch (Exception ex) when (ex is ArgumentException or InvalidOperationException) { return null; }
    }
}
