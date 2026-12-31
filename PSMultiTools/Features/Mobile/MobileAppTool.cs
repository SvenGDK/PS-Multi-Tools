using System.Collections.ObjectModel;
using Avalonia.Threading;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Mobile;
using PSMultiTools.Core.Mobile.Apple;
using PSMultiTools.Dialogs;
using PSMultiTools.Services;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Mobile;

/// <summary>Something that the user has to do on the device after an installation.</summary>
public sealed record NextStep(int Number, string Text);

/// <summary>Installs the app of PS Multi Tools on an iPhone, iPad or Android device that is connected with a cable. Android devices can also load it with a QR code.</summary>
public sealed partial class MobileAppTool : ToolViewModel, IInstallationQuestions
{
    private const string AppleDevicesPage = "https://apps.microsoft.com/detail/9np83lwlpz9k";
    private readonly AppleKeys keys = AppleKeys.Load();
    private readonly AppleDeviceList appleDevices = new();

    /// <summary>The version of the app on each device, read once for every connection.</summary>
    private readonly Dictionary<string, string?> installed = [];
    private static string? lastProblem;
    private AndroidBridge? bridge;
    private CancellationTokenSource? watching;

    public ObservableCollection<MobileDeviceRow> Devices { get; } = [];

    [ObservableProperty]
    public partial bool HasNoDevice { get; private set; } = true;

    /// <summary>The service for iPhone and iPad is missing on this computer.</summary>
    [ObservableProperty]
    public partial bool NeedsAppleService { get; private set; }

    /// <summary>The program for Android devices is missing on this computer.</summary>
    [ObservableProperty]
    public partial bool NeedsBridge { get; private set; }

    /// <summary>What the user has to do on the device during an installation.</summary>
    [ObservableProperty]
    public partial string? Step { get; private set; }

    /// <summary>What the user has to do on the device after an installation.</summary>
    public ObservableCollection<NextStep> NextSteps { get; } = [];

    [ObservableProperty]
    public partial bool HasNextSteps { get; private set; }

    /// <summary>Address of the newest file for Android, for the QR code.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasAndroidAddress))]
    public partial string? AndroidAddress { get; private set; }

    public bool HasAndroidAddress => AndroidAddress is not null;

    /// <summary>A file of this computer in the place of the newest version.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(SourceText), nameof(HasLocalFile))]
    public partial string? LocalFile { get; private set; }

