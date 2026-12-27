using PSMultiTools.Core.Common;
using PSMultiTools.Core.Imaging;
using PSMultiTools.Core.Net;

namespace PSMultiTools.Core.Payloads;

/// <summary>
/// Brings back the icons of installed apps after the payload "App titles" has written on them. The console keeps every icon
/// twice: icon0.png is the one the payload changes, icon0.dds still has the original picture.
/// </summary>
public static class AppIcons
{
    private const string Folder = "/user/appmeta";

    /// <summary>The original icons (icon0.dds) of all installed apps.</summary>
    public static async Task<IReadOnlyList<FtpEntry>> FindAsync(ConsoleFtp console, Operation operation)
        => [.. (await console.ListTreeAsync(Folder, operation).ConfigureAwait(false)).Where(e => !e.IsFolder && e.Name.Equals("icon0.dds", StringComparison.OrdinalIgnoreCase))];

    /// <summary>Writes a new icon0.png next to each original.</summary>
    /// <returns>Number of changed icons and of icons that could not be read.</returns>
    public static async Task<(int Restored, int Failed)> RestoreAsync(ConsoleFtp console, IReadOnlyList<FtpEntry> icons, Operation operation)
    {
        int restored = 0, failed = 0;
        foreach (var (index, icon) in icons.Index())
        {
            string folder = RemotePath.FolderOf(icon.Path), app = RemotePath.NameOf(folder), target = RemotePath.Combine(folder, "icon0.png");
            operation.Report(index, icons.Count, T($"Restoring {app}"));
            try
            {
                byte[] picture = DdsImage.ToPng(await console.ReadAsync(icon.Path, operation.Token).ConfigureAwait(false) ?? throw new UserException(T("The icon disappeared.")));
                byte[]? current = await console.ReadAsync(target, operation.Token).ConfigureAwait(false);
                if (current is not null && picture.AsSpan().SequenceEqual(current)) { operation.Log(T($"{app}: already restored")); continue; }
                await console.WriteAsync(target, picture, operation.Token).ConfigureAwait(false);
                operation.Log(T($"{app}: restored"));
                restored++;
            }
            catch (UserException ex)
            {
                operation.Log(Titled(app, ex.Message));
                failed++;
            }
        }
        return (restored, failed);
    }
}
