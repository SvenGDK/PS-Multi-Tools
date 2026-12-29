using PSMultiTools.Core.Common;
using SkiaSharp;

namespace PSMultiTools.Core.Imaging;

/// <summary>How a picture is fitted into another size.</summary>
public enum PictureMode
{
    /// <summary>Fills the size exactly, the proportions may change.</summary>
    Stretch,

    /// <summary>The whole picture with a transparent border.</summary>
    Fit,

    /// <summary>Fills the size and cuts what stands out.</summary>
    Fill,
}

/// <summary>Reads pictures (PNG, JPG, JPEG XR, BMP, WebP, GIF, ICO, DDS) and writes PNG and JPG.</summary>
public static class Pictures
{
    private const long MaxPixels = 16384L * 16384;

    public static (int Width, int Height) SizeOf(ReadOnlySpan<byte> picture)
    {
        if (DdsImage.IsDds(picture)) return DdsImage.SizeOf(picture);
        if (JpegXrImage.IsJpegXr(picture)) return JpegXrImage.SizeOf(picture);
        using var codec = OpenCodec(picture);
        return IsTurned(codec.EncodedOrigin) ? (codec.Info.Height, codec.Info.Width) : (codec.Info.Width, codec.Info.Height);
    }

    public static bool IsPng(ReadOnlySpan<byte> picture) => picture.Length > 8 && picture.U64Be(0) == 0x89504E470D0A1A0A;

    /// <summary>Any readable picture as PNG in an exact size.</summary>
    /// <param name="withoutTransparency">Puts the picture on black and writes a PNG without alpha channel.</param>
    public static byte[] ToPng(ReadOnlySpan<byte> picture, int width, int height, PictureMode mode = PictureMode.Stretch, bool withoutTransparency = false)
    {
        using var source = Decode(picture);
        using var target = Resize(source, width, height, mode, withoutTransparency);
        return Encode(target);
    }

    /// <summary>Any readable picture as PNG in its own size. A PNG is returned unchanged.</summary>
    public static byte[] ToPng(ReadOnlySpan<byte> picture)
    {
        if (IsPng(picture))
        {
            SizeOf(picture);
            return picture.ToArray();
        }
        using var bitmap = Decode(picture);
        return Encode(bitmap);
    }

    /// <summary>Any readable picture as JPG in its own size.</summary>
    /// <param name="quality">1 to 100.</param>
    public static byte[] ToJpg(ReadOnlySpan<byte> picture, int quality = 95)
    {
        using var bitmap = Decode(picture);
        using var pixels = bitmap.PeekPixels();
        using var jpg = pixels.Encode(new SKJpegEncoderOptions(quality)) ?? throw new UserException(T("The picture could not be written as JPG."));
        return jpg.ToArray();
    }

    /// <summary>The pixels of a picture, upright, with premultiplied alpha.</summary>
    internal static SKBitmap Decode(ReadOnlySpan<byte> picture)
    {
        if (DdsImage.IsDds(picture)) return DdsImage.Decode(picture);
        if (JpegXrImage.IsJpegXr(picture)) return DecodeJpegXr(picture);
        using var codec = OpenCodec(picture);
        var info = new SKImageInfo(codec.Info.Width, codec.Info.Height, SKColorType.Rgba8888, codec.Info.AlphaType == SKAlphaType.Opaque ? SKAlphaType.Opaque : SKAlphaType.Premul);
        var bitmap = new SKBitmap(info);
        var result = codec.GetPixels(info, bitmap.GetPixels());
        // IncompleteInput: the end of the file is missing, the rest can be shown.
        if (result is not (SKCodecResult.Success or SKCodecResult.IncompleteInput))
        {
            bitmap.Dispose();
            throw new UserException(T("The picture is damaged."));
        }
        if (codec.EncodedOrigin == SKEncodedOrigin.TopLeft) return bitmap;
        using (bitmap) return Upright(bitmap, codec.EncodedOrigin);
    }

    private static SKBitmap DecodeJpegXr(ReadOnlySpan<byte> picture)
    {
        var (width, height, pixels) = JpegXrImage.Decode(picture);
        using var image = SKImage.FromPixelCopy(new SKImageInfo(width, height, SKColorType.Rgba8888, SKAlphaType.Unpremul), pixels, width * 4);
        var bitmap = new SKBitmap(new SKImageInfo(width, height, SKColorType.Rgba8888, SKAlphaType.Premul));
        if (image is not null && image.ReadPixels(bitmap.Info, bitmap.GetPixels())) return bitmap;
        bitmap.Dispose();
        throw new UserException(T("The picture is damaged."));
    }