    public bool HasLocalFile => LocalFile is not null;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(SourceText))]
    public partial string? NewestVersion { get; private set; }

    public string SourceText => LocalFile is { } file ? T($"Installs the file {Path.GetFileName(file)}.") : NewestVersion is { } version ? T($"Installs version {version} from GitHub.") : T("Installs the newest version from GitHub.");

    public string? Account => keys.Session?.Email;

    public bool IsSignedIn => keys.Session is not null;

    public string AppleServiceText => OperatingSystem.IsWindows() ? T("For an iPhone or iPad, Windows needs the free app Apple Devices. Install it from the Microsoft Store and open it once.")
        : T("For an iPhone or iPad, your system needs the package usbmuxd. Install it and connect the device again.");

    public bool HasAppleServicePage => OperatingSystem.IsWindows();

    public string BridgeText => AndroidBridge.CanDownload ? T($"For Android devices with a cable, PS Multi Tools uses the program adb of Google ({ByteSize.Format(AndroidBridge.DownloadSize)}). It is not installed on this computer.")
        : T("For Android devices with a cable, install the package adb or android-tools of your system.");

    public bool CanDownloadBridge => AndroidBridge.CanDownload;

    /// <summary>Opens a file that the user has dropped on the window.</summary>
    public override void UseFiles(IReadOnlyList<string> files) => LocalFile = files.FirstOrDefault(IsAppFile) ?? LocalFile;

    private static bool IsAppFile(string file) => FileNames.HasExtension(file, ".ipa", ".apk");

    // ----- The list of devices

    public override void OnShown()
    {
        watching?.Cancel();
        watching = new CancellationTokenSource();
        _ = WatchAsync(watching.Token);
        if (NewestVersion is null) _ = FindNewestAsync(watching.Token);
    }

    public override void OnHidden()
    {
        watching?.Cancel();
        watching = null;
        if (!IsBusy) _ = StopBridgeAsync();
    }

    private async Task StopBridgeAsync()
    {
        try { if (bridge is not null) await bridge.StopAsync(); }
        catch (Exception ex) when (ex is UserException or IOException or InvalidOperationException) { AppLog.Error("adb could not be stopped", ex); }
    }

    private async Task WatchAsync(CancellationToken token)
    {
        try
        {
            while (!token.IsCancellationRequested)
            {
                if (!IsBusy) await RefreshAsync(token);
                await Task.Delay(2000, token);
            }
        }
        catch (OperationCanceledException) { /* The user has left the page. */ }
    }

    private async Task RefreshAsync(CancellationToken token)
    {
        bridge ??= await Task.Run(AndroidBridge.Find, token);
        // One device that does not answer must not hold up the other one.
        var iphones = Task.Run(() => TryAsync(() => appleDevices.ReadAsync(token)), token);
        var android = bridge is null ? [] : await Task.Run(() => TryAsync<IReadOnlyList<AndroidDevice>?>(async () => await bridge.ListAsync(token).ConfigureAwait(false)), token) ?? [];
        var apple = await iphones;
        if (token.IsCancellationRequested || IsBusy) return;
        (NeedsAppleService, NeedsBridge) = (apple is null, bridge is null);
        var rows = (apple ?? []).Where(d => d.Kind is "iPhone" or "iPad").Select(d => new MobileDeviceRow(d, null, installed.GetValueOrDefault(d.Connection.Udid)))
            .Concat(android.Select(d => new MobileDeviceRow(null, d, installed.GetValueOrDefault(d.Serial)))).ToList();
        foreach (string gone in installed.Keys.Except(rows.Select(r => r.Key)).ToList()) installed.Remove(gone);
        for (int i = 0; i < rows.Count; i++)
        {
            if (!rows[i].IsReadable || installed.ContainsKey(rows[i].Key)) continue;
            var row = rows[i];
            string? version = await Task.Run(() => TryAsync(() => ReadVersionAsync(row, token)), token);
            installed[row.Key] = version;
            rows[i] = row with { Installed = version };
        }
        Show(rows);
    }

    /// <summary>Changes only what is different, so a button does not move while the user clicks on it.</summary>
    private void Show(List<MobileDeviceRow> rows)
    {
        for (int i = 0; i < rows.Count; i++)
        {
            if (i >= Devices.Count) Devices.Add(rows[i]);
            else if (Devices[i] != rows[i]) Devices[i] = rows[i];
        }
        while (Devices.Count > rows.Count) Devices.RemoveAt(Devices.Count - 1);
        HasNoDevice = Devices.Count == 0;
    }

    /// <summary>A device can be unplugged at any moment. The next look at the list shows what is right.</summary>
    private static async Task<T?> TryAsync<T>(Func<Task<T?>> read)
    {
        try { return await read().ConfigureAwait(false); }
        catch (Exception ex) when (ex is UserException or IOException or InvalidDataException or TimeoutException or System.Net.Sockets.SocketException)
        {
            // The list is read every two seconds, so the same problem is only noted once.
            if (lastProblem != ex.Message) AppLog.Error("The devices could not be read", ex);
            lastProblem = ex.Message;
            return default;
        }
    }

    private async Task<string?> ReadVersionAsync(MobileDeviceRow row, CancellationToken token)
    {
        if (row.Android is { } android) return await bridge!.FindAppAsync(android, token).ConfigureAwait(false);
        using var session = await DeviceSession.OpenAsync(row.Apple!.Connection, _ => { }, token).ConfigureAwait(false);
        return (await AppInstaller.FindAsync(session, Core.Mobile.Signing.AppSigner.BundleId, token).ConfigureAwait(false)).FirstOrDefault()?.Version;
    }

    private async Task FindNewestAsync(CancellationToken token)
    {
        try
        {
            var android = await Task.Run(() => MobilePackages.FindAsync(MobilePackages.Android, token), token);
            (NewestVersion, AndroidAddress) = (android?.Version.ToString(3), android?.File.Url);
        }
        catch (OperationCanceledException) { /* The user has left the page. */ }
        catch (Exception ex) when (ex is UserException or HttpRequestException or System.Text.Json.JsonException) { AppLog.Error("The newest version of the apps is not known", ex); }
    }

    // ----- Installing

    [RelayCommand]
    private async Task InstallAsync(MobileDeviceRow row)
    {
        ShowNextSteps([]);
        List<string> steps = [];
        await RunJobAsync(T($"Installing the app on {row.Name}"), async operation =>
        {
            string file = await GetFileAsync(row.Apple is null ? MobilePackages.Android : MobilePackages.Apple, operation.Part(0, 0.4)).ConfigureAwait(false);
            if (row.Android is { } android)
            {
                await bridge!.InstallAsync(android, file, operation.Part(0.4, 1)).ConfigureAwait(false);
                return new ToolResult(T($"The app is installed on {row.Name}.")) { Actions = [new ResultAction(T("Open the app"), () => _ = bridge.OpenAppAsync(android, CancellationToken.None))] };
            }
            try { steps = Describe(await new AppleInstallation(keys, this).RunAsync(row.Apple!, file, operation.Part(0.4, 1)).ConfigureAwait(false)); }
            // The user has closed a question.
            catch (OperationCanceledException) when (!operation.Token.IsCancellationRequested) { return new ToolResult(T("The app was not installed.")) { IsWarning = true }; }
            return new ToolResult(T($"The app is installed on {row.Name}."));
        });
        Step = null;
        ShowNextSteps(steps);
        installed.Remove(row.Key);
        appleDevices.Forget();
        NotifyAccount();
        // The user has left the page in the meantime.
        if (watching is null) await StopBridgeAsync();
    }

    /// <summary>The file for a system: the one that the user has chosen, or the newest version.</summary>
    private async Task<string> GetFileAsync(string system, Operation operation)
    {
        string extension = system == MobilePackages.Apple ? ".ipa" : ".apk";
        if (LocalFile is { } file)
            return FileNames.HasExtension(file, extension) ? file : throw new UserException(T($"{Path.GetFileName(file)} is not for this device. Choose a file with the ending {extension}."));
        operation.Begin(T("Looking for the newest version"));
        var package = await MobilePackages.FindAsync(system, operation.Token).ConfigureAwait(false) ?? throw new UserException(T("The newest release does not contain the app for this device yet."));
        return await MobilePackages.LoadAsync(package, operation).ConfigureAwait(false);
    }

    internal static List<string> Describe(InstallationResult result)
    {
        var steps = new List<string>();
        if (result.NeedsTrust) steps.Add(T("Open Settings > General > VPN & Device Management. Tap your Apple Account there and then \"Trust\". From iOS 18 on, the device restarts for this."));
        if (result.Device.System.Major >= 16 && result.Device.HasDeveloperMode != true) steps.Add(T("Open Settings > Privacy & Security > Developer Mode and turn it on. The device restarts and asks once more."));
        steps.Add(T($"Open PS Multi Tools. The app works until {result.ValidUntil:d}. Install it again here before that day, your settings stay."));
        return steps;
    }

    internal void ShowNextSteps(IReadOnlyList<string> steps)
    {
        NextSteps.Clear();
        foreach (string step in steps) NextSteps.Add(new NextStep(NextSteps.Count + 1, step));
        HasNextSteps = steps.Count > 0;
    }

    [RelayCommand]
    private async Task DownloadBridgeAsync()
    {
        if (!await AppHost.Dialogs.ConfirmAsync(T("Download adb"), T("The program comes from Google. With the download you accept the terms of the Android SDK. You find them on the page of the program."), T("Accept and download"))) return;
        await RunJobAsync(T("Downloading adb from Google"), async operation =>
        {
            bridge = await AndroidBridge.DownloadAsync(operation).ConfigureAwait(false);
            return new ToolResult(T("Android devices can be connected now."));
        });
    }

    [RelayCommand]
    private static void OpenBridgePage() => SystemOpen.Url(AndroidBridge.TermsUrl);

    [RelayCommand]
    private static void OpenAppleServicePage() => SystemOpen.Url(AppleDevicesPage);

    [RelayCommand]
    private void OpenAndroidAddress() => SystemOpen.Url(AndroidAddress!);

    [RelayCommand]
    private async Task ChooseFileAsync()
    {
        if (await AppHost.Files.OpenFileAsync(T("Choose the app file"), "mobile", new FileType(T("App for iPhone, iPad or Android"), "*.ipa", "*.apk")) is { } file) LocalFile = file;
    }

    [RelayCommand]
    private void UseNewest() => LocalFile = null;

    [RelayCommand]
    private async Task SignOutAsync()
    {
        const string Keep = "keep", Remove = "remove";
        string? choice = await AppHost.Dialogs.ShowAsync(new ChoiceDialog
        {
            Title = T("Sign out"), Text = T("The app on your devices needs the certificate in your Apple Account. Do you want to keep it? Without the certificate, the app does not start any more."), Width = 560,
            Choices = [new("", T("Cancel")), new(Remove, T("Remove the certificate"), IsDangerous: true), new(Keep, T("Keep it and sign out"), IsPrimary: true)],
        });
        if (choice == Keep) keys.SignOut();
        if (choice == Remove)
            await RunJobAsync(T("Removing the certificate from your account"), async operation =>
            {
                try { await new AppleInstallation(keys, this).RemoveAsync(operation).ConfigureAwait(false); }
                // The user has closed the sign-in.
                catch (OperationCanceledException) when (!operation.Token.IsCancellationRequested) { return null; }
                return new ToolResult(T("The certificate and the sign-in are removed."));
            });
        NotifyAccount();
    }

    private void NotifyAccount()
    {
        OnPropertyChanged(nameof(Account));
        OnPropertyChanged(nameof(IsSignedIn));
    }

    // ----- Questions during an installation

    public Task<AppleSession?> SignInAsync() => AppHost.Dialogs.ShowAsync(new AppleSignInDialog(keys.Identity) { Title = T("Sign in with your Apple Account"), Email = Account ?? "" });

    public async Task<DeveloperTeam?> ChooseTeamAsync(IReadOnlyList<DeveloperTeam> teams)
    {
        string? id = await AppHost.Dialogs.PickAsync(T("Choose a team"), T("Your account belongs to several teams. Which one signs the app?"), teams.Select(t => new DialogChoice(t.Id, t.IsFree ? ListOf([t.Name, T("free, the app works for seven days")]) : t.Name))).ConfigureAwait(false);
        return teams.FirstOrDefault(t => t.Id == id);
    }

    public async Task<DeveloperCertificate?> ChooseReplacedAsync(IReadOnlyList<DeveloperCertificate> certificates)
    {
        string? serial = await AppHost.Dialogs.PickAsync(T("Replace a certificate"),
            T("Apple allows only a few certificates for one account. Choose the one that a new certificate may replace. Apps that were installed with it stop working until they are installed again."),
            certificates.OrderBy(c => c.Computer != "PS Multi Tools").Select(c => new DialogChoice(c.Serial, c.Computer.Length > 0 ? ListOf([c.Computer, c.Name]) : c.Name))).ConfigureAwait(false);
        return certificates.FirstOrDefault(c => c.Serial == serial);
    }

    public void ShowStep(string? text) => Dispatcher.UIThread.Post(() => Step = text);
}
