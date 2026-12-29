using System.Runtime.InteropServices;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Imaging;

/// <summary>
/// Turns the numbers of a JPEG XR picture into upright RGBA pixels with 8 bits for each color. The lines come from several threads.
/// HDR pictures need two steps: the brightest light has to be known before the final colors can be calculated.
/// </summary>
internal sealed unsafe class JpegXrPainter
{
    private enum Kind
    {
        /// <summary>The numbers are sRGB colors.</summary>
        Numbers,

        /// <summary>Inks: cyan, magenta, yellow and black.</summary>
        Inks,

        /// <summary>The numbers follow the PQ curve, the colors are those of BT.2020.</summary>
        Pq,

        /// <summary>The numbers are light (scRGB).</summary>
        Light,
    }

    private const int TenBits = 1023;
    private const uint ColorMask = 0xFFFFFF;

    private readonly JpegXrHeader header;
    private readonly Kind kind;
    private readonly bool isPremultiplied;

    /// <summary>Pixels in a line of the file, before the picture is turned.</summary>
    private readonly int lineWidth;

    /// <summary>The place of the first pixel, the distance to the next one in a line and the distance to the next line.</summary>
    private readonly int start, step, lineStep;

    /// <summary>One for each pixel of the upright picture.</summary>
    private byte[]? alpha;

    /// <summary>Three half floating point numbers for each pixel.</summary>
    private readonly ushort[]? light;

    public int Width { get; }

    public int Height { get; }

    public byte[] Pixels { get; }

    /// <param name="width">Size of the picture as it is in the file, after the reduction.</param>
    public JpegXrPainter(JpegXrHeader header, int width, int height, int orientation, bool isPq, bool isPremultiplied)
    {
        (this.header, this.isPremultiplied, lineWidth) = (header, isPremultiplied, width);
        kind = header.Colors == JpegXrColors.Cmyk && header.Planes.Channels == 4 ? Kind.Inks
            : header.Colors == JpegXrColors.Rgbe || header.Depth is JpegXrDepth.Half or JpegXrDepth.Float or JpegXrDepth.Signed16 or JpegXrDepth.Signed32 ? Kind.Light
            : isPq && header.Depth is JpegXrDepth.Bit10 or JpegXrDepth.Bit16 ? Kind.Pq
            : Kind.Numbers;

        bool isTurned = orientation > 3, mirrorsX = orientation is 2 or 3 or 5 or 7, mirrorsY = orientation is 1 or 3 or 4 or 5;
        (Width, Height) = isTurned ? (height, width) : (width, height);
        (step, lineStep) = isTurned ? (Width, 1) : (1, Width);
        if (mirrorsX) (start, step) = (step * (width - 1), -step);
        if (mirrorsY) (start, lineStep) = (start + (lineStep * (height - 1)), -lineStep);

        Pixels = GC.AllocateUninitializedArray<byte>(checked(width * height * 4));
        if (kind == Kind.Light) light = GC.AllocateUninitializedArray<ushort>(checked(width * height * 3));
        if (header.Alpha != null) alpha = GC.AllocateUninitializedArray<byte>(width * height);
    }

    /// <summary>Reads the transparency from its own picture. This has to be done before the colors.</summary>
    public void ReadAlpha(JpegXrDecoder decoder, JpegXrHeader alphaHeader, Operation operation)
    {
        alpha = GC.AllocateUninitializedArray<byte>(lineWidth * decoder.Height);
        decoder.Decode((y, lines) => PaintAlpha(y, lines[0], alphaHeader.Depth), operation);
    }

    /// <summary>Takes a line of the picture.</summary>
    public void Paint(int y, int*[] lines)
    {
        int channels = header.Planes.Channels;
        if (header.Alpha != null) PaintAlpha(y, lines[channels], header.Depth);
        // Pictures with other numbers of channels are gray, only the first one counts.
        int* r = lines[0], g = channels > 2 ? lines[1] : r, b = channels > 2 ? lines[2] : r;
        fixed (byte* bytes = Pixels)
        {
            uint* target = (uint*)bytes + start + ((long)y * lineStep);
            switch (kind)
            {
                case Kind.Inks: PaintInks(target, lines); break;
                case Kind.Light: PaintLight(y, r, g, b); break;
                default: PaintNumbers(target, y, r, g, b); break;
            }
        }
    }

    /// <summary>Calculates the final colors of HDR pictures and adds the transparency.</summary>
    public void Finish()
    {
        if (kind == Kind.Pq) FinishPq();
        else if (kind == Kind.Light) FinishLight();
        if (alpha == null) return;
        var pixels = MemoryMarshal.Cast<byte, uint>(Pixels.AsSpan());
        for (int i = 0; i < alpha.Length; i++) pixels[i] = (pixels[i] & ColorMask) | ((uint)alpha[i] << 24);
    }

