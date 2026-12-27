using System.Text;
using PSMultiTools.Core.Common;
using SkiaSharp;

namespace PSMultiTools.Core.Library;

/// <summary>Where the covers of a library are saved.</summary>
public enum CoverPlace
{
    /// <summary>"Game.iso" gets "Game.jpg" in the same folder. webMAN MOD shows these pictures for backups on the PS3 and on ps3netsrv.</summary>
    NextToBackup,

    /// <summary>All covers in one folder, named by title ID or title.</summary>
    OneFolder,
}

/// <summary>Saves covers as pictures and the list as a table.</summary>
public static class LibraryExport
{
    private const int JpegQuality = 92;

    /// <summary>Saves one JPG per entry. Existing pictures stay unless <paramref name="replace"/> is set. Remote entries are left out.</summary>
    /// <returns>Number of saved covers and of entries without cover.</returns>
    public static async Task<(int Saved, int Missing, int Kept)> SaveCoversAsync(IReadOnlyList<LibraryItem> items, CoverPlace place, string? folder, bool replace, Operation operation)
    {
        int saved = 0, missing = 0, kept = 0, done = 0;
        foreach (var item in items)
        {
            operation.Report(done++, items.Count, item.Title);
            if (TargetOf(item, place, folder) is not { } target) { missing++; continue; }
            if (File.Exists(target) && !replace) { kept++; continue; }
            byte[]? online = item.Cover is null || item.PrefersOnlineCover ? await CoverCache.GetAsync(item.CoverUrls, operation.Token).ConfigureAwait(false) : null;
            byte[]? picture = online ?? item.Cover;
            if (picture is null || ToJpeg(picture) is not { } jpeg) { missing++; continue; }
            OutputFile.WriteAllBytes(target, jpeg);
            saved++;
        }
        return (saved, missing, kept);
    }

    internal static string? TargetOf(LibraryItem item, CoverPlace place, string? folder)
    {
        if (place == CoverPlace.OneFolder) return Path.Combine(folder!, FileNames.Clean(item.Id.Length > 0 ? item.Id : item.Title) + ".jpg");
        return item.IsRemote ? null : Directory.Exists(item.Path) ? Path.TrimEndingDirectorySeparator(item.Path) + ".jpg" : Path.ChangeExtension(item.Path, ".jpg");
    }

    /// <summary>Title, id, group, format, size and path as CSV with byte order mark, so Excel reads it correctly.</summary>
    public static void SaveList(IEnumerable<LibraryItem> items, string file)
    {
        var text = new StringBuilder().AppendJoin(';', new[] { T("Title"), "ID", T("Group"), T("Format"), T("Size in bytes"), T("Path") }.Select(Quote)).Append("\r\n");
        foreach (var item in items) text.AppendJoin(';', new[] { item.Title, item.Id, T(item.Group), T(item.Format), item.Size.ToString(System.Globalization.CultureInfo.InvariantCulture), item.Path }.Select(Quote)).Append("\r\n");
        OutputFile.WriteAllBytes(file, [.. Encoding.UTF8.Preamble, .. Encoding.UTF8.GetBytes(text.ToString())]);
    }

    private static string Quote(string value)
    {
        // A leading = + - @ would be executed as a formula by spreadsheet programs.
        if (value.Length > 0 && value[0] is '=' or '+' or '-' or '@') value = "'" + value;
        return value.AsSpan().ContainsAny(";\"\r\n") ? $"\"{value.Replace("\"", "\"\"", StringComparison.Ordinal)}\"" : value;
    }

    private static byte[]? ToJpeg(byte[] picture)
    {
        if (picture is [0xFF, 0xD8, ..]) return picture;
        using var bitmap = SKBitmap.Decode(picture);
        if (bitmap is null) return null;
        using var surface = SKSurface.Create(new SKImageInfo(bitmap.Width, bitmap.Height, SKColorType.Rgba8888, SKAlphaType.Opaque));
        surface.Canvas.Clear(SKColors.Black);
        surface.Canvas.DrawBitmap(bitmap, 0, 0);
        using var image = surface.Snapshot();
        using var data = image.Encode(SKEncodedImageFormat.Jpeg, JpegQuality);
        return data.ToArray();
    }
}
