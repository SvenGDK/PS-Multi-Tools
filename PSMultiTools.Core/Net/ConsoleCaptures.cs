using System.Globalization;
using System.Text;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Formats;
using PSMultiTools.Core.Imaging;
using PSMultiTools.Core.Packages;

namespace PSMultiTools.Core.Net;

/// <summary>A screenshot or video on a PS4 or PS5.</summary>
/// <param name="Path">Path on the console.</param>
/// <param name="TitleId">ID of the game, "" when the path has none.</param>
/// <param name="Taken">Date and time in the time zone of the console.</param>
public sealed record Capture(string Path, long Size, string TitleId, DateTime Taken, bool IsVideo)
{
    public string Name => RemotePath.NameOf(Path);

    /// <summary>True for the HDR screenshots of the PS5. They are JPEG XR files, which most programs cannot open.</summary>
    public bool IsHdr => FileNames.HasExtension(Path, ".jxr");
}

/// <summary>What a copy has done.</summary>
/// <param name="Files">The new files.</param>
/// <param name="Existing">Number of captures that were in the folder already.</param>
public sealed record CaptureCopy(IReadOnlyList<string> Files, int Existing, IReadOnlyList<FtpFailure> Failures);

/// <summary>
/// The screenshots and videos that a PS4 or PS5 keeps in /user/av_contents: photo/NPXS40087/PPSA01234/0ff/20260131_201500_00526534.jxr.
/// The folder "thumbnails" next to them has a small picture of each.
/// </summary>
public static class ConsoleCaptures
{
    private const string Root = "/user/av_contents";
    private const int MaxPreview = 8 << 20, MaxPicture = 256 << 20;
    private static readonly (string Folder, bool IsVideo, string[] Extensions)[] Kinds =
    [
        ("photo", false, [".jpg", ".jpeg", ".png", ".jxr", ".avif"]),
        ("video", true, [".mp4", ".webm", ".m4v", ".mov"]),
    ];

    /// <summary>All screenshots and videos, the newest first.</summary>
    public static async Task<IReadOnlyList<Capture>> ListAsync(ConsoleFtp ftp, Operation operation)
    {
        var found = new List<Capture>();
        operation.Begin(T("Looking for screenshots and videos"));
        foreach (var (folder, isVideo, extensions) in Kinds)
        {
            string root = $"{Root}/{folder}";
            if (!await ftp.ExistsAsync(root, operation.Token).ConfigureAwait(false)) continue;
            foreach (var entry in await ftp.ListTreeAsync(root, operation).ConfigureAwait(false))
                if (!entry.IsFolder && FileNames.HasExtension(entry.Name, extensions)) found.Add(new Capture(entry.Path, entry.Size, TitleIdOf(entry.Path), TimeOf(entry), isVideo));
        }
        return [.. found.OrderByDescending(c => c.Taken).ThenByDescending(c => c.Name, StringComparer.Ordinal)];
    }

    /// <summary>The names of games from the data that the console keeps for its home screen. IDs without a name are left out.</summary>
    public static async Task<IReadOnlyDictionary<string, string>> NamesAsync(ConsoleFtp ftp, IEnumerable<string> titleIds, Operation operation)
    {
        var names = new Dictionary<string, string>();
        foreach (string id in titleIds.Where(i => i.Length > 0).Distinct())
        {
            operation.ThrowIfCancelled();
            string folder = $"/user/appmeta/{id}";
            try
            {
                string name = await ftp.ReadAsync($"{folder}/param.json", operation.Token).ConfigureAwait(false) is { } json ? Ps5ParamInfo.Parse(Encoding.UTF8.GetString(json)).Title
                    : await ftp.ReadAsync($"{folder}/param.sfo", operation.Token).ConfigureAwait(false) is { } sfo ? SfoFile.TryParse(sfo)?.Text("TITLE") ?? "" : "";
                if (name.Length > 0) names[id] = name.ReplaceLineEndings(" ");
            }
            // The page shows the ID instead of the name.
            catch (UserException ex) { operation.Log(ex.Message); }
        }
        return names;
    }

    /// <summary>A small picture of a capture as the console has it, or null when there is none.</summary>
    public static async Task<byte[]?> PreviewAsync(ConsoleFtp ftp, Capture capture, CancellationToken token)
    {
        if (await ftp.ReadAsync(PreviewPathOf(capture), token, MaxPreview).ConfigureAwait(false) is { Length: > 0 } preview) return preview;
        // A normal picture is small enough to stand in for its preview.
        return capture is { IsVideo: false, IsHdr: false, Size: <= MaxPreview } ? await ftp.ReadAsync(capture.Path, token, MaxPreview).ConfigureAwait(false) : null;
    }

