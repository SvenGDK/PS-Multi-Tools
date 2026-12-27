using System.Buffers.Binary;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Imaging;
using SkiaSharp;

namespace PSMultiTools.Core.Psx.Xmb;

/// <summary>A color with transparency.</summary>
public readonly record struct Rgba(byte R, byte G, byte B, byte A)
{
    public override string ToString() => A == 255 ? $"#{R:X2}{G:X2}{B:X2}" : $"#{A:X2}{R:X2}{G:X2}{B:X2}";
}

/// <summary>Changes the colors of menu graphics, with undo and redo.</summary>
public sealed class PictureEditor
{
    private const int MaxSteps = 30;
    private readonly List<byte[]> steps;
    private int current;
    private byte[] saved;

    private PictureEditor(int width, int height, byte[] pixels) => (Width, Height, steps, saved) = (width, height, [pixels], pixels);

    public int Width { get; }

    public int Height { get; }

    public bool CanUndo => current > 0;

    public bool CanRedo => current < steps.Count - 1;

    /// <summary>True when the shown picture differs from the loaded or saved one.</summary>
    public bool IsChanged => !ReferenceEquals(Pixels, saved);

    /// <summary>R, G, B and A of each pixel.</summary>
    private byte[] Pixels => steps[current];

    /// <summary>Loads PNG, JPG, BMP, WebP, GIF and DDS.</summary>
    public static PictureEditor Load(ReadOnlySpan<byte> data)
    {
        // Decoded without the transparency in the colors, so clear and half clear pixels keep their exact values.
        using var codec = SKCodec.Create(new SKMemoryStream(data.ToArray()));
        if (codec is not null)
        {
            var info = new SKImageInfo(codec.Info.Width, codec.Info.Height, SKColorType.Rgba8888, SKAlphaType.Unpremul);
            if (codec.GetPixels(info, out byte[] exact) is SKCodecResult.Success or SKCodecResult.IncompleteInput) return new PictureEditor(info.Width, info.Height, exact);
        }
        using var bitmap = Pictures.Decode(data);
        byte[] pixels = new byte[bitmap.Width * bitmap.Height * 4];
        unsafe
        {
            fixed (byte* target = pixels)
                if (!bitmap.PeekPixels().ReadPixels(new SKImageInfo(bitmap.Width, bitmap.Height, SKColorType.Rgba8888, SKAlphaType.Unpremul), (nint)target, bitmap.Width * 4)) throw new UserException(T("The picture could not be read."));
        }
        return new PictureEditor(bitmap.Width, bitmap.Height, pixels);
    }

    /// <summary>Color of a pixel. Positions outside of the picture give the nearest one.</summary>
    public Rgba ColorAt(int x, int y)
    {
        int at = ((Math.Clamp(y, 0, Height - 1) * Width) + Math.Clamp(x, 0, Width - 1)) * 4;
        return new Rgba(Pixels[at], Pixels[at + 1], Pixels[at + 2], Pixels[at + 3]);
    }

    /// <summary>
    /// Replaces one color. Similar colors within the tolerance (0 to 255 for each channel) move by the same amount, so shadows and soft edges stay.
    /// </summary>
    /// <returns>Number of changed pixels.</returns>
    public int ReplaceColor(Rgba from, Rgba to, int tolerance) => Change((pixel) => Math.Abs(pixel.R - from.R) <= tolerance && Math.Abs(pixel.G - from.G) <= tolerance
        && Math.Abs(pixel.B - from.B) <= tolerance && Math.Abs(pixel.A - from.A) <= tolerance, from, to, withAlpha: true);

    /// <summary>Moves all colors of the picture by the difference of two colors. This is what version 16 did.</summary>
    public int ShiftColors(Rgba from, Rgba to) => Change(_ => true, from, to, withAlpha: false);

    public void Undo() { if (CanUndo) current--; }

    public void Redo() { if (CanRedo) current++; }

    public byte[] ToPng()
    {
        using var bitmap = ToBitmap();
        return Pictures.Encode(bitmap);
    }

    /// <summary>Writes PNG, JPG or BMP, depending on the file ending. JPG and BMP have no transparency and get a black background.</summary>
    public void Save(string path)
    {
        byte[] data = Path.GetExtension(path).ToLowerInvariant() switch
        {
            ".png" => ToPng(),
            ".jpg" or ".jpeg" => ToJpg(),
            ".bmp" => ToBmp(),
            var other => throw new UserException(T($"Pictures cannot be saved as {other}. Use PNG, JPG or BMP.")),
        };
        OutputFile.WriteAllBytes(path, data);
        saved = Pixels;
    }

    private int Change(Func<Rgba, bool> matches, Rgba from, Rgba to, bool withAlpha)
    {
        byte[] result = (byte[])Pixels.Clone();
        int count = 0;
        for (int i = 0; i < result.Length; i += 4)
        {
            if (!matches(new Rgba(result[i], result[i + 1], result[i + 2], result[i + 3]))) continue;
            result[i] = Move(result[i], from.R, to.R);
            result[i + 1] = Move(result[i + 1], from.G, to.G);
            result[i + 2] = Move(result[i + 2], from.B, to.B);
            if (withAlpha) result[i + 3] = Move(result[i + 3], from.A, to.A);
            count++;
        }
        if (count == 0) return 0;
        steps.RemoveRange(current + 1, steps.Count - current - 1);
        steps.Add(result);
        if (steps.Count > MaxSteps) steps.RemoveAt(0);
        current = steps.Count - 1;
        return count;

        static byte Move(byte value, byte from, byte to) => (byte)Math.Clamp(value + to - from, 0, 255);
    }

    private SKBitmap ToBitmap()
    {
        var bitmap = new SKBitmap(new SKImageInfo(Width, Height, SKColorType.Rgba8888, SKAlphaType.Unpremul));
        System.Runtime.InteropServices.Marshal.Copy(Pixels, 0, bitmap.GetPixels(), Pixels.Length);
        return bitmap;
    }

    private byte[] ToJpg()
    {
        using var bitmap = ToBitmap();
        using var flat = Pictures.Resize(bitmap, Width, Height, PictureMode.Stretch, withoutTransparency: true);
        using var pixels = flat.PeekPixels();
        using var data = pixels.Encode(new SKJpegEncoderOptions(95)) ?? throw new UserException(T("The picture could not be written as JPG."));
        return data.ToArray();
    }

    /// <summary>24 bit without compression, lines from the bottom up and filled to four bytes.</summary>
    private byte[] ToBmp()
    {
        int line = ((Width * 3) + 3) / 4 * 4;
        byte[] data = new byte[54 + (line * Height)];
        (data[0], data[1]) = ((byte)'B', (byte)'M');
        void Number(int offset, int value) => BinaryPrimitives.WriteInt32LittleEndian(data.AsSpan(offset), value);
        Number(2, data.Length);
        Number(10, 54);
        Number(14, 40);
        Number(18, Width);
        Number(22, Height);
        BinaryPrimitives.WriteInt32LittleEndian(data.AsSpan(26), 1 | (24 << 16));
        Number(34, line * Height);
        Number(38, 2835);
        Number(42, 2835);
        for (int y = 0; y < Height; y++)
            for (int x = 0; x < Width; x++)
            {
                int from = ((y * Width) + x) * 4, to = 54 + ((Height - 1 - y) * line) + (x * 3), alpha = Pixels[from + 3];
                for (int c = 0; c < 3; c++) data[to + c] = (byte)(Pixels[from + 2 - c] * alpha / 255);
            }
        return data;
    }
}
