using PSMultiTools.Core.Common;
using SkiaSharp;

namespace PSMultiTools.Core.Ps5;

/// <summary>Draws sample text with a font file.</summary>
public static class FontSample
{
    private const float Width = 1400, Margin = 24;

    private static readonly (string Text, float Size)[] Lines =
    [
        ("ABCDEFGHIJKLM", 72),
        ("NOPQRSTUVWXYZ", 72),
        ("abcdefghijklmnopqrstuvwxyz", 52),
        ("0123456789  .,;:!?  ()[]{}  +-*/=  @#$%&", 40),
        ("The quick brown fox jumps over the lazy dog", 40),
        ("ÄÖÜäöüß  ÀÉÈÊÇÑñ  ¿¡", 40),
    ];

    /// <summary>A transparent PNG with letters and numbers, and the name of the font.</summary>
    /// <param name="color">Text color as 0xAARRGGBB.</param>
    public static (string Name, byte[] Png) Render(string path, uint color)
    {
        using var data = SKData.CreateCopy(File.ReadAllBytes(path));
        using var typeface = SKTypeface.FromData(data) ?? throw new UserException(T("This file is not a readable font."));
        float height = Margin * 2;
        foreach (var (_, size) in Lines) height += size * 1.45f;
        using var bitmap = new SKBitmap(new SKImageInfo((int)Width, (int)height, SKColorType.Rgba8888, SKAlphaType.Premul));
        using (var canvas = new SKCanvas(bitmap))
        using (var paint = new SKPaint { Color = new SKColor(color), IsAntialias = true })
        {
            canvas.Clear(SKColors.Transparent);
            float y = Margin;
            foreach (var (text, size) in Lines)
            {
                using var font = new SKFont(typeface, size) { Subpixel = true };
                // Wide fonts are made smaller, so no letter is cut off.
                float length = font.MeasureText(text, paint);
                if (length > Width - (Margin * 2)) font.Size = size * (Width - (Margin * 2)) / length;
                y += size * 1.15f;
                canvas.DrawText(text, Margin, y, SKTextAlign.Left, font, paint);
                y += size * 0.3f;
            }
        }
        using var image = SKImage.FromBitmap(bitmap);
        using var png = image.Encode(SKEncodedImageFormat.Png, 90);
        return (typeface.FamilyName, png.ToArray());
    }
}
