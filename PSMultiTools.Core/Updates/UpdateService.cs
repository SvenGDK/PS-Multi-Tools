using System.Diagnostics;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Security;
using System.Text.Json;
using System.Text.RegularExpressions;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Archives;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Downloads;
using PSMultiTools.Core.External;
using PSMultiTools.Core.Net;

namespace PSMultiTools.Core.Updates;

/// <summary>A newer version with the package for this computer.</summary>
public sealed record UpdateInfo(Version Version, string? Notes, UpdatePackage Package);

/// <summary>Finds, loads and installs new versions.</summary>
public static partial class UpdateService
{
    public const string FinishArgument = "--finish-update";

    /// <summary>The second half was started with administrator rights, which the program itself does not need.</summary>
    private const string AsAdministrator = "as-administrator";

    /// <summary>File next to the loaded version with the reason why it could not be installed.</summary>
    private const string FailureFile = "failure.txt";

    private static string ProgramName => OperatingSystem.IsWindows() ? "PSMultiTools.exe" : "PSMultiTools";

    /// <summary>Key of the package for this computer, for example win-x64.</summary>
    public static string PlatformKey
    {
        get
        {
            string system = OperatingSystem.IsWindows() ? "win" : OperatingSystem.IsMacOS() ? "osx" : "linux";
            return $"{system}-{RuntimeInformation.ProcessArchitecture.ToString().ToLowerInvariant()}";
        }
    }

    /// <summary>Returns the newer version, or null when this one is up to date.</summary>
    public static async Task<UpdateInfo?> CheckAsync(CancellationToken token)
    {
        var manifest = await ReadManifestAsync(token).ConfigureAwait(false);
        if (!Version.TryParse(manifest.Version, out var version) || version <= AppInfo.Version) return null;
        if (!manifest.Packages.TryGetValue(PlatformKey, out var package)) throw new UserException(T($"Version {manifest.Version} has no package for this computer ({PlatformKey}). See {AppInfo.ReleasesUrl}."));
        return new UpdateInfo(version, manifest.Notes, package);
    }

    /// <summary>Another address of the list, for tests.</summary>
    internal static string? ManifestForTest { get; set; }

    /// <summary>The list with the packages of the newest release.</summary>
    internal static async Task<UpdateManifest> ReadManifestAsync(CancellationToken token)
    {
        string text = await Http.GetTextAsync(ManifestForTest ?? AppInfo.RawUrl + "LatestBuild.json", token).ConfigureAwait(false) ?? throw new UserException(T("The version information is not available."));
        return JsonSerializer.Deserialize(text, UpdateJson.Default.UpdateManifest) ?? throw new UserException(T("The version information is damaged."));
    }

    /// <summary>Loads the package, checks its SHA-256 value and extracts it. Returns the folder with the new version.</summary>
    public static async Task<string> PrepareAsync(UpdateInfo update, Operation operation)
    {
        // Windows can ask for administrator rights later. On other systems the program would end and not come back.
        if (!OperatingSystem.IsWindows() && !CanWrite(AppPaths.Base))
            throw new UserException(OperatingSystem.IsMacOS() ? T($"You do not have permission to change the folder {AppPaths.Base}. Move PSMultiTools.app into the Applications folder, or download the new version from {AppInfo.ReleasesUrl}.")
            : T($"You do not have permission to change the folder {AppPaths.Base}. Move the program into your home folder, or download the new version from {AppInfo.ReleasesUrl}."));
        string folder = AppPaths.CacheFolder("Update");
        string archive = Path.Combine(folder, $"{update.Version.ToString(3)}-{PlatformKey}.zip");
        var progress = new DirectProgress<TransferState>(s => { if (s.Total is { } total) operation.Part(0, 0.8).Report(s.Done, total, T("Downloading the update")); });
        await new FileDownload().DownloadAsync(new Uri(update.Package.Url), archive, update.Package.Sha256, progress, operation.Token).ConfigureAwait(false);
        string target = Path.Combine(folder, update.Version.ToString(3));
        if (Directory.Exists(target)) Directory.Delete(target, recursive: true);
        ArchiveExtractor.Extract(archive, target, operation.Part(0.8, 1));
        File.Delete(archive);
        if (!File.Exists(Path.Combine(target, ProgramName))) throw new UserException(T("The update package is incomplete."));
        return target;
    }

    /// <summary>Starts the new version, which copies itself over this one after this process has ended.</summary>
    public static void RestartInto(string stagedFolder)
    {
        string program = Path.Combine(stagedFolder, ProgramName);
        ExternalTool.MakeExecutable(program);
        var start = new ProcessStartInfo(program) { UseShellExecute = OperatingSystem.IsWindows() };
        start.ArgumentList.Add(FinishArgument);
        start.ArgumentList.Add(AppPaths.Base);
        start.ArgumentList.Add(Environment.ProcessId.ToString(CultureInfo.InvariantCulture));
        if (OperatingSystem.IsWindows() && !CanWrite(AppPaths.Base))
        {
            start.Verb = "runas";
            start.ArgumentList.Add(AsAdministrator);
        }
        Process.Start(start)?.Dispose();
        Environment.Exit(0);
    }

