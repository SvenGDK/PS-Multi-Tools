using System.Runtime.InteropServices;
using System.Text.RegularExpressions;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Archives;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Downloads;
using PSMultiTools.Core.External;
using PSMultiTools.Core.Net;

namespace PSMultiTools.Core.Mobile;

/// <summary>What a computer may do with an Android device.</summary>
public enum AndroidState
{
    /// <summary>The app can be installed.</summary>
    Ready,

    /// <summary>The user has to allow this computer on the device.</summary>
    NotAllowed,

    /// <summary>The system does not let this user open the USB device.</summary>
    NoPermission,

    /// <summary>The device does not answer.</summary>
    Offline,
}

/// <summary>An Android phone or tablet with USB debugging.</summary>
/// <param name="Serial">Identifier for adb.</param>
/// <param name="Name">Name from the settings of the device. The serial number until the device has allowed this computer.</param>
/// <param name="System">Version of Android, or empty.</param>
public sealed record AndroidDevice(string Serial, string Name, string System, AndroidState State);

/// <summary>Installs the app on Android devices with adb, the official program of Google.</summary>
public sealed partial class AndroidBridge
{
    /// <summary>The app of PS Multi Tools.</summary>
    public const string PackageName = "com.psmultitools";

    /// <summary>The terms for the program.</summary>
    public const string TermsUrl = "https://developer.android.com/studio/releases/platform-tools";

    private const string Address = "https://dl.google.com/android/repository/platform-tools_r37.0.3-";
    private const int ServerPort = 5037;
    private readonly ExternalTool adb;

    /// <summary>Names and versions of the connected devices. They do not change, so every device is asked once.</summary>
    private readonly Dictionary<string, (string Name, string System)> known = [];
    private bool hasStartedServer;

    private AndroidBridge(ExternalTool adb) => this.adb = adb;

    /// <summary>Google offers the program for these systems.</summary>
    private static (string Name, string Sha256, long Size)? Package => RuntimeInformation.OSArchitecture is not (Architecture.X64 or Architecture.Arm64) ? null
        : OperatingSystem.IsWindows() ? ("win.zip", "89d108360a3bf2924d3bea837239edaccc22fd6ff5befd3787c4348a9fe4f09d", 8_188_601)
        : OperatingSystem.IsMacOS() ? ("darwin.zip", "df21339b9371fef9b19264404338dc686f59a88a1dce634b963da344909001d6", 16_597_626)
        : OperatingSystem.IsLinux() && !FreeBsd.IsHost && RuntimeInformation.OSArchitecture == Architecture.X64 ? ("linux.zip", "214548146cadb2ca3508143d8a1d4be4c59de5bb837253e3ede89ed74cf450d1", 9_571_024) : null;

    /// <summary>True when the program can be loaded from Google for this system. Elsewhere it is a package of the system.</summary>
    public static bool CanDownload => Package is not null;

    /// <summary>Size of the download in bytes.</summary>
    public static long DownloadSize => Package?.Size ?? 0;

    private static string OwnFolder => Path.Combine(AppPaths.Cache, "adb");

    private static string FileName => OperatingSystem.IsWindows() ? "adb.exe" : "adb";

    /// <summary>The program from an installation of the user or an earlier download. Null when there is none.</summary>
    public static AndroidBridge? Find()
    {
        if (ExternalTool.OnSystem("adb") is { } installed) return new AndroidBridge(installed);
        string home = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        string?[] sdks =
        [
            Environment.GetEnvironmentVariable("ANDROID_HOME"), Environment.GetEnvironmentVariable("ANDROID_SDK_ROOT"),
            OperatingSystem.IsWindows() ? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Android", "Sdk")
                : OperatingSystem.IsMacOS() ? Path.Combine(home, "Library", "Android", "sdk") : Path.Combine(home, "Android", "Sdk"),
            OwnFolder,
        ];
        return sdks.OfType<string>().Where(f => f.Length > 0).Select(f => Path.Combine(f, "platform-tools", FileName)).FirstOrDefault(File.Exists) is { } file ? new AndroidBridge(ExternalTool.At(file)) : null;
    }

    /// <summary>Loads the program from Google. The user has to accept the terms before.</summary>
    public static async Task<AndroidBridge> DownloadAsync(Operation operation)
    {
        var (name, sha256, _) = Package ?? throw new UserException(T("Google does not offer adb for this system. Install the package adb or android-tools of your system."));
        string archive = Path.Combine(AppPaths.CacheFolder("Mobile"), name);
        var progress = new DirectProgress<TransferState>(s => { if (s.Total is { } total) operation.Part(0, 0.9).Report(s.Done, total, T("Downloading adb from Google")); });
        await new FileDownload().DownloadAsync(new Uri(Address + name), archive, sha256, progress, operation.Token).ConfigureAwait(false);
        await Task.Run(() => ArchiveExtractor.Extract(archive, OwnFolder, operation.Part(0.9, 1)), operation.Token).ConfigureAwait(false);
        File.Delete(archive);
        return Find() ?? throw new UserException(T("The download from Google is incomplete."));
    }

    private Task<ToolRun> RunAsync(IEnumerable<string> arguments, CancellationToken token, bool logOutput = false, Operation? operation = null)
    {
        if (!TcpTable.IsListening(ServerPort)) hasStartedServer = true;
        return adb.RunAsync(arguments, operation ?? new Operation(token: token), new ToolRunOptions { LogOutput = logOutput });
    }