    private void PaintAlpha(int y, int* line, JpegXrDepth depth)
    {
        ToBytes(line, depth, JpegXrNumbers.HighestOf(depth));
        fixed (byte* bytes = alpha)
        {
            byte* target = bytes + start + ((long)y * lineStep);
            for (int x = 0; x < lineWidth; x++, target += step) *target = (byte)line[x];
        }
    }

    private void PaintNumbers(uint* target, int y, int* r, int* g, int* b)
    {
        int highest = JpegXrNumbers.HighestOf(header.Depth), outer = header.Depth == JpegXrDepth.Bit565 && r != g ? 31 : highest;
        if (isPremultiplied && alpha != null)
        {
            Divide(y, r, highest);
            if (r != g)
            {
                Divide(y, g, highest);
                Divide(y, b, highest);
            }
        }
        if (kind == Kind.Pq)
        {
            // Only 10 bits are real, the console fills up the rest. The order is the one that FinishPq expects.
            if (header.Depth == JpegXrDepth.Bit16)
                for (int x = 0; x < lineWidth; x++, target += step) *target = (uint)(ToTenBits(r[x]) | (ToTenBits(g[x]) << 10) | (ToTenBits(b[x]) << 20));
            else
                for (int x = 0; x < lineWidth; x++, target += step) *target = (uint)(r[x] | (g[x] << 10) | (b[x] << 20));
            return;
        }

        ToBytes(r, header.Depth, outer);
        if (r != g)
        {
            ToBytes(g, header.Depth, highest);
            ToBytes(b, header.Depth, outer);
        }
        for (int x = 0; x < lineWidth; x++, target += step) *target = ~ColorMask | (uint)(r[x] | (g[x] << 8) | (b[x] << 16));
    }

    private static int ToTenBits(int number) => ((number * TenBits) + 32768) >> 16;

    private void PaintInks(uint* target, int*[] lines)
    {
        for (int i = 0; i < 4; i++) ToBytes(lines[i], header.Depth, JpegXrNumbers.HighestOf(header.Depth));
        int* c = lines[0], m = lines[1], y = lines[2], k = lines[3];
        for (int x = 0; x < lineWidth; x++, target += step)
        {
            int paper = 255 - k[x];
            *target = ~ColorMask | (uint)((((255 - c[x]) * paper) + 127) / 255) | ((uint)((((255 - m[x]) * paper) + 127) / 255) << 8) | ((uint)((((255 - y[x]) * paper) + 127) / 255) << 16);
        }
    }

    private void PaintLight(int y, int* r, int* g, int* b)
    {
        bool divides = isPremultiplied && alpha != null;
        fixed (ushort* numbers = light)
        {
            long place = start + ((long)y * lineStep);
            for (int x = 0; x < lineWidth; x++, place += step)
            {
                ushort* target = numbers + (place * 3);
                if (divides)
                {
                    float factor = 255f / Math.Max(1, (int)alpha![place]);
                    (target[0], target[1], target[2]) = (ToHalf(LightOf(r[x]) * factor), ToHalf(LightOf(g[x]) * factor), ToHalf(LightOf(b[x]) * factor));
                }
                else (target[0], target[1], target[2]) = (ToHalf(LightOf(r[x])), ToHalf(LightOf(g[x])), ToHalf(LightOf(b[x])));
            }
        }
    }

    /// <summary>Colors that were multiplied with the transparency get their own value back.</summary>
    private void Divide(int y, int* line, int highest)
    {
        long place = start + ((long)y * lineStep);
        for (int x = 0; x < lineWidth; x++, place += step)
        {
            int part = alpha![place];
            line[x] = part == 0 ? 0 : (int)Math.Min(highest, (((long)line[x] * 255) + (part / 2)) / part);
        }
    }

    /// <summary>Changes the numbers of a line to 0 to 255.</summary>
    private void ToBytes(int* line, JpegXrDepth depth, int highest)
    {
        switch (depth)
        {
            case JpegXrDepth.Bit8: break;
            case JpegXrDepth.Bit16:
                for (int x = 0; x < lineWidth; x++) line[x] = ((line[x] * 255) + 32895) >> 16;
                break;
            case JpegXrDepth.Bit32:
                for (int x = 0; x < lineWidth; x++) line[x] = (int)((uint)line[x] >> 24);
                break;
            case JpegXrDepth.Bit1 or JpegXrDepth.Bit5 or JpegXrDepth.Bit565 or JpegXrDepth.Bit10:
                for (int x = 0; x < lineWidth; x++) line[x] = ((line[x] * 255) + (highest / 2)) / highest;
                break;
            default:
                for (int x = 0; x < lineWidth; x++) line[x] = (int)((Math.Clamp(LightOf(line[x], depth), 0, 1) * 255) + 0.5f);
                break;
        }
    }

