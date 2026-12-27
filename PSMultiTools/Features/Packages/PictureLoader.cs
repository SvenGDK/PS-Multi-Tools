using Avalonia.Media.Imaging;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Imaging;

namespace PSMultiTools.Features.Packages;

/// <summary>Turns pictures of packages into bitmaps for the screen.</summary>
internal static class PictureLoader
{
    /// <summary>Decodes PNG, JPG or DDS, not larger than the given width. Null when the data is no picture.</summary>
    public static Bitmap? Create(byte[]? data, int maxWidth)
    {
        if (data is not { Length: > 0 }) return null;
        try
        {
            byte[] picture = DdsImage.IsDds(data) ? DdsImage.ToPng(data) : data;
            int width = Pictures.SizeOf(picture).Width;
            using var stream = new MemoryStream(picture);
            return width > maxWidth ? Bitmap.DecodeToWidth(stream, maxWidth, BitmapInterpolationMode.HighQuality) : new Bitmap(stream);
        }
        catch (Exception ex) when (ex is UserException or ArgumentException or InvalidOperationException or NullReferenceException)
        {
            AppLog.Info($"A picture of a package cannot be shown: {ex.Message}");
            return null;
        }
    }
}
