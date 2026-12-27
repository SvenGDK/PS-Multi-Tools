using PSMultiTools.Core.Common;
using PSMultiTools.Core.Imaging;
using SkiaSharp;

namespace PSMultiTools.Core.Library;

/// <summary>Makes the pictures of backups small enough to keep them in memory.</summary>
public static class Ps5Pictures
{
    private const int IconSize = 512, BackdropWidth = 960, Quality = 90;

    /// <summary>Strength of the blur in pixels. It keeps the background recognizable, but calm behind the icon.</summary>
    private const float Blur = 7;

    /// <summary>An icon as JPG with at most 512 pixels. Icons with transparent parts stay PNG. Null when the data is no picture.</summary>
    public static byte[]? Icon(byte[]? picture) => Convert(picture, IconSize, keepTransparency: true);

    /// <summary>A blurred background for the details panel, 960 pixels wide. Null when the data is no picture.</summary>
    public static byte[]? Backdrop(byte[]? picture) => Convert(picture, BackdropWidth, keepTransparency: false);

    private static byte[]? Convert(byte[]? picture, int maxWidth, bool keepTransparency)
    {
        if (picture is not { Length: > 0 }) return null;
        try
        {
            using var source = Pictures.Decode(picture);
            bool isSmaller = source.Width <= maxWidth;
            using var sized = isSmaller ? null
                : Pictures.Resize(source, maxWidth, Math.Max(1, (int)((long)source.Height * maxWidth / source.Width)), PictureMode.Stretch, withoutTransparency: !keepTransparency);
            using var blurred = keepTransparency ? null : Soften(sized ?? source);
            var bitmap = blurred ?? sized ?? source;
            if (keepTransparency && HasTransparency(bitmap)) return isSmaller && Pictures.IsPng(picture) ? picture : Pictures.Encode(bitmap);
            using var pixels = bitmap.PeekPixels();
            using var jpeg = pixels.Encode(new SKJpegEncoderOptions(Quality));
            return jpeg?.ToArray();
        }
        catch (UserException) { return null; }
    }

    private static SKBitmap Soften(SKBitmap bitmap)
    {
        var target = new SKBitmap(new SKImageInfo(bitmap.Width, bitmap.Height, SKColorType.Rgba8888, SKAlphaType.Opaque));
        using var canvas = new SKCanvas(target);
        using var filter = SKImageFilter.CreateBlur(Blur, Blur, SKShaderTileMode.Clamp);
        using var paint = new SKPaint { ImageFilter = filter };
        canvas.Clear(SKColors.Black);
        canvas.DrawBitmap(bitmap, 0, 0, paint);
        return target;
    }

    private static bool HasTransparency(SKBitmap bitmap)
    {
        if (bitmap.AlphaType == SKAlphaType.Opaque) return false;
        var pixels = bitmap.GetPixelSpan();
        for (int i = 3; i < pixels.Length; i += 4) if (pixels[i] != 255) return true;
        return false;
    }
}
