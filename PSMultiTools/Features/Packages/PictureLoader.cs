using Avalonia;
using Avalonia.Media.Imaging;
using Avalonia.Platform;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Imaging;

namespace PSMultiTools.Features.Packages;

/// <summary>Turns pictures of packages into bitmaps for the screen.</summary>
internal static class PictureLoader
{
    /// <summary>Decodes PNG, JPG, JPEG XR or DDS, not larger than the given width. Null when the data is no picture.</summary>
    public static Bitmap? Create(byte[]? data, int maxWidth)
    {
        if (data is not { Length: > 0 }) return null;
        try
        {
            if (JpegXrImage.IsJpegXr(data)) return FromJpegXr(data, maxWidth);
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

    /// <summary>The decoder leaves out details that a small picture does not show. This takes much less time for screenshots.</summary>
    private static unsafe Bitmap FromJpegXr(byte[] data, int maxWidth)
    {
        var full = JpegXrImage.SizeOf(data);
        int shownWidth = Math.Min(full.Width, maxWidth), shownHeight = Math.Max(1, (int)((long)full.Height * shownWidth / full.Width));
        var (width, height, pixels) = JpegXrImage.Decode(data, Math.Max(shownWidth, shownHeight));
        fixed (byte* start = pixels)
        {
            var picture = new Bitmap(PixelFormat.Rgba8888, AlphaFormat.Unpremul, (nint)start, new PixelSize(width, height), new Vector(96, 96), width * 4);
            if (width <= shownWidth) return picture;
            using (picture) return picture.CreateScaledBitmap(new PixelSize(shownWidth, shownHeight), BitmapInterpolationMode.HighQuality);
        }
    }
}
