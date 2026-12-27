using System.Collections.ObjectModel;
using Avalonia.Media.Imaging;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Formats;
using PSMultiTools.Core.Library;
using PSMultiTools.Core.Packages;
using PSMultiTools.Services;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Packages;

/// <summary>Shows everything that can be read from a package, a game folder, a PBP file or a PARAM.SFO.</summary>
public sealed partial class PackageInfoTool : ToolViewModel
{
    private const string DialogKey = "pkg.info";
    private static readonly FileType[] FileTypes = [new(Mark("Packages"), "*.pkg", "*.pbp"), new(Mark("Parameter files"), "PARAM.SFO", "param.sfo", "*.sfo", "param.json")];
    private CancellationTokenSource? loading;
    private byte[]? icon;
    private byte[]? background;

    public PackageInfoTool()
    {
        AppHost.Sound.Listen(this, static (page, name) => { if (name == nameof(SoundPlayer.Current)) page.OnPropertyChanged(nameof(IsMusicPlaying)); });
    }

    /// <summary>The open package, or null.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasPackage), nameof(IsEmpty), nameof(Subtitle), nameof(Chips), nameof(Notice), nameof(HasNotice), nameof(HasMusic), nameof(IsMusicPlaying))]
    public partial PackageInfo? Package { get; private set; }