    /// <summary>
    /// Copies captures to this computer, with one folder for each game. Files that exist already stay as they are, so a second copy only brings the new ones.
    /// Only an incomplete copy is replaced. All files are tried, the result names those that failed.
    /// </summary>
    /// <param name="folderOf">Name of the folder for a capture.</param>
    /// <param name="convertsHdr">Saves HDR screenshots as normal JPG files.</param>
    public static async Task<CaptureCopy> CopyAsync(ConsoleFtp ftp, IReadOnlyList<Capture> captures, Func<Capture, string> folderOf, string target, bool convertsHdr, Operation operation)
    {
        long total = Math.Max(1, captures.Sum(c => c.Size)), done = 0;
        int existing = 0;
        var files = new List<string>();
        var failures = new List<FtpFailure>();
        for (int i = 0; i < captures.Count; i++)
        {
            operation.ThrowIfCancelled();
            var capture = captures[i];
            var part = operation.Part((double)done / total, (double)(done + capture.Size) / total);
            part.Report(0, 1, T($"{capture.Name} ({i + 1} of {captures.Count})"));
            bool converts = convertsHdr && capture.IsHdr;
            string folder = Path.Combine(target, FileNames.Clean(folderOf(capture)));
            string file = Path.Combine(folder, FileNames.Clean(converts ? Path.ChangeExtension(capture.Name, ".jpg") : capture.Name));
            done += capture.Size;
            if (File.Exists(file) && (converts || !IsIncomplete(file, capture))) { existing++; continue; }
            Folders.Create(folder);
            try
            {
                if (converts) await ConvertAsync(ftp, capture, file, part).ConfigureAwait(false);
                else await ftp.DownloadFileAsync(capture.Path, file, part).ConfigureAwait(false);
                File.SetLastWriteTime(file, capture.Taken);
                files.Add(file);
            }
            catch (UserException ex)
            {
                if (!await ftp.IsAliveAsync(operation.Token).ConfigureAwait(false)) throw;
                failures.Add(new FtpFailure(capture.Path, ex.Message));
                operation.Log(Titled(capture.Path, ex.Message));
            }
        }
        operation.Report(1, 1);
        return new CaptureCopy(files, existing, failures);
    }

    /// <summary>True for a copy of a video that the console was still recording. A file that the user has changed has another time.</summary>
    private static bool IsIncomplete(string file, Capture capture) => new FileInfo(file).Length < capture.Size && (File.GetLastWriteTime(file) - capture.Taken).Duration() < TimeSpan.FromSeconds(3);

    private static async Task ConvertAsync(ConsoleFtp ftp, Capture capture, string file, Operation operation)
    {
        byte[] picture = await ftp.ReadAsync(capture.Path, operation.Token, MaxPicture).ConfigureAwait(false) ?? throw new UserException(T($"{capture.Path} does not exist on the console."));
        operation.Report(8, 10);
        OutputFile.WriteAllBytes(file, Pictures.ToJpg(picture));
    }

    /// <summary>The console names a preview after its capture: "X.jpg" has "X.jpg.jpeg", all others have "X.jxr.jxr" or "X.webm.jxr".</summary>
    internal static string PreviewPathOf(Capture capture)
        => capture.Path.Replace(Root + "/", Root + "/thumbnails/", StringComparison.Ordinal) + (!capture.IsVideo && FileNames.HasExtension(capture.Path, ".jpg", ".jpeg", ".png") ? ".jpeg" : ".jxr");

    /// <summary>The folder that is named like a game. IDs with NPXS belong to the system: the app that has taken the picture, or the menu that it shows.</summary>
    internal static string TitleIdOf(string path) => path.Split('/').LastOrDefault(IsGame) ?? "";

    private static bool IsGame(string text)
        => text.Length == 9 && text.AsSpan(0, 4).IndexOfAnyExceptInRange('A', 'Z') < 0 && text.AsSpan(4).IndexOfAnyExceptInRange('0', '9') < 0 && !text.StartsWith("NPXS", StringComparison.Ordinal);

    /// <summary>The name starts with date and time: "20260131_201500_00526534". Otherwise the time of the file counts.</summary>
    private static DateTime TimeOf(FtpEntry entry)
        => entry.Name.Length >= 15 && DateTime.TryParseExact(entry.Name.AsSpan(0, 15), "yyyyMMdd_HHmmss", CultureInfo.InvariantCulture, DateTimeStyles.None, out var time) ? time : entry.Modified;
}
