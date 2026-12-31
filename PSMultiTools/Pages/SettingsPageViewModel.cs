using System.Globalization;
using Avalonia;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Downloads;
using PSMultiTools.Services;
using PSMultiTools.Shell;
using PSMultiTools.Theme;
using PSMultiTools.Tools;

namespace PSMultiTools.Pages;

/// <summary>A theme with its preview.</summary>
public sealed partial class ThemeOption(ThemeChoice choice) : ObservableObject
{
    public ThemeChoice Choice => choice;

    [ObservableProperty]
    public partial bool IsSelected { get; set; }
}

/// <summary>A language of the list. The first entry follows the system and has no code.</summary>
public sealed record LanguageOption(string Code, string Name)
{
    public override string ToString() => Name;
}

/// <summary>All settings. Changes apply and are saved at once.</summary>
public sealed partial class SettingsPageViewModel : PageViewModel
{
    private bool? opensPackages;

    public SettingsPageViewModel()
    {
        Themes = [.. AppThemes.All.Select(t => new ThemeOption(t))];
        Languages = [new LanguageOption("", T($"Language of the system ({SystemLanguage.Current.Name})")), .. Language.All.Select(l => new LanguageOption(l.Code, l.Name))];
        Addresses =
        [
            new ConsoleAddressViewModel(ConsoleInfo.Of(Core.Consoles.ConsoleId.PS3), Settings.Ps3, hasPayload: false),
            new ConsoleAddressViewModel(ConsoleInfo.Of(Core.Consoles.ConsoleId.PS4), Settings.Ps4, hasPayload: true),
            new ConsoleAddressViewModel(ConsoleInfo.Of(Core.Consoles.ConsoleId.PS5), Settings.Ps5, hasPayload: true),
        ];
        MarkTheme();
    }

    public override string Title => T("Settings");

    public override string? NavigationKey => "Settings";

    private static AppSettings Settings => AppHost.Settings;

    public IReadOnlyList<ThemeOption> Themes { get; }

    public IReadOnlyList<LanguageOption> Languages { get; }

    public LanguageOption SelectedLanguage
    {
        get => Languages.FirstOrDefault(l => l.Code == Settings.Language) ?? Languages[0];
        set { if (value is not null && value.Code != SelectedLanguage.Code) _ = ChangeLanguageAsync(value.Code); }
    }

    public IReadOnlyList<ConsoleAddressViewModel> Addresses { get; }

    public bool FollowSystemTheme { get => Settings.FollowSystemTheme; set { if (Change(s => s.FollowSystemTheme = value)) ApplyTheme(); } }

    public bool CheckForUpdates { get => Settings.CheckForUpdates; set => Change(s => s.CheckForUpdates = value); }

    public bool PlayMusic { get => Settings.Library.PlayMusic; set => Change(s => s.Library.PlayMusic = value); }

    public double SoundVolume { get => Settings.SoundVolume; set => Change(s => s.SoundVolume = (int)value); }

    public bool DownloadCovers { get => Settings.Library.DownloadCovers; set => Change(s => s.Library.DownloadCovers = value); }

    public bool LoadIcons { get => Settings.Library.LoadIcons; set => Change(s => s.Library.LoadIcons = value); }

    public bool LoadBackgrounds { get => Settings.Library.LoadBackgrounds; set => Change(s => s.Library.LoadBackgrounds = value); }

    public bool CheckFiles { get => !Settings.Library.SkipFileChecks; set => Change(s => s.Library.SkipFileChecks = !value); }

    public decimal? ScanThreads { get => Settings.Library.ScanThreads; set { if (value is >= 1 and <= 64) Change(s => s.Library.ScanThreads = (int)value); } }

    public bool FtpLoadIcons { get => Settings.Library.FtpLoadIcons; set => Change(s => s.Library.FtpLoadIcons = value); }

    public bool FtpLoadBackgrounds { get => Settings.Library.FtpLoadBackgrounds; set => Change(s => s.Library.FtpLoadBackgrounds = value); }

    public bool FtpScanAllUsb { get => Settings.Library.FtpScanAllUsb; set => Change(s => s.Library.FtpScanAllUsb = value); }

    public bool FtpScanExt0 { get => Settings.Library.FtpScanExt0; set => Change(s => s.Library.FtpScanExt0 = value); }

    public bool FtpScanExt1 { get => Settings.Library.FtpScanExt1; set => Change(s => s.Library.FtpScanExt1 = value); }

    /// <summary>The setting for .pkg files is stored in the system, not in the settings file.</summary>
    public bool CanOpenPackages => FileAssociation.IsSupported;

    public bool OpensPackages { get => opensPackages ??= FileAssociation.IsActive; set => _ = SetOpensPackagesAsync(value); }

    public string DownloadFolder => Settings.EffectiveDownloadFolder;

    public bool HasOwnDownloadFolder => Settings.DownloadFolder.Length > 0;

    /// <summary>Own address of the server for files without an official page.</summary>
    public string Mirror
    {
        get => Settings.Values.GetValueOrDefault(DownloadCatalog.MirrorKey) ?? "";
        set
        {
            string text = value.Trim().TrimEnd('/');
            MirrorError = text.Length == 0 || (Uri.TryCreate(text, UriKind.Absolute, out var uri) && uri.Scheme is "http" or "https") ? null : T("Enter an address that starts with http:// or https://.");
            if (MirrorError is null) Change(s => s.Values[DownloadCatalog.MirrorKey] = text);
        }
    }

    [ObservableProperty]
    public partial string? MirrorError { get; private set; }

