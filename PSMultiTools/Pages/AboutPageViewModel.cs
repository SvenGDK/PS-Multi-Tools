using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Updates;
using PSMultiTools.Services;
using PSMultiTools.Shell;

namespace PSMultiTools.Pages;

/// <summary>Version, updates, links and licenses.</summary>
public sealed partial class AboutPageViewModel : PageViewModel
{
    public override string Title => T("About");

    public override string? NavigationKey => "About";

    public string Version => T($"Version {AppInfo.VersionText}");

    public string Runtime => T($"{System.Runtime.InteropServices.RuntimeInformation.FrameworkDescription} on {FreeBsd.SystemText}");

    public IReadOnlyList<Credit> Credits { get; } = Credit.All;

    public IReadOnlyList<BundledProgram> Programs { get; } = BundledProgram.OfThisCopy();

    public bool HasPrograms => Programs.Count > 0;

    [ObservableProperty]
    public partial string UpdateText { get; private set; } = "";

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasUpdate))]
    public partial UpdateInfo? Update { get; private set; }

    public bool HasUpdate => Update is not null;

    [ObservableProperty]
    public partial bool IsChecking { get; private set; }

    /// <summary>Checks for a new version. A silent check only reports when there is one.</summary>
    public async Task CheckAsync(bool silent)
    {
        if (IsChecking) return;
        IsChecking = true;
        UpdateText = T("Checking for a new version");
        try
        {
            Update = await Task.Run(() => UpdateService.CheckAsync(CancellationToken.None));
            UpdateText = Update is { } update ? T($"Version {update.Version.ToString(3)} is available.") : T("You have the latest version.");
            if (silent && Update is { } found) AppHost.Toasts.Info(T($"PS Multi Tools {found.Version.ToString(3)} is available."), new ToastAction(T("Show"), () => AppHost.Navigator.Open(this, asMainPage: true)));
        }
        catch (Exception ex)
        {
            AppLog.Error("The update check failed", ex);
            UpdateText = silent ? "" : T($"The check failed. {UserException.Describe(ex)}");
        }
        finally { IsChecking = false; }
    }

    [RelayCommand]
    private Task CheckNowAsync() => CheckAsync(silent: false);

    [RelayCommand]
    private async Task InstallAsync()
    {
        if (Update is not { } update) return;
        if (AppHost.Activity.HasRunning && !await AppHost.Dialogs.ConfirmAsync(T("Jobs are running"), T("The program has to restart for the update. Running jobs will be stopped."), T("Update and restart"))) return;
        string? staged = null;
        var item = new ActivityItem { Title = T($"Update to {update.Version.ToString(3)}"), Icon = "Icon.Download", Detail = T("Download and check") };
        bool ready = await AppHost.Activity.RunAsync(item, async operation =>
        {
            staged = await UpdateService.PrepareAsync(update, operation);
            return null;
        }, notify: false);
        if (!ready) { UpdateText = T($"The update could not be downloaded. {item.Status}"); return; }
        try { UpdateService.RestartInto(staged!); }
        catch (Exception ex) { await AppHost.Dialogs.ErrorAsync(T("Update"), ex); }
    }

    [RelayCommand]
    private static void Open(string address) => SystemOpen.Url(address);

    [RelayCommand]
    private static void OpenLogs() => SystemOpen.Folder(AppPaths.Logs);
}

/// <summary>A library or tool of another developer.</summary>
public sealed record Credit(string Name, string By, string License, string Url)
{
    public static IReadOnlyList<Credit> All { get; } =
    [
        new("Avalonia", "AvaloniaUI", "MIT", "https://github.com/AvaloniaUI/Avalonia"),
        new("AvaloniaEdit", "AvaloniaUI", "MIT", "https://github.com/AvaloniaUI/AvaloniaEdit"),
        new("BCnEncoder.NET", "Nominom", "MIT or Unlicense", "https://github.com/Nominom/BCnEncoder.NET"),
        new("CommunityToolkit.Mvvm", ".NET Foundation", "MIT", "https://github.com/CommunityToolkit/dotnet"),
        new("DirectPackageInstaller", "marcussacana", "GPL-3.0", "https://github.com/marcussacana/DirectPackageInstaller"),
        new("DiscUtils", "LTRData", "MIT", "https://github.com/LTRData/DiscUtils"),
        new("FluentFTP", "Robin Rodricks", "MIT", "https://github.com/robinrodricks/FluentFTP"),
        new("HtmlAgilityPack", "ZZZ Projects", "MIT", "https://github.com/zzzprojects/html-agility-pack"),
        new("jxrlib", "Microsoft", "BSD-2-Clause", "https://github.com/4creators/jxrlib"),
        new("LibAtrac9", "Alex Barney", "MIT", "https://github.com/Thealexbarney/LibAtrac9"),
        new("LibOrbisPkg", "maxton, OpenOrbis", "LGPL-3.0", "https://github.com/OpenOrbis/LibOrbisPkg"),
        new("LibProsperoPKG", "SvenGDK", "GPL-3.0", "https://github.com/SvenGDK/LibProsperoPKG"),
        new("LibVLCSharp", "VideoLAN", "LGPL-2.1", "https://github.com/videolan/libvlcsharp"),
        new("Lucide icons", "Lucide contributors", "ISC", "https://lucide.dev"),
        new("pkg-sender", "Loopayeh", "MIT", "https://github.com/Loopayeh/pkg-sender"),
        new("SharpCompress", "Adam Hathcock", "MIT", "https://github.com/adamhathcock/sharpcompress"),
        new("SkiaSharp", "Microsoft", "MIT", "https://github.com/mono/SkiaSharp"),
    ];
}
