using System.Collections.Concurrent;
using System.Text.Json;
using System.Text.RegularExpressions;
using System.Xml.Linq;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Net;

namespace PSMultiTools.Core.Downloads;

/// <summary>The real address of a list entry at the time of the download.</summary>
public sealed record ResolvedDownload(string Url, string Version, string? FileName = null, string? Sha256 = null);

/// <summary>Finds the address of an entry: the newest release on GitHub, the newest firmware from Sony or the fixed address.</summary>
public static partial class DownloadResolver
{
    private static readonly ConcurrentDictionary<string, ResolvedDownload> Known = new();

    /// <param name="mirror">Address of the own download server, or null.</param>
    public static async Task<ResolvedDownload> ResolveAsync(DownloadEntry entry, string? mirror, CancellationToken token)
    {
        if (entry.IsMirror)
        {
            if (mirror is null) throw new UserException(T("This build has no address for the download server. Enter it in the settings under Downloads."));
            return new ResolvedDownload(mirror.TrimEnd('/') + entry.Url["mirror:".Length..], entry.Version, entry.FileName);
        }
        if (entry.IsFirmwareFeed) return await FirmwareAsync(entry.Url, token).ConfigureAwait(false);
        if (entry is { Repo: { } repo, Asset: { } asset })
        {
            try
            {
                // The list shows the newest version of each project, also when it is a test version.
                var latest = await LatestReleaseAsync(repo, asset, token, prefersFinished: false).ConfigureAwait(false);
                return latest is null ? Fixed(entry) : latest with { FileName = entry.FileName ?? latest.FileName };
            }
            catch (Exception ex) when (ex is HttpRequestException or JsonException or UserException or OperationCanceledException && !token.IsCancellationRequested)
            {
                // GitHub allows only a limited number of requests, and projects move. The address in the list still works then.
                AppLog.Info($"The newest release of {repo} could not be looked up: {ex.Message}");
            }
        }
        return Fixed(entry);
    }

    private static ResolvedDownload Fixed(DownloadEntry entry) => new(entry.Url, entry.Version, entry.FileName);

    /// <summary>The newest release that contains a matching file. Null when no release has one.</summary>
    /// <param name="assetPattern">Name of the file. * stands for any text, ? for one character.</param>
    /// <param name="prefersFinished">Takes a test version only from projects that have no finished one.</param>
    public static async Task<ResolvedDownload?> LatestReleaseAsync(string repo, string assetPattern, CancellationToken token, bool prefersFinished = true)
    {
        string key = $"{repo}|{assetPattern}|{prefersFinished}";
        if (Known.TryGetValue(key, out var known)) return known;
        using var json = await Http.GetJsonAsync($"https://api.github.com/repos/{repo}/releases?per_page=8", token).ConfigureAwait(false);
        return Choose(json.RootElement, assetPattern, prefersFinished) is { } found ? Known[key] = found : null;
    }

    /// <param name="releases">The answer of GitHub, which has the newest release first.</param>
    internal static ResolvedDownload? Choose(JsonElement releases, string assetPattern, bool prefersFinished)
    {
        string expression = Regex.Escape(assetPattern).Replace("\\*", ".*", StringComparison.Ordinal).Replace("\\?", ".", StringComparison.Ordinal);
        var pattern = new Regex($"^{expression}$", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);
        foreach (var release in releases.EnumerateArray().OrderBy(r => prefersFinished && r.TryGetProperty("prerelease", out var test) && test.GetBoolean()))
            foreach (var asset in release.GetProperty("assets").EnumerateArray())
            {
                string name = asset.GetProperty("name").GetString()!;
                if (!pattern.IsMatch(name)) continue;
                string? digest = asset.TryGetProperty("digest", out var d) && d.GetString() is { } text && text.StartsWith("sha256:", StringComparison.Ordinal) ? text[7..] : null;
                string version = VersionOf(release.GetProperty("tag_name").GetString()!, asset.GetProperty("updated_at").GetString()!);
                return new ResolvedDownload(asset.GetProperty("browser_download_url").GetString()!, version, name, digest);
            }
        return null;
    }