    /// <summary>All devices that are connected now.</summary>
    public async Task<IReadOnlyList<AndroidDevice>> ListAsync(CancellationToken token)
    {
        var run = await RunAsync(["devices"], token).ConfigureAwait(false);
        if (!run.Succeeded) throw new UserException(Sentences(T("adb cannot start."), run.LastLine));
        var result = new List<AndroidDevice>();
        foreach (Match line in DeviceLine().Matches(run.Output))
        {
            string serial = line.Groups[1].Value, status = line.Groups[2].Value.Trim();
            var state = status switch
            {
                "device" => AndroidState.Ready,
                "unauthorized" or "authorizing" => AndroidState.NotAllowed,
                _ when status.StartsWith("no permissions", StringComparison.Ordinal) => AndroidState.NoPermission,
                _ => AndroidState.Offline,
            };
            if (state == AndroidState.Ready && !known.ContainsKey(serial)) known[serial] = await DescribeAsync(serial, token).ConfigureAwait(false);
            var (name, system) = known.GetValueOrDefault(serial, (serial, ""));
            result.Add(new AndroidDevice(serial, name, system, state));
        }
        foreach (string gone in known.Keys.Except(result.Select(d => d.Serial)).ToList()) known.Remove(gone);
        return result;
    }

    [GeneratedRegex(@"^(\S+)\t([^\r\n]+)", RegexOptions.Multiline)]
    private static partial Regex DeviceLine();

    private async Task<(string Name, string System)> DescribeAsync(string serial, CancellationToken token)
    {
        var run = await RunAsync(["-s", serial, "shell", "getprop"], token).ConfigureAwait(false);
        var values = PropertyLine().Matches(run.Output).DistinctBy(m => m.Groups[1].Value).ToDictionary(m => m.Groups[1].Value, m => m.Groups[2].Value);
        // The name from the settings of the device. The user knows it better than the number of the model.
        string name = (await RunAsync(["-s", serial, "shell", "settings", "get", "global", "device_name"], token).ConfigureAwait(false)).Output.Trim();
        if (name is "" or "null" || name.Contains('\n', StringComparison.Ordinal))
        {
            string maker = values.GetValueOrDefault("ro.product.manufacturer", ""), model = values.GetValueOrDefault("ro.product.model", serial);
            if (maker.Length > 0) maker = char.ToUpperInvariant(maker[0]) + maker[1..];
            name = model.StartsWith(maker, StringComparison.OrdinalIgnoreCase) ? model : $"{maker} {model}";
        }
        return (name, values.GetValueOrDefault("ro.build.version.release", ""));
    }

    [GeneratedRegex(@"^\[([^\]]+)\]: \[([^\]]*)\]", RegexOptions.Multiline)]
    private static partial Regex PropertyLine();

    /// <summary>The version of the app on the device, or null when it is not installed.</summary>
    public async Task<string?> FindAppAsync(AndroidDevice device, CancellationToken token)
    {
        var run = await RunAsync(["-s", device.Serial, "shell", "dumpsys", "package", PackageName], token).ConfigureAwait(false);
        return VersionLine().Match(run.Output) is { Success: true } match ? match.Groups[1].Value : null;
    }

    [GeneratedRegex(@"versionName=(\S+)")]
    private static partial Regex VersionLine();

    /// <summary>Installs the app. An older version is replaced and keeps its data.</summary>
    public async Task InstallAsync(AndroidDevice device, string file, Operation operation)
    {
        operation.Begin(T("Installing the app"));
        var run = await RunAsync(["-s", device.Serial, "install", "-r", file], operation.Token, logOutput: true, operation).ConfigureAwait(false);
        if (run.Succeeded && run.Output.Contains("Success", StringComparison.Ordinal)) return;
        throw new UserException(Describe(run));
    }

    private static string Describe(ToolRun run)
    {
        string text = run.Output + run.Errors, code = FailureCode().Match(text) is { Success: true } match ? match.Value : "";
        return code switch
        {
            "INSTALL_FAILED_UPDATE_INCOMPATIBLE" => T("The app on the device comes from another source. Delete it on the device first. Its settings are lost then."),
            "INSTALL_FAILED_VERSION_DOWNGRADE" => T("The device has a newer version of the app already."),
            "INSTALL_FAILED_INSUFFICIENT_STORAGE" => T("The device does not have enough free space."),
            "INSTALL_FAILED_OLDER_SDK" => T("The app needs Android 8 or newer."),
            "INSTALL_FAILED_USER_RESTRICTED" or "INSTALL_FAILED_ABORTED" => T("The device has not allowed the installation. Confirm it on the device. Some manufacturers have the switch \"Install via USB\" in the developer options."),
            _ => Sentences(T("The device could not install the app."), run.LastLine),
        };
    }

    [GeneratedRegex(@"INSTALL_[A-Z_]+")]
    private static partial Regex FailureCode();

    /// <summary>Opens the app on the device.</summary>
    public async Task OpenAppAsync(AndroidDevice device, CancellationToken token)
        => await RunAsync(["-s", device.Serial, "shell", "monkey", "-p", PackageName, "-c", "android.intent.category.LAUNCHER", "1"], token).ConfigureAwait(false);

    /// <summary>Ends the server that adb leaves in the background, unless another program has started it.</summary>
    public async Task StopAsync()
    {
        if (!hasStartedServer) return;
        hasStartedServer = false;
        await RunAsync(["kill-server"], CancellationToken.None).ConfigureAwait(false);
    }
}