    private float LightOf(int number) => header.Colors == JpegXrColors.Rgbe ? SharedLightOf(number) : LightOf(number, header.Depth);

    /// <summary>The light for a number of a picture with floating point or fixed point numbers.</summary>
    private static float LightOf(int number, JpegXrDepth depth) => depth switch
    {
        JpegXrDepth.Half => FromHalf(number),
        JpegXrDepth.Float => BitConverter.Int32BitsToSingle(number),
        JpegXrDepth.Signed16 => number * (1 / 8192f),
        _ => number * (1 / 16777216f),
    };

    /// <summary>The format RGBE: a mantissa of 8 bits, the numbers have the highest one only for the smallest exponent.</summary>
    private static float SharedLightOf(int number)
    {
        const int MantissaBits = 7, One = 128 + MantissaBits + 1;
        int exponent = number >> MantissaBits;
        return number <= 0 ? 0 : exponent > 1 ? MathF.ScaleB((number & 0x7F) | 0x80, Math.Min(exponent, 255) - One) : MathF.ScaleB(number, 1 - One);
    }

    private static float FromHalf(int number)
    {
        int size = number & 0x7FFF;
        float light = size < 0x400 ? size * (1 / 16777216f) : size >= 0x7C00 ? 65504 : BitConverter.Int32BitsToSingle((size << 13) + 0x38000000);
        return (number & 0x8000) != 0 ? -light : light;
    }

    private static ushort ToHalf(float light)
    {
        const int Largest = 0x7BFF, SmallestNormal = 0x38800000;
        int bits = BitConverter.SingleToInt32Bits(light), size = bits & int.MaxValue;
        if (size > 0x7F800000) return 0;
        int half = size < SmallestNormal ? (int)((BitConverter.Int32BitsToSingle(size) * 16777216f) + 0.5f) : (int)Math.Min(Largest, ((uint)size - 0x38000000 + 0x1000) >> 13);
        return (ushort)(half | ((bits >> 16) & 0x8000));
    }

    /// <summary>Finds the brightest light with about half a million pixels. Nearly transparent ones do not count, their colors are not exact.</summary>
    private double FindPeak(Func<int, float> strongestOf)
    {
        const int EnoughPixels = 500_000, NearlyTransparent = 32;
        var peak = new JpegXrPeak();
        int distance = Math.Max(1, (int)Math.Sqrt((double)Width * Height / EnoughPixels));
        for (int y = 0; y < Height; y += distance)
            for (int i = y * Width, end = i + Width; i < end; i += distance)
                if (alpha == null || alpha[i] >= NearlyTransparent) peak.Add(strongestOf(i));
        return peak.Find();
    }

    private void FinishPq()
    {
        float[] table = JpegXrTone.PqTable();
        var tone = JpegXrTone.ForPq(FindPeak(i =>
        {
            uint number = MemoryMarshal.Cast<byte, uint>(Pixels.AsSpan())[i];
            float r = table[number & TenBits], g = table[(number >> 10) & TenBits], b = table[number >> 20];
            return JpegXrTone.StrongestOf(RedOf(r, g, b), GreenOf(r, g, b), BlueOf(r, g, b));
        }));
        Parallel.For(0, Height, y =>
        {
            foreach (ref uint pixel in MemoryMarshal.Cast<byte, uint>(Pixels.AsSpan(y * Width * 4, Width * 4)))
            {
                float r = table[pixel & TenBits], g = table[(pixel >> 10) & TenBits], b = table[pixel >> 20];
                pixel = tone.ToPixel(RedOf(r, g, b), GreenOf(r, g, b), BlueOf(r, g, b));
            }
        });
    }

    // From the colors of BT.2020 to those of BT.709.
    private static float RedOf(float r, float g, float b) => (1.660491f * r) - (0.587641f * g) - (0.07285f * b);

    private static float GreenOf(float r, float g, float b) => (-0.12455f * r) + (1.1329f * g) - (0.008349f * b);

    private static float BlueOf(float r, float g, float b) => (-0.018151f * r) - (0.100579f * g) + (1.11873f * b);

    private void FinishLight()
    {
        var tone = JpegXrTone.ForScRgb(FindPeak(i => JpegXrTone.StrongestOf(FromHalf(light![i * 3]), FromHalf(light[(i * 3) + 1]), FromHalf(light[(i * 3) + 2]))));
        Parallel.For(0, Height, y =>
        {
            var pixels = MemoryMarshal.Cast<byte, uint>(Pixels.AsSpan(y * Width * 4, Width * 4));
            var numbers = light.AsSpan(y * Width * 3, Width * 3);
            for (int x = 0, i = 0; x < pixels.Length; x++, i += 3)
                pixels[x] = tone.ToPixel(FromHalf(numbers[i]) * tone.Scale, FromHalf(numbers[i + 1]) * tone.Scale, FromHalf(numbers[i + 2]) * tone.Scale);
        });
    }
}