    /// <summary>Reads the update lists that the consoles use themselves.</summary>
    private static async Task<ResolvedDownload> FirmwareAsync(string address, CancellationToken token)
    {
        string[] parts = address.Split(':');
        string console = parts[1], type = parts.Length > 2 ? parts[2] : "system";
        switch (console)
        {
            case "ps3":
            {
                string list = await ReadAsync("http://fus01.ps3.update.playstation.net/update/ps3/list/us/ps3-updatelist.txt", token).ConfigureAwait(false);
                var match = Ps3Update().Matches(list).LastOrDefault() ?? throw new UserException(T("The update list of the PS3 has an unknown format."));
                string version = match.Groups["v"].Value.TrimEnd('0');
                return new ResolvedDownload(match.Groups["u"].Value, version, $"PS3UPDAT {version}.PUP");
            }
            case "psvita":
            {
                var list = XDocument.Parse(await ReadAsync("http://fus01.psp2.update.playstation.net/update/psp2/list/us/psp2-updatelist.xml", token).ConfigureAwait(false));
                var version = list.Descendants("version").First();
                string label = (string)version.Attribute("label")!;
                return new ResolvedDownload(version.Descendants("image").First().Value.Trim(), label, $"PSP2UPDAT {label}.PUP");
            }
            default:
            {
                string source = console == "ps4" ? "http://fus01.ps4.update.playstation.net/update/ps4/list/us/ps4-updatelist.xml"
                    : "http://fus01.ps5.update.playstation.net/update/ps5/official/tJMRE80IbXnE9YuG0jzTXgKEjIMoabr6/list/us/updatelist.xml";
                var list = XDocument.Parse((await ReadAsync(source, token).ConfigureAwait(false)).TrimStart());
                var recovery = list.Descendants("recovery_pup").FirstOrDefault(e => (string?)e.Attribute("type") == "default");
                var system = list.Descendants("system_pup").FirstOrDefault(e => e.Parent?.Name != "recovery_pup");
                string name = console == "ps4" ? "PS4UPDATE" : "PS5UPDATE";
                if (type == "recovery" && recovery is null && console == "ps5")
                {
                    // The list of the PS5 does not always have the file for a reinstallation. Sony links it on its support page.
                    var link = Ps5Recovery().Match(await ReadAsync("https://www.playstation.com/en-us/support/hardware/ps5/system-software/", token).ConfigureAwait(false));
                    string newest = ShortLabel((string?)system?.Attribute("label"));
                    if (link.Success) return new ResolvedDownload(link.Value, newest, $"{name} {newest} {type}.PUP".Replace("  ", " ", StringComparison.Ordinal));
                }
                var chosen = (type == "recovery" ? recovery : system) ?? throw new UserException(T("The update list has an unknown format."));
                string label = ShortLabel((string?)(type == "recovery" ? chosen.Element("system_pup") : chosen)?.Attribute("label"));
                return new ResolvedDownload(chosen.Descendants("image").First().Value.Trim(), label, $"{name} {label} {type}.PUP");
            }
        }
    }

    private static async Task<string> ReadAsync(string url, CancellationToken token) => await Http.GetTextAsync(url, token).ConfigureAwait(false) ?? throw new UserException(T("Sony's update list is not available."));

    /// <summary>"26.08-14.42.00.01-00.00.00.0.1" becomes "26.08-14.42.00", as the PS5 shows it.</summary>
    internal static string ShortLabel(string? label) => label is null ? "" : Ps5Label().Match(label) is { Success: true } match ? match.Value : label;

    [GeneratedRegex(@"^\d+\.\d+-\d+\.\d+\.\d+")]
    private static partial Regex Ps5Label();

    [GeneratedRegex(@"https://[^""'\s<>]+/rec_[0-9a-f]+/PS5UPDATE\.PUP")]
    internal static partial Regex Ps5Recovery();

    /// <summary>"v1.2" becomes "1.2". Tags without a number, such as "latest", are replaced by the date of the file.</summary>
    internal static string VersionOf(string tag, string date) => !tag.Any(char.IsAsciiDigit) ? date[..Math.Min(10, date.Length)] : LeadingV().Replace(tag, "");

    [GeneratedRegex(@"^[vV]\.?(?=\d)")]
    private static partial Regex LeadingV();

    [GeneratedRegex(@"SystemSoftwareVersion=(?<v>[\d.]+);CDN=(?<u>http\S+?PS3UPDAT\.PUP)")]
    private static partial Regex Ps3Update();
}