    public string MirrorPlaceholder => DownloadCatalog.MirrorAddress is null ? "http://" : T("Server of this build");

    [ObservableProperty]
    public partial string CacheSize { get; private set; } = "";

    public override void OnShown()
    {
        foreach (var address in Addresses) address.Refresh();
        _ = MeasureCacheAsync();
    }

    /// <summary>The guide in the language of the program.</summary>
    internal static string GuideForTranslations => $"{AppInfo.RepositoryUrl}/blob/main/Docs/{(Texts.Current.Code == "en" ? "" : Texts.Current.Code + "/")}Translations.md";

    /// <summary>The page is gone afterwards, a new one takes its place. When the user stops, the list shows the present language again.</summary>
    private async Task ChangeLanguageAsync(string code)
    {
        if (!await App.ChangeLanguageAsync(code)) OnPropertyChanged(nameof(SelectedLanguage));
    }

    [RelayCommand]
    private static void OpenTranslations() => SystemOpen.Url(GuideForTranslations);

    [RelayCommand]
    private void ChooseTheme(ThemeOption option)
    {
        AppHost.SettingsStore.Update(s => s.Theme = option.Choice.Id);
        ApplyTheme();
        MarkTheme();
    }

    [RelayCommand]
    private async Task ChooseDownloadFolderAsync()
    {
        if (await AppHost.Files.OpenFolderAsync(T("Download folder"), "downloads") is { } folder) SetDownloadFolder(folder);
    }

    [RelayCommand]
    private void ResetDownloadFolder() => SetDownloadFolder("");

    [RelayCommand]
    private void OpenDownloadFolder() => SystemOpen.Folder(DownloadFolder);

    [RelayCommand]
    private async Task ClearCacheAsync()
    {
        try { await Task.Run(() => { if (Directory.Exists(AppPaths.Cache)) Directory.Delete(AppPaths.Cache, recursive: true); }); }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { AppHost.Toasts.Error(T($"Some files could not be deleted. {UserException.Describe(ex)}")); }
        await MeasureCacheAsync();
    }

    [RelayCommand]
    private static void OpenSettingsFolder() => SystemOpen.Folder(AppPaths.UserData);

    private async Task SetOpensPackagesAsync(bool active)
    {
        if (active == opensPackages) return;
        opensPackages = active;
        try
        {
            await Task.Run(() => FileAssociation.SetAsync(active));
            if (active) AppHost.Toasts.Info(T("Package files open with PS Multi Tools now. If another program opens, choose PS Multi Tools under \"Open with\"."));
        }
        catch (Exception ex) { await AppHost.Dialogs.ErrorAsync(T("Package files"), ex); }
        opensPackages = null;
        OnPropertyChanged(nameof(OpensPackages));
    }

    private async Task MeasureCacheAsync() => CacheSize = ByteSize.Format(await Task.Run(() => ByteSize.OfFolder(AppPaths.Cache)));

    private void SetDownloadFolder(string folder)
    {
        AppHost.SettingsStore.Update(s => s.DownloadFolder = folder);
        OnPropertyChanged(nameof(DownloadFolder));
        OnPropertyChanged(nameof(HasOwnDownloadFolder));
    }

    private void MarkTheme()
    {
        foreach (var theme in Themes) theme.IsSelected = theme.Choice.Id.Equals(Settings.Theme, StringComparison.OrdinalIgnoreCase);
    }

    private static void ApplyTheme()
    {
        if (Application.Current is { } app) AppThemes.Apply(app, Settings);
    }

    private bool Change(Action<AppSettings> change, [System.Runtime.CompilerServices.CallerMemberName] string? name = null)
    {
        AppHost.SettingsStore.Update(change);
        OnPropertyChanged(name);
        return true;
    }
}

/// <summary>Address of a console with checks while typing.</summary>
public sealed partial class ConsoleAddressViewModel(ConsoleInfo console, ConsoleAddress address, bool hasPayload) : ObservableObject
{
    public ConsoleInfo Console => console;

    public bool HasPayload => hasPayload;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasHostError))]
    public partial string? HostError { get; private set; }

    public bool HasHostError => HostError is not null;

    public string Host
    {
        get => address.Host;
        set
        {
            string text = value.Trim();
            HostError = text.Length == 0 || Core.Net.HostNames.IsValid(text) ? null : T("Enter an IP address such as 192.168.0.20.");
            if (HostError is not null) return;
            address.Host = text;
            Save();
        }
    }

    public string FtpPort { get => Show(address.FtpPort); set => SetPort(value, p => address.FtpPort = p); }

    public string PayloadPort { get => Show(address.PayloadPort); set => SetPort(value, p => address.PayloadPort = p); }

    public string FtpUser { get => address.FtpUser; set { address.FtpUser = value.Trim(); Save(); } }

    public string FtpPassword { get => address.FtpPassword; set { address.FtpPassword = value; Save(); } }

    /// <summary>Reads the values again after another page changed them.</summary>
    public void Refresh() => OnPropertyChanged(string.Empty);

    private static string Show(int port) => port.ToString(CultureInfo.InvariantCulture);

    private void SetPort(string text, Action<int> set, [System.Runtime.CompilerServices.CallerMemberName] string? name = null)
    {
        if (!int.TryParse(text.Trim(), NumberStyles.None, CultureInfo.InvariantCulture, out int port) || port is < 1 or > 65535) return;
        set(port);
        Save(name);
    }

    private void Save([System.Runtime.CompilerServices.CallerMemberName] string? name = null)
    {
        AppHost.SettingsStore.Save();
        OnPropertyChanged(name);
    }
}