    public bool HasPackage => Package is not null;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsEmpty))]
    public partial bool IsLoading { get; private set; }

    public bool IsEmpty => Package is null && !IsLoading;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasIcon))]
    public partial Bitmap? Icon { get; private set; }

    public bool HasIcon => Icon is not null;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasBackground))]
    public partial Bitmap? Background { get; private set; }

    public bool HasBackground => Background is not null;

    /// <summary>True when there is any picture to save.</summary>
    public bool HasPictures => HasIcon || HasBackground;

    public string Subtitle => Package is not { } p ? "" : string.Join("   ", new[] { p.TitleId, p.ContentId }.Where(t => t.Length > 0));

    public IReadOnlyList<string> Chips => Package is not { } p ? [] : [.. new[] { p.ConsoleName, T(p.Kind), T(p.Format), T(p.Region), p.Size > 0 ? ByteSize.Format(p.Size) : "" }.Where(t => t.Length > 0)];

    /// <summary>A warning, or the reason why no files are shown.</summary>
    public string Notice => Package?.Warning ?? (Package is { Files.Count: 0 } p ? p.FilesProblem : null) ?? "";

    public bool HasNotice => Notice.Length > 0;

    public ObservableCollection<InfoTab> Tabs { get; } = [];

    [ObservableProperty]
    public partial InfoTab? SelectedTab { get; set; }

    public bool HasMusic => Package?.Sound() is not null;

    public bool IsMusicPlaying => Package is { } p && AppHost.Sound.Current == p.Path;

    /// <summary>Other tools that open the same kind of file.</summary>
    public ObservableCollection<ToolInfo> OtherTools { get; } = [];

    public bool HasOtherTools => OtherTools.Count > 0;

    public override void UseFiles(IReadOnlyList<string> files) => _ = OpenAsync(files[0]);

    public override void OnHidden()
    {
        if (IsMusicPlaying) AppHost.Sound.Stop();
    }

    /// <summary>Reads a package. An older one stays visible until the new one is there.</summary>
    public async Task OpenAsync(string path)
    {
        // A running job still reads the open package.
        if (IsBusy) return;
        loading?.Cancel();
        var current = loading = new CancellationTokenSource();
        var token = current.Token;
        Result = null;
        IsLoading = true;
        try
        {
            var (package, tabs, kind) = await Task.Run(() =>
            {
                var opened = PackageInfo.Open(path);
                return (opened, CreateTabs(opened), FileInspector.Identify(path));
            });
            if (token.IsCancellationRequested) { package.Dispose(); return; }
            Show(package, tabs, kind);
            await LoadPicturesAsync(package, token);
        }
        catch (OperationCanceledException) { /* Another file was opened meanwhile. */ }
        catch (Exception ex) { if (!token.IsCancellationRequested) ShowError(ex); }
        finally { if (ReferenceEquals(loading, current)) IsLoading = false; }
    }

    /// <summary>Token that ends when another package is opened.</summary>
    internal CancellationToken Token => loading?.Token ?? default;

    /// <summary>Runs a job on this page, for the tabs.</summary>
    internal Task<ToolResult?> RunAsync(string title, Func<Operation, Task<ToolResult?>> job) => RunJobAsync(title, job);

    internal void Report(Exception error) => ShowError(error);

    /// <summary>Asks for a file name and saves a picture as PNG.</summary>
    internal async Task SavePictureAsync(byte[] data, string name)
    {
        if (Package is not { } package) return;
        string suggestion = $"{(package.TitleId.Length > 0 ? package.TitleId : package.Title)} {Path.GetFileNameWithoutExtension(name)}.png";
        if (await AppHost.Files.SaveFileAsync(T("Save picture"), "pkg.info.pictures", suggestion, new FileType(T("PNG pictures"), "*.png")) is not { } target) return;
        try
        {
            await Task.Run(() => OutputFile.WriteAllBytes(target, Core.Imaging.Pictures.ToPng(data)));
            AppHost.Toasts.Success(T($"{Path.GetFileName(target)} was saved."), new ToastAction(T("Open folder"), () => SystemOpen.Reveal(target)));
        }
        catch (Exception ex) { ShowError(ex); }
    }

    internal static async Task CopyAsync(string text, string what)
    {
        if (await SystemClipboard.SetTextAsync(text)) AppHost.Toasts.Info(T($"Copied: {what}"));
    }

    partial void OnSelectedTabChanged(InfoTab? value)
    {
        if (value is not null) _ = value.OpenAsync(Token);
    }

    private void Show(PackageInfo package, IReadOnlyList<InfoTab> tabs, FileKind kind)
    {
        if (IsMusicPlaying) AppHost.Sound.Stop();
        var old = Package;
        string? selected = SelectedTab?.Title;
        (icon, background, Icon, Background) = (null, null, null, null);
        Package = package;
        Tabs.Clear();
        foreach (var tab in tabs) Tabs.Add(tab);
        SelectedTab = Tabs.FirstOrDefault(t => t.Title == selected) ?? Tabs[0];
        OtherTools.Clear();
        foreach (var tool in AppHost.Tools.Accepting(kind).Where(t => t.Id != Info.Id)) OtherTools.Add(tool);
        OnPropertyChanged(nameof(HasOtherTools));
        OnPropertyChanged(nameof(HasPictures));
        // Tabs of the old package may still read from it.
        if (old is not null) _ = Task.Delay(TimeSpan.FromSeconds(5)).ContinueWith(_ => old.Dispose(), TaskScheduler.Default);
    }

    private IReadOnlyList<InfoTab> CreateTabs(PackageInfo package)
    {
        var tabs = new List<InfoTab> { new DetailsTab(this, package) };
        if (package.Files.Count > 0 && package.CanSaveFiles) tabs.Add(new FilesTab(this, package));
        if (package.Sfo is not null) tabs.Add(new ParametersTab(this, package));
        if (package.Json is not null) tabs.Add(new JsonTab(this, package));
        if (package.Pictures().Count > 0) tabs.Add(new PicturesTab(this, package));
        if (package.Files.Any(f => FileNames.HasExtension(f.Name, ".trp", ".ucp") && f.Name.Contains("trop", StringComparison.OrdinalIgnoreCase))) tabs.Add(new TrophiesTab(this, package));
        if (package.ReadChanges() is { Count: > 0 } changes) tabs.Add(new ChangesTab(this, package, changes));
        if (File.Exists(package.Path)) tabs.Add(new ChecksumsTab(this, package));
        return tabs;
    }

    private async Task LoadPicturesAsync(PackageInfo package, CancellationToken token)
    {
        var (iconData, backgroundData) = await Task.Run(() => (package.ReadIcon(), package.ReadBackground()), token);
        if (iconData is null && package.CoverUrl is { } url && AppHost.Settings.Library.DownloadCovers) iconData = await CoverCache.GetAsync([url], token);
        var pictures = await Task.Run(() => (Icon: PictureLoader.Create(iconData, 400), Background: PictureLoader.Create(backgroundData, 1280)), token);
        if (token.IsCancellationRequested) return;
        (icon, background) = (iconData, backgroundData);
        (Icon, Background) = pictures;
        OnPropertyChanged(nameof(HasPictures));
    }

    [RelayCommand]
    private async Task ChooseFileAsync()
    {
        if (await AppHost.Files.OpenFileAsync(T("Open package"), DialogKey, FileTypes) is { } path) await OpenAsync(path);
    }

    [RelayCommand]
    private async Task ChooseFolderAsync()
    {
        if (await AppHost.Files.OpenFolderAsync(T("Open the folder of a game"), DialogKey) is { } path) await OpenAsync(path);
    }

    [RelayCommand]
    private void OpenWith(ToolInfo tool)
    {
        if (Package is { } package) AppHost.Navigator.OpenTool(tool.Id, [package.Path]);
    }

    [RelayCommand]
    private void ShowInFolder()
    {
        if (Package is { } package) SystemOpen.Reveal(package.Path);
    }

    [RelayCommand]
    private Task SaveIconAsync() => icon is { } data ? SavePictureAsync(data, "icon") : Task.CompletedTask;

    [RelayCommand]
    private Task SaveBackgroundAsync() => background is { } data ? SavePictureAsync(data, "background") : Task.CompletedTask;

    [RelayCommand]
    private async Task ToggleMusicAsync()
    {
        if (IsMusicPlaying) { AppHost.Sound.Stop(); return; }
        if (Package is not { } package || package.Sound() is not { } sound) return;
        try
        {
            if (await Task.Run(() => package.ReadFile(sound.Name)) is not { } data) throw new UserException(T($"{sound.Name} cannot be read."));
            await AppHost.Sound.PlayAsync(data, Path.GetExtension(sound.Name).ToLowerInvariant(), package.Path);
        }
        catch (Exception ex) { ShowError(ex); }
    }

    [RelayCommand]
    private Task CopyAllAsync()
        => Package is { } package ? CopyAsync(string.Join(Environment.NewLine, package.Details.Select(d => Titled(d.Label, d.Value))), T("All details")) : Task.CompletedTask;
}
