using System.Text.Json;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Archives;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Downloads;

namespace PSMultiTools.Core.Ps5;

/// <summary>Loads payloads from the release page of their project on GitHub and keeps the newest version in the cache, so it also works without internet later.</summary>
public static class PayloadStore
{
    /// <summary>End of the name of a folder whose files are not complete yet.</summary>
    private const string Unfinished = ".new";

    /// <summary>The newest version of a file. Without internet, or when the project has moved, the version that was loaded last is used.</summary>
    /// <param name="repo">"owner/name" on GitHub.</param>
    /// <param name="asset">Name of the file in the release. * stands for any text. From an archive the payload inside is taken.</param>
    public static async Task<string> GetAsync(string repo, string asset, Operation operation)
    {
        ResolvedDownload? release = null;
        operation.Begin(T($"Looking for the newest version of {repo}"));
        try { release = await DownloadResolver.LatestReleaseAsync(repo, asset, operation.Token).ConfigureAwait(false); }
        catch (Exception ex) when (ex is HttpRequestException or JsonException or UserException || (ex is OperationCanceledException && !operation.Token.IsCancellationRequested))
        {
            operation.Log(T($"The newest version of {repo} could not be looked up. {UserException.Describe(ex)}"));
        }
        return await GetAsync(repo, asset, release, operation).ConfigureAwait(false);
    }

    /// <param name="release">What the project offers, or null when that is unknown.</param>
    internal static async Task<string> GetAsync(string repo, string asset, ResolvedDownload? release, Operation operation)
    {
        string folder = AppPaths.CacheFolder("Payloads", repo.Replace('/', ' '));
        if (release?.FileName is not { } name)
        {
            var newest = new DirectoryInfo(folder).EnumerateDirectories().Where(d => !d.Name.EndsWith(Unfinished, StringComparison.Ordinal)).OrderByDescending(d => d.LastWriteTimeUtc);
            var known = newest.Select(d => (Version: d.Name, File: FindPayload(d.FullName, asset))).FirstOrDefault(d => d.File is not null);
            if (known.File is null) throw new UserException(T($"{asset} could not be downloaded from {repo} on GitHub. Check the internet connection."));
            operation.Log(T($"Version {known.Version} from an earlier download is used."));
            return known.File;
        }

        string target = Path.Combine(folder, FileNames.Clean(release.Version, "newest"));
        if (FindPayload(target, asset) is { } complete) return complete;
        operation.Log(T($"Downloading {name} {release.Version} from {repo}"));
        // An interrupted download stays in this folder and is continued the next time.
        string work = target + Unfinished, file = Path.Combine(work, FileNames.Clean(name));
        Folders.Create(work);
        await LoadAsync(new Uri(release.Url), file, release.Sha256, name, operation).ConfigureAwait(false);
        if (ArchiveExtractor.IsArchive(file))
        {
            operation.Begin(T($"Unpacking {name}"));
            ArchiveExtractor.Extract(file, work, operation, IsWanted);
            File.Delete(file);
        }
        if (FindPayload(work, asset) is null) throw new UserException(T($"{name} contains no payload."));
        if (Directory.Exists(target)) Directory.Delete(target, recursive: true);
        Directory.Move(work, target);
        DeleteOthers(folder, target);
        return FindPayload(target, asset)!;
    }

    /// <summary>Loads one file and shows its progress on the page of the job.</summary>
    public static Task LoadAsync(Uri address, string target, string? sha256, string name, Operation operation) => new FileDownload().DownloadAsync(address, target, sha256, new Reporter(state =>
    {
        if (state.Total is > 0 and var total) operation.Report(state.Done, total, T($"Downloading {name}, {ByteSize.Format(state.Done)} of {ByteSize.Format(total)}"));
        else operation.Begin(T($"Downloading {name}, {ByteSize.Format(state.Done)}"));
    }), operation.Token);

    private static bool IsWanted(string name) => PayloadFiles.IsPayload(name) || FileNames.HasExtension(name, ".dat");

    /// <summary>The file whose name fits best to the wanted one. Null when the folder has none.</summary>
    private static string? FindPayload(string folder, string asset)
    {
        if (!Directory.Exists(folder)) return null;
        string[] words = Path.GetFileNameWithoutExtension(asset).Split([' ', '-', '_', '.', '*'], StringSplitOptions.RemoveEmptyEntries);
        return FolderTree.Paths(folder).Where(IsWanted)
            .OrderByDescending(f => words.Count(w => Path.GetFileName(f).Contains(w, StringComparison.OrdinalIgnoreCase)))
            .ThenBy(f => f.Length).ThenBy(f => f, StringComparer.OrdinalIgnoreCase).FirstOrDefault();
    }

    /// <summary>Older versions are not needed any more. Some have more than 300 MB.</summary>
    private static void DeleteOthers(string folder, string keep)
    {
        foreach (string other in Directory.EnumerateDirectories(folder).Where(d => d != keep))
        {
            try { Directory.Delete(other, recursive: true); }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { AppLog.Error($"{other} could not be deleted", ex); }
        }
    }

    /// <summary>Reports on the thread of the download, so a cancelled job ends there and not on a thread of its own.</summary>
    private sealed class Reporter(Action<TransferState> report) : IProgress<TransferState>
    {
        public void Report(TransferState value) => report(value);
    }
}