    internal static SKBitmap Resize(SKBitmap source, int width, int height, PictureMode mode, bool withoutTransparency)
    {
        ArgumentOutOfRangeException.ThrowIfNegativeOrZero(width);
        ArgumentOutOfRangeException.ThrowIfNegativeOrZero(height);
        double scaleX = (double)width / source.Width, scaleY = (double)height / source.Height;
        double scale = mode switch { PictureMode.Fit => Math.Min(scaleX, scaleY), PictureMode.Fill => Math.Max(scaleX, scaleY), _ => 0 };
        float drawnWidth = scale > 0 ? (float)Math.Max(1, source.Width * scale) : width, drawnHeight = scale > 0 ? (float)Math.Max(1, source.Height * scale) : height;
        var place = SKRect.Create((width - drawnWidth) / 2, (height - drawnHeight) / 2, drawnWidth, drawnHeight);

        // Halving first and a sharp filter for the rest gives better small pictures than one step.
        var step = source;
        try
        {
            while (step.Width >= drawnWidth * 2 && step.Height >= drawnHeight * 2)
            {
                var half = new SKBitmap(new SKImageInfo((step.Width + 1) / 2, (step.Height + 1) / 2, SKColorType.Rgba8888, step.AlphaType));
                Draw(step, half, SKRect.Create(half.Width, half.Height), new SKSamplingOptions(SKFilterMode.Linear));
                if (step != source) step.Dispose();
                step = half;
            }
            bool opaque = withoutTransparency || (source.AlphaType == SKAlphaType.Opaque && mode != PictureMode.Fit);
            var target = new SKBitmap(new SKImageInfo(width, height, SKColorType.Rgba8888, opaque ? SKAlphaType.Opaque : SKAlphaType.Premul));
            var sampling = drawnWidth == step.Width && drawnHeight == step.Height ? new SKSamplingOptions(SKFilterMode.Nearest)
                : new SKSamplingOptions(SKCubicResampler.CatmullRom);
            Draw(step, target, place, sampling);
            return target;
        }
        finally { if (step != source) step.Dispose(); }
    }

    internal static byte[] Encode(SKBitmap bitmap)
    {
        using var pixels = bitmap.PeekPixels();
        using var png = pixels.Encode(new SKPngEncoderOptions(SKPngEncoderFilterFlags.AllFilters, 4)) ?? throw new UserException(T("The picture could not be written as PNG."));
        return png.ToArray();
    }

    /// <summary>Stops at sizes that no console picture has and that would need too much memory.</summary>
    internal static void CheckSize(long width, long height)
    {
        if (width <= 0 || height <= 0 || width > 65535 || height > 65535 || width * height > MaxPixels)
            throw new UserException(T($"The picture has a size that cannot be read ({width} x {height})."));
    }

    private static SKCodec OpenCodec(ReadOnlySpan<byte> picture)
    {
        using var data = SKData.CreateCopy(picture);
        var codec = SKCodec.Create(data) ?? throw new UserException(T("The picture is damaged or has an unknown format. PNG, JPG, JPEG XR, BMP, WebP, GIF, ICO and DDS work."));
        try { CheckSize(codec.Info.Width, codec.Info.Height); return codec; }
        catch (UserException) { codec.Dispose(); throw; }
    }

    private static void Draw(SKBitmap source, SKBitmap target, SKRect place, SKSamplingOptions sampling)
    {
        using var canvas = new SKCanvas(target);
        canvas.Clear(target.AlphaType == SKAlphaType.Opaque ? SKColors.Black : SKColors.Transparent);
        using var image = SKImage.FromBitmap(source);
        canvas.DrawImage(image, SKRect.Create(source.Width, source.Height), place, sampling);
    }

    private static bool IsTurned(SKEncodedOrigin origin)
        => origin is SKEncodedOrigin.LeftTop or SKEncodedOrigin.RightTop or SKEncodedOrigin.RightBottom or SKEncodedOrigin.LeftBottom;

    /// <summary>Photos of phones are stored lying and carry the direction as a number.</summary>
    private static SKBitmap Upright(SKBitmap source, SKEncodedOrigin origin)
    {
        int w = source.Width, h = source.Height;
        var target = new SKBitmap(new SKImageInfo(IsTurned(origin) ? h : w, IsTurned(origin) ? w : h, source.ColorType, source.AlphaType));
        using var canvas = new SKCanvas(target);
        var turn = origin switch
        {
            SKEncodedOrigin.TopRight => new SKMatrix(-1, 0, w, 0, 1, 0, 0, 0, 1),
            SKEncodedOrigin.BottomRight => new SKMatrix(-1, 0, w, 0, -1, h, 0, 0, 1),
            SKEncodedOrigin.BottomLeft => new SKMatrix(1, 0, 0, 0, -1, h, 0, 0, 1),
            SKEncodedOrigin.LeftTop => new SKMatrix(0, 1, 0, 1, 0, 0, 0, 0, 1),
            SKEncodedOrigin.RightTop => new SKMatrix(0, -1, h, 1, 0, 0, 0, 0, 1),
            SKEncodedOrigin.RightBottom => new SKMatrix(0, -1, h, -1, 0, w, 0, 0, 1),
            SKEncodedOrigin.LeftBottom => new SKMatrix(0, 1, 0, -1, 0, w, 0, 0, 1),
            _ => SKMatrix.Identity,
        };
        canvas.SetMatrix(turn);
        canvas.DrawBitmap(source, 0, 0);
        return target;
    }
}
