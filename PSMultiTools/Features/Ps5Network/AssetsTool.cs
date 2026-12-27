using System.Collections.ObjectModel;
using Avalonia;
using Avalonia.Media;
using Avalonia.Media.Imaging;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Imaging;
using PSMultiTools.Core.Ps5;
using PSMultiTools.Services;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Ps5Network;

/// <summary>A file of the list.</summary>
public sealed record AssetItem(GameAsset Asset)
{
    public string Name => Asset.Name;
    public string Folder => Path.GetDirectoryName(Asset.RelativePath) ?? "";
    public string SizeText => ByteSize.Format(Asset.Size);
    public string Icon => Asset.Kind switch { AssetKind.Video => "Icon.Film", AssetKind.Sound => "Icon.AudioLines", AssetKind.Picture => "Icon.Image", _ => "Icon.Type" };

    public override string ToString() => Name;
}

/// <summary>A filter with the number of its files.</summary>
public sealed partial class AssetFilter(string name, AssetKind? kind, int count) : ObservableObject
{
    public string Label => $"{name} ({count})";
    public AssetKind? Kind => kind;

    [ObservableProperty]
    public partial bool IsSelected { get; set; }
}

/// <summary>Shows the videos, sounds, pictures and fonts of a game folder.</summary>
public sealed partial class AssetsTool : ToolViewModel
{
    private const long MaxPictureSize = 256L << 20;
    private const int MaxPreviewSize = 1920;
    private IReadOnlyList<AssetItem> all = [];
    private int request;

