using PSMultiTools.Core.Common;
using SkiaSharp;

namespace PSMultiTools.Core.Psx.Xmb;

/// <summary>Draws a sample text with a font file.</summary>
public static class FontPreview
{
    private static readonly string[] Lines = ["ABCDEFGHIJKLMNOPQRSTUVWXYZ", "abcdefghijklmnopqrstuvwxyz", "0123456789  .,:;!?&%@#()+-*/=", "ÄÖÜäöüß ÀÉÈÊÇàéèêç ÑñÁÍÓÚ", "あいうえお アイウエオ 日本語"];

    /// <summary>The picture is transparent, so it fits every background.</summary>
    /// <returns>PNG and the name of the font.</returns>
    public static (byte[] Picture, string Name) Render(string path, int width, Rgba color)
    {
        using var typeface = SKTypeface.FromFile(path) ?? throw new UserException(T($"{Path.GetFileName(path)} is not a readable font."));
        using var surface = SKSurface.Create(new SKImageInfo(width, 460, SKColorType.Rgba8888, SKAlphaType.Premul));
        using var paint = new SKPaint { Color = new SKColor(color.R, color.G, color.B, color.A), IsAntialias = true };
        float y = 56;
        foreach (string line in Lines)
        {
            // Letters the font does not have would only be empty boxes.
            string text = string.Concat(line.Where(c => c == ' ' || typeface.ContainsGlyph(c)));
            if (text.Trim().Length == 0) continue;
            using var font = new SKFont(typeface, 40) { Edging = SKFontEdging.Antialias };
            float needed = font.MeasureText(text);
            if (needed > width - 20) font.Size = Math.Max(10, 40 * (width - 20) / needed);
            surface.Canvas.DrawText(text, 10, y, font, paint);
            y += 62;
        }
        using var small = new SKFont(typeface, 18);
        surface.Canvas.DrawText("The quick brown fox jumps over the lazy dog.", 10, y, small, paint);
        using var image = surface.Snapshot();
        using var png = image.Encode(SKEncodedImageFormat.Png, 100);
        return (png.ToArray(), typeface.FamilyName);
    }
}
