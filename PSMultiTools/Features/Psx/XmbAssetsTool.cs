using Avalonia;
using Avalonia.Media;
using Avalonia.Media.Imaging;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Imaging;
using PSMultiTools.Core.Psx.Xmb;
using PSMultiTools.Dialogs;
using PSMultiTools.Services;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Psx;

/// <summary>A file of the menu in the list.</summary>
public sealed record AssetRow(XmbAsset Asset)
{
    public string Name => Asset.Name;

    public override string ToString() => Name;

    public string Folder => Asset.Folder.Length > 0 ? Asset.Folder : T("Main folder");

    public string Icon => Asset.Kind switch
    {
        XmbAssetKind.Picture => "Icon.Image",
        XmbAssetKind.Video => "Icon.Film",
        XmbAssetKind.Sound => "Icon.FileMusic",
        XmbAssetKind.Font => "Icon.Type",
        XmbAssetKind.Xml => "Icon.FileCode",
        _ => "Icon.BookOpen",
    };
}

/// <summary>Kind of files the list shows.</summary>
public sealed record AssetFilter(string Name, Func<XmbAssetKind, bool> Matches)
{
    public override string ToString() => Name;
}

/// <summary>Shows and replaces the files of a copy of the menu (folder "xosd" or "_system" of the PSX).</summary>
public sealed partial class XmbAssetsTool : ToolViewModel
{
    private const int MaxTextPreview = 200_000;
    private IReadOnlyList<AssetRow> all = [];
    private int previewNumber;

    public XmbAssetsTool()
    {
        Filter = Filters[0];
        XmbFiles.Changed.Listen(this, static (page, path) => { if (page.Selected?.Asset.Path == path) _ = page.PreviewAsync(); });
    }

    public IReadOnlyList<AssetFilter> Filters { get; } =
    [
        new(T("All files"), _ => true), new(T("Pictures"), k => k == XmbAssetKind.Picture), new(T("Videos"), k => k == XmbAssetKind.Video), new(T("Sounds"), k => k == XmbAssetKind.Sound),
        new(T("Fonts"), k => k == XmbAssetKind.Font), new(T("Texts"), k => k is XmbAssetKind.Xml or XmbAssetKind.Dictionary),
    ];

    [ObservableProperty]
    public partial AssetFilter Filter { get; set; }

