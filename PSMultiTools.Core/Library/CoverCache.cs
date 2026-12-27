using System.Security.Cryptography;
using System.Text;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Net;

namespace PSMultiTools.Core.Library;

/// <summary>Loads cover pictures from the internet once and keeps them in the cache folder.</summary>
public static class CoverCache
{
    private static readonly SemaphoreSlim Slots = new(6);
    private static readonly TimeSpan RetryMissing = TimeSpan.FromDays(14);

    /// <summary>The first picture that exists, or null. Addresses that gave nothing are not asked again for two weeks.</summary>
    public static async Task<byte[]?> GetAsync(IEnumerable<string> urls, CancellationToken token)
    {
        foreach (string url in urls)
        {
            string file = Path.Combine(AppPaths.CacheFolder("Covers"), Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(url)))[..32]);
            var info = new FileInfo(file);
            if (info.Exists && info.Size > 0) return await File.ReadAllBytesAsync(file, token).ConfigureAwait(false);
            if (info.Exists && DateTime.UtcNow - info.LastWriteTimeUtc < RetryMissing) continue;

            await Slots.WaitAsync(token).ConfigureAwait(false);
            try
            {
                byte[]? data = await Http.GetBytesAsync(url, token, 16 << 20).ConfigureAwait(false);
                OutputFile.WriteAllBytes(file, data ?? []);
                if (data is { Length: > 0 }) return data;
            }
            catch (Exception ex) when (ex is HttpRequestException or IOException or UserException || (ex is OperationCanceledException && !token.IsCancellationRequested))
            {
                AppLog.Info($"No cover from {url}: {ex.Message}");
            }
            finally { Slots.Release(); }
        }
        return null;
    }
}