    [ObservableProperty]
    public partial string Folder { get; private set; } = "";

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasNoAssets))]
    public partial bool HasAssets { get; private set; }

    public bool HasNoAssets => !HasAssets;

    [ObservableProperty]
    public partial string EmptyText { get; private set; } = T("Choose the folder of a decrypted PS5 or PS4 game, or drop it here.");

    public ObservableCollection<AssetFilter> Filters { get; } = [];

    [ObservableProperty]
    public partial IReadOnlyList<AssetItem> Visible { get; private set; } = [];

    [ObservableProperty]
    public partial string Search { get; set; } = "";

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasSelection))]
    public partial AssetItem? Selected { get; set; }

    public bool HasSelection => Selected is not null;

    /// <summary>False hides the list, so videos and pictures get the whole page.</summary>
    [ObservableProperty]
    public partial bool IsListVisible { get; set; } = true;

    /// <summary>The video or sound that plays.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasMedia), nameof(HasSound))]
    public partial string? MediaFile { get; private set; }

    public bool HasMedia => MediaFile is not null;

    public bool HasSound => HasMedia && Selected?.Asset.Kind == AssetKind.Sound;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasPicture))]
    public partial Bitmap? Picture { get; private set; }

    public bool HasPicture => Picture is not null;

    /// <summary>True for pictures, false for the sample text of a font.</summary>
    public bool IsPicture => Selected?.Asset.Kind == AssetKind.Picture;

    /// <summary>Size, dimensions and errors of the selected file.</summary>
    [ObservableProperty]
    public partial string Details { get; private set; } = "";

    public override void UseFiles(IReadOnlyList<string> files)
    {
        string path = files[0];
        _ = OpenAsync(Directory.Exists(path) ? path : Path.GetDirectoryName(path)!, Directory.Exists(path) ? null : path);
    }

    public override void OnHidden() => MediaFile = null;

    public override void OnShown()
    {
        if (Selected is { Asset.Kind: AssetKind.Video or AssetKind.Sound } item) MediaFile = item.Asset.Path;
    }

    [RelayCommand]
    private async Task ChooseFolderAsync()
    {
        if (await AppHost.Files.OpenFolderAsync(T("Choose a game folder"), "ps5.assets") is { } folder) await OpenAsync(folder);
    }

    [RelayCommand]
    private void ToggleList() => IsListVisible = !IsListVisible;

    [RelayCommand]
    private void SelectFilter(AssetFilter filter)
    {
        foreach (var option in Filters) option.IsSelected = ReferenceEquals(option, filter);
        ApplyFilter();
    }

    [RelayCommand]
    private void ShowInFolder()
    {
        if (Selected is { } item) SystemOpen.Reveal(item.Asset.Path);
    }

    [RelayCommand]
    private async Task SaveAsPngAsync()
    {
        if (Selected is not { Asset.Kind: AssetKind.Picture } item) return;
        if (await AppHost.Files.SaveFileAsync(T("Save as PNG"), "ps5.assets.png", Path.GetFileNameWithoutExtension(item.Name) + ".png", new FileType(T("PNG pictures"), "*.png")) is not { } target) return;
        try
        {
            await Task.Run(() => OutputFile.WriteAllBytes(target, Pictures.ToPng(File.ReadAllBytes(item.Asset.Path))));
            AppHost.Toasts.Success(T($"{Path.GetFileName(target)} was saved."), new ToastAction(T("Open folder"), () => SystemOpen.Reveal(target)));
        }
        catch (Exception ex) when (ex is UserException or IOException or UnauthorizedAccessException) { AppHost.Toasts.Error(T($"The picture could not be saved. {UserException.Describe(ex)}")); }
    }

    partial void OnSearchChanged(string value) => ApplyFilter();

    partial void OnSelectedChanged(AssetItem? value)
    {
        (MediaFile, Picture, Details) = (null, null, "");
        OnPropertyChanged(nameof(IsPicture));
        if (value is not null) _ = ShowAsync(value, ++request);
    }

    private async Task OpenAsync(string folder, string? select = null)
    {
        IReadOnlyList<GameAsset>? found = null;
        await RunJobAsync(T("Search the game folder"), operation =>
        {
            found = GameAssets.Find(folder, operation);
            return Task.FromResult<ToolResult?>(null);
        });
        if (found is null) return;
        Selected = null;
        Folder = folder;
        all = [.. found.Select(a => new AssetItem(a))];
        HasAssets = all.Count > 0;
        EmptyText = T($"{Path.GetFileName(Path.TrimEndingDirectorySeparator(folder))} contains no videos, sounds, pictures or fonts that can be shown.");
        Filters.Clear();
        Filters.Add(new AssetFilter(T("All"), null, all.Count) { IsSelected = true });
        foreach (var (name, kind) in new[] { (T("Videos"), AssetKind.Video), (T("Sounds"), AssetKind.Sound), (T("Pictures"), AssetKind.Picture), (T("Fonts"), AssetKind.Font) })
            if (all.Count(a => a.Asset.Kind == kind) is > 0 and var count) Filters.Add(new AssetFilter(name, kind, count));
        Search = "";
        ApplyFilter();
        Selected = all.FirstOrDefault(a => a.Asset.Path == select);
    }

    private void ApplyFilter()
    {
        var kind = Filters.FirstOrDefault(f => f.IsSelected)?.Kind;
        string text = Search.Trim();
        Visible = [.. all.Where(a => (kind is null || a.Asset.Kind == kind) && (text.Length == 0 || Contains(a.Asset.RelativePath, text)))];
    }

    private async Task ShowAsync(AssetItem item, int current)
    {
        Details = item.SizeText;
        try
        {
            switch (item.Asset.Kind)
            {
                case AssetKind.Video or AssetKind.Sound: MediaFile = item.Asset.Path; break;
                case AssetKind.Picture:
                    if (item.Asset.Size > MaxPictureSize) throw new UserException(T("The picture is too large to be shown."));
                    var (picture, width, height) = await Task.Run(() => LoadPicture(item.Asset.Path));
                    // Another file was chosen in the meantime.
                    if (current != request) return;
                    Picture = picture;
                    Details = ListOf([T($"{width} x {height} pixels"), item.SizeText]);
                    break;
                case AssetKind.Font:
                    uint color = TextColor();
                    var (name, sample) = await Task.Run(() => FontSample.Render(item.Asset.Path, color));
                    if (current != request) return;
                    Picture = new Bitmap(new MemoryStream(sample));
                    Details = ListOf([name, item.SizeText]);
                    break;
            }
        }
        catch (Exception ex)
        {
            AppLog.Error($"{item.Asset.Path} could not be shown", ex);
            if (current == request) Details = T($"This file cannot be shown. {UserException.Describe(ex)}");
        }
    }

    /// <summary>The picture for the page and its real size. Large textures are made smaller, because the way over PNG would take seconds.</summary>
    private static (Bitmap Picture, int Width, int Height) LoadPicture(string path)
    {
        byte[] data = File.ReadAllBytes(path);
        var (width, height) = Pictures.SizeOf(data);
        if (DdsImage.IsDds(data))
        {
            double scale = Math.Min(1, (double)MaxPreviewSize / Math.Max(width, height));
            data = Pictures.ToPng(data, Math.Max(1, (int)(width * scale)), Math.Max(1, (int)(height * scale)));
        }
        return (new Bitmap(new MemoryStream(data)), width, height);
    }

    /// <summary>The text color of the theme for the sample text.</summary>
    private static uint TextColor()
        => Application.Current is { } app && app.TryGetResource("Fg", app.ActualThemeVariant, out object? found) && found is ISolidColorBrush brush ? brush.Color.ToUInt32() : 0xFF808080;
}
