using System.Security.Cryptography;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Downloads;
using PSMultiTools.Core.Updates;

namespace PSMultiTools.Core.Mobile;

/// <summary>The app for phones and tablets in the newest release.</summary>
public sealed record MobilePackage(Version Version, UpdatePackage File);

/// <summary>Finds and loads the files of the apps for iPhone, iPad and Android.</summary>
public static class MobilePackages
{
    /// <summary>Names of the packages in LatestBuild.json.</summary>
    public const string Apple = "ios", Android = "android";

    /// <summary>The newest version of one app, or null when the release does not contain it.</summary>
    public static async Task<MobilePackage?> FindAsync(string system, CancellationToken token)
    {
        var manifest = await UpdateService.ReadManifestAsync(token).ConfigureAwait(false);
        return manifest.Packages.TryGetValue(system, out var package) && Version.TryParse(manifest.Version, out var version) ? new MobilePackage(version, package) : null;
    }

    /// <summary>Loads the file and checks its SHA-256 value. A file from an earlier installation is used again.</summary>
    public static async Task<string> LoadAsync(MobilePackage package, Operation operation)
    {
        string folder = AppPaths.CacheFolder("Mobile"), extension = Path.GetExtension(new Uri(package.File.Url).AbsolutePath);
        string file = Path.Combine(folder, $"PS-Multi-Tools-{package.Version.ToString(3)}{extension}");
        if (await IsCompleteAsync(file, package.File, operation.Token).ConfigureAwait(false)) return file;
        var progress = new DirectProgress<TransferState>(s => { if (s.Total is { } total) operation.Report(s.Done, total, T("Downloading the app")); });
        await new FileDownload().DownloadAsync(new Uri(package.File.Url), file, package.File.Sha256, progress, operation.Token).ConfigureAwait(false);
        foreach (string old in Directory.GetFiles(folder, "PS-Multi-Tools-*" + extension)) if (old != file) File.Delete(old);
        return file;
    }

    private static async Task<bool> IsCompleteAsync(string file, UpdatePackage package, CancellationToken token)
    {
        if (!File.Exists(file) || ByteSize.OfFile(file) != package.Size) return false;
        await using var stream = File.OpenRead(file);
        return Convert.ToHexString(await SHA256.HashDataAsync(stream, token).ConfigureAwait(false)).Equals(package.Sha256, StringComparison.OrdinalIgnoreCase);
    }
}