    [ObservableProperty]
    public partial string Search { get; set; } = "";

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasFolder))]
    public partial string Folder { get; private set; } = "";

    public bool HasFolder => Folder.Length > 0;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(CountText))]
    public partial IReadOnlyList<AssetRow> Visible { get; private set; } = [];

    public string CountText => T(Visible.Count, $"{Visible.Count} file", $"{Visible.Count} files");

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasSelection), nameof(CanEditPicture), nameof(CanEditText))]
    [NotifyCanExecuteChangedFor(nameof(ReplaceCommand), nameof(EditCommand), nameof(RevealCommand))]
    public partial AssetRow? Selected { get; set; }

    public bool HasSelection => Selected is not null;

    public bool CanEditPicture => Selected?.Asset.Kind == XmbAssetKind.Picture;

    public bool CanEditText => Selected?.Asset.IsText == true;

    /// <summary>The list is hidden, so the preview has the whole page.</summary>
    [ObservableProperty]
    public partial bool IsLarge { get; set; }

    // --- Preview ---

    [ObservableProperty]
    public partial Bitmap? Picture { get; private set; }

    /// <summary>Text of an XML file or dictionary.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasText))]
    public partial string? Text { get; private set; }

    public bool HasText => Text is not null;

    /// <summary>File that plays. Null after "Stop".</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsStopped))]
    public partial string? Media { get; private set; }

    [ObservableProperty]
    public partial bool IsMedia { get; private set; }

    [ObservableProperty]
    public partial bool IsSound { get; private set; }

    public bool IsStopped => Media is null;

    /// <summary>Size, format and dimensions.</summary>
    [ObservableProperty]
    public partial string Details { get; private set; } = "";

    [ObservableProperty]
    public partial string? Problem { get; private set; }

    /// <summary>The original file is kept beside the replaced one.</summary>
    [ObservableProperty]
    public partial bool HasBackup { get; private set; }

    partial void OnFilterChanged(AssetFilter value) => ShowMatches();

    partial void OnSearchChanged(string value) => ShowMatches();

    partial void OnSelectedChanged(AssetRow? value) => _ = PreviewAsync();

    public override void UseFiles(IReadOnlyList<string> files)
    {
        string first = files[0];
        if (Directory.Exists(first)) _ = LoadAsync(first);
        else if (Path.GetDirectoryName(first) is { } folder) _ = LoadAsync(folder, first);
    }

    /// <summary>The sample of a font uses the text color of the theme.</summary>
    public void OnThemeChanged()
    {
        if (Selected?.Asset.Kind == XmbAssetKind.Font) _ = PreviewAsync();
    }

    /// <summary>Nothing plays while another page is shown.</summary>
    public override void OnHidden() => Media = null;

    [RelayCommand]
    private async Task OpenFolderAsync()
    {
        if (await AppHost.Files.OpenFolderAsync(T("Folder with the files of the menu"), "psx.assets") is { } folder) await LoadAsync(folder);
    }

    [RelayCommand]
    private Task ReloadAsync() => HasFolder ? LoadAsync(Folder, Selected?.Asset.Path) : Task.CompletedTask;

    public async Task LoadAsync(string folder, string? select = null)
    {
        IReadOnlyList<XmbAsset> found = [];
        if (await RunJobAsync(T("Search the files of the menu"), operation =>
        {
            found = XmbAsset.FindAll(folder, operation);
            return Task.FromResult<ToolResult?>(found.Count == 0 ? new ToolResult(T($"{folder} has no pictures, videos, sounds, fonts or texts of the menu.")) { IsWarning = true } : new ToolResult(""));
        }) is not { } result) return;
        Folder = folder;
        all = [.. found.Select(a => new AssetRow(a))];
        ShowMatches(select);
        if (!result.IsWarning) { Result = null; Log.Clear(); }
    }

    // --- Player ---

    [RelayCommand]
    private void Play() => Media = Selected?.Asset.Path;

    [RelayCommand]
    private void Stop() => Media = null;

    [RelayCommand]
    private void ToggleLarge() => IsLarge = !IsLarge;

    // --- File ---

    [RelayCommand(CanExecute = nameof(HasSelection))]
    private void Reveal() => SystemOpen.Reveal(Selected!.Asset.Path);

    /// <summary>Opens a picture in the graphics editor and a text in the text editor.</summary>
    [RelayCommand(CanExecute = nameof(HasSelection))]
    private void Edit()
    {
        if (CanEditPicture) AppHost.Navigator.OpenTool("psx.xmb.graphics", [Selected!.Asset.Path]);
        else if (CanEditText) AppHost.Navigator.OpenTool("psx.xmb", [Selected!.Asset.Path]);
    }

    /// <summary>Puts another file of the same kind into the place of this one. The original is kept.</summary>
    [RelayCommand(CanExecute = nameof(HasSelection))]
    private async Task ReplaceAsync()
    {
        var asset = Selected!.Asset;
        string extension = Path.GetExtension(asset.Path);
        if (await AppHost.Files.OpenFileAsync(T($"New file for {asset.Name}"), "psx.replace", new FileType(T($"{extension.TrimStart('.').ToUpperInvariant()} files"), $"*{extension.ToLowerInvariant()}", $"*{extension.ToUpperInvariant()}")) is not { } source) return;
        try
        {
            byte[] data = await File.ReadAllBytesAsync(source);
            string? size = null, type = null;
            if (asset.Kind == XmbAssetKind.Picture)
            {
                var (now, wanted) = (Pictures.SizeOf(data), Pictures.SizeOf(await File.ReadAllBytesAsync(asset.Path)));
                if (now != wanted) size = T($"The new picture has {now.Width} x {now.Height} pixels, the old one {wanted.Width} x {wanted.Height}. The menu may show it incorrectly.");
            }
            if (!FileNames.HasExtension(source, extension)) type = T($"The new file is not a {extension} file.");
            if (!await AppHost.Dialogs.ConfirmAsync(T("Replace file"), Sentences(T($"Replace {asset.Name} with {Path.GetFileName(source)}? The original stays in the same folder as {asset.Name}.bak."), size, type), T("Replace"))) return;
            Media = null;
            await Task.Run(() => XmbAsset.Replace(asset.Path, data));
            AppHost.Toasts.Success(T($"{asset.Name} was replaced."));
            XmbFiles.NotifyChanged(asset.Path);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or UserException) { await AppHost.Dialogs.ErrorAsync(T("File not replaced"), ex); }
    }

    /// <summary>Brings the original file back.</summary>
    [RelayCommand]
    private async Task RestoreAsync()
    {
        if (Selected?.Asset is not { } asset || !await AppHost.Dialogs.ConfirmAsync(T("Restore the original"), T($"Bring back the original of {asset.Name}? The current file will be lost."), T("Restore"))) return;
        try
        {
            Media = null;
            await Task.Run(() => { OutputFile.WriteAllBytes(asset.Path, File.ReadAllBytes(asset.Path + ".bak")); File.Delete(asset.Path + ".bak"); });
            XmbFiles.NotifyChanged(asset.Path);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { await AppHost.Dialogs.ErrorAsync(T("Original not restored"), ex); }
    }

    private void ShowMatches(string? select = null)
    {
        select ??= Selected?.Asset.Path;
        string search = Search.Trim();
        Visible = [.. all.Where(r => Filter.Matches(r.Asset.Kind) && (search.Length == 0 || Contains(r.Asset.RelativePath, search)))];
        Selected = Visible.FirstOrDefault(r => r.Asset.Path == select) ?? Visible.FirstOrDefault();
    }

    /// <summary>Shows the selected file. A newer selection makes the older one stop.</summary>
    private async Task PreviewAsync()
    {
        int number = ++previewNumber;
        (Picture, Text, Media, Problem, Details, IsMedia, IsSound, HasBackup) = (null, null, null, null, "", false, false, false);
        if (Selected?.Asset is not { } asset) return;
        HasBackup = File.Exists(asset.Path + ".bak");
        (IsMedia, IsSound) = (asset.Kind is XmbAssetKind.Video or XmbAssetKind.Sound, asset.Kind == XmbAssetKind.Sound);
        try
        {
            string size = ByteSize.Format(ByteSize.OfFile(asset.Path));
            Details = size;
            switch (asset.Kind)
            {
                case XmbAssetKind.Picture or XmbAssetKind.Font:
                    var color = TextColor();
                    var (bitmap, info) = await Task.Run(() =>
                    {
                        if (asset.Kind == XmbAssetKind.Font)
                        {
                            var (sample, name) = FontPreview.Render(asset.Path, 900, color);
                            return (new Bitmap(new MemoryStream(sample)), ListOf([name, size]));
                        }
                        byte[] data = File.ReadAllBytes(asset.Path);
                        var (width, height) = Pictures.SizeOf(data);
                        return (new Bitmap(new MemoryStream(Pictures.ToPng(data))), ListOf([T($"{width} x {height} pixels"), size]));
                    });
                    if (number == previewNumber) (Picture, Details) = (bitmap, info);
                    break;
                case XmbAssetKind.Xml or XmbAssetKind.Dictionary:
                    var file = await Task.Run(() => XmbTextFile.Load(asset.Path));
                    if (number == previewNumber) (Text, Details) = (file.Text.Length > MaxTextPreview ? file.Text[..MaxTextPreview] + "\n..." : file.Text, ListOf([file.EncodingName, size]));
                    break;
            }
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or UserException or ArgumentException)
        {
            AppLog.Error($"{asset.Path} cannot be shown", ex);
            if (number == previewNumber) Problem = ex is ArgumentException ? T("The file cannot be shown. It may be damaged.") : UserException.Describe(ex);
        }
    }

    /// <summary>Color of texts in the current theme, for the sample of a font.</summary>
    private static Rgba TextColor() => Application.Current is { } app && app.TryGetResource("Fg", app.ActualThemeVariant, out object? value) && value is ISolidColorBrush { Color: var color } ? new Rgba(color.R, color.G, color.B, color.A) : new Rgba(128, 128, 128, 255);
}

/// <summary>Tells the pages of the menu files about changes.</summary>
internal static class XmbFiles
{
    /// <summary>Raised with the path of a file that was written.</summary>
    public static PageEvent<string> Changed { get; } = new();

    public static void NotifyChanged(string path) => Changed.Raise(path);
}