    /// <summary>
    /// Second half of the update, running from the folder of the new version. The program always comes back: after a failure it is the old
    /// one, and <see cref="CleanUp"/> tells it the reason.
    /// </summary>
    /// <param name="arguments">Folder of the program, process of the old version, and from later versions maybe more.</param>
    public static int Finish(IReadOnlyList<string> arguments)
    {
        string targetFolder = arguments[0], program = Path.Combine(targetFolder, ProgramName);
        bool isDone = false;
        try
        {
            if (int.TryParse(arguments[1], NumberStyles.None, CultureInfo.InvariantCulture, out int id))
                using (var old = TryGetProcess(id)) old?.WaitForExit(TimeSpan.FromSeconds(60));
            UpdateFiles.Replace(AppContext.BaseDirectory, targetFolder);
            ExternalTool.MakeExecutable(program);
            if (OperatingSystem.IsMacOS())
            {
                // The next start would remove these files as well, but then they are missing in the signed bundle.
                ObsoleteFiles.RemoveOnce(targetFolder);
                RenewBundle(targetFolder);
            }
            isDone = true;
        }
        catch (Exception ex)
        {
            AppLog.Error($"The update could not be copied to {targetFolder}", ex);
            TryNoteFailure(UserException.Describe(ex));
        }
        try
        {
            // Explorer starts it with the usual rights of the user. With more rights no files could be dropped on its window.
            var start = arguments.Contains(AsAdministrator) && OperatingSystem.IsWindows()
                ? new ProcessStartInfo(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "explorer.exe"), [program])
                : new ProcessStartInfo(program) { UseShellExecute = OperatingSystem.IsWindows(), WorkingDirectory = targetFolder };
            Process.Start(start)?.Dispose();
        }
        catch (Exception ex) when (ex is IOException or System.ComponentModel.Win32Exception)
        {
            AppLog.Error($"{program} could not be started after the update", ex);
            return 1;
        }
        return isDone ? 0 : 1;
    }

    /// <summary>Deletes the loaded package and replaced files after an update. Called at every start.</summary>
    /// <returns>The reason why the last update could not be installed, otherwise null.</returns>
    public static string? CleanUp()
    {
        string folder = UpdateFolder;
        if (!Directory.Exists(folder) || AppPaths.Base.StartsWith(folder, StringComparison.OrdinalIgnoreCase)) return null;
        string? failure = null;
        try
        {
            string note = Path.Combine(folder, FailureFile);
            if (File.Exists(note))
            {
                failure = File.ReadAllText(note);
                File.Delete(note);
            }
            bool isClean = UpdateFiles.RemoveOld(AppPaths.Base);
            Directory.Delete(folder, recursive: true);
            // The empty folder lets the next start look for the remaining files again.
            if (!isClean) Folders.Create(folder);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { AppLog.Info($"The update files stay until the next start: {ex.Message}"); }
        return failure;
    }

    private static string UpdateFolder => Path.Combine(AppPaths.Cache, "Update");

    /// <summary>With administrator rights this process can belong to another user, so the place of the loaded version counts.</summary>
    private static void TryNoteFailure(string reason)
    {
        try { File.WriteAllText(Path.Combine(AppContext.BaseDirectory, "..", FailureFile), reason); }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { AppLog.Error("The reason of the failure could not be saved", ex); }
    }

    /// <summary>
    /// The program folder of macOS is part of a bundle, whose Info.plist has the version and the copyright, too. The signature of the bundle covers
    /// all files, so it is made again. The program also starts without it.
    /// </summary>
    private static void RenewBundle(string programFolder)
    {
        string contents = Path.GetFullPath(Path.Combine(programFolder, "..")), plist = Path.Combine(contents, "Info.plist");
        if (!File.Exists(plist)) return;
        OutputFile.WriteAllText(plist, RenewInfo(File.ReadAllText(plist)));
        try
        {
            var run = ExternalTool.At("/usr/bin/codesign").RunAsync(["--force", "--sign", "-", Path.GetDirectoryName(contents)!], Operation.None).GetAwaiter().GetResult();
            if (!run.Succeeded) AppLog.Info($"The bundle has no complete signature: {run.LastLine}");
        }
        catch (UserException ex) { AppLog.Info($"The bundle has no complete signature: {ex.Message}"); }
    }

    /// <summary>Writes version and copyright of this program into the text of an Info.plist.</summary>
    internal static string RenewInfo(string plist)
    {
        string text = BundleVersion().Replace(plist, m => m.Groups[1].Value + AppInfo.VersionText + m.Groups[2].Value);
        return AppInfo.Copyright is { } copyright ? BundleCopyright().Replace(text, m => m.Groups[1].Value + SecurityElement.Escape(copyright) + m.Groups[2].Value) : text;
    }

    [GeneratedRegex(@"(<key>CFBundle(?:Short)?Version(?:String)?</key>\s*<string>)[^<]*(</string>)")]
    private static partial Regex BundleVersion();

    [GeneratedRegex(@"(<key>NSHumanReadableCopyright</key>\s*<string>)[^<]*(</string>)")]
    private static partial Regex BundleCopyright();

    private static Process? TryGetProcess(int id)
    {
        try { return Process.GetProcessById(id); }
        catch (ArgumentException) { return null; }
    }

    private static bool CanWrite(string folder)
    {
        try
        {
            string probe = Path.Combine(folder, Guid.NewGuid().ToString("N"));
            File.WriteAllBytes(probe, []);
            File.Delete(probe);
            return true;
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { return false; }
    }
}
