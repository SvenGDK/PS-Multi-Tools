using System.Runtime.CompilerServices;

namespace PSMultiTools.Core.Imaging;

/// <summary>
/// Makes ordinary sRGB pixels of light, where 1 is white. A picture without anything brighter than white stays exactly as it is.
/// In HDR pictures a curve compresses the bright parts: dark and middle tones keep their brightness, and the sky or a lamp keeps its details and its color.
/// </summary>
internal sealed class JpegXrTone
{
    /// <summary>Light of white in HDR pictures (BT.2408) and of the number 1 in scRGB pictures, in candela per square meter. The PQ curve ends at <see cref="MostNits"/>.</summary>
    private const double WhiteNits = 203, ScRgbNits = 80, MostNits = 10000;

    /// <summary>A bit more than white is only noise of the compression.</summary>
    private const double AlmostWhite = 1.05;

    // The tables have 512 steps for each power of two, the highest bits of a floating point number are the index.
    private const int MantissaBits = 23, StepBits = 14, Bias = 127, DarkestPower = 13;
    private const int DarkestStep = (Bias - DarkestPower) << (MantissaBits - StepBits);

    private static readonly byte[] srgb = MakeSrgb();

    private readonly float knee;
    private readonly int firstStep;

    /// <summary>The light after the curve for each step of the light before it, from the knee to the peak.</summary>
    private readonly float[] curve;

    /// <summary>What light has to be multiplied with before <see cref="ToPixel"/>.</summary>
    public float Scale { get; }

    private JpegXrTone(double peak, double scale)
    {
        (Scale, knee, curve) = ((float)scale, 1, []);
        if (peak <= AlmostWhite) return;
        peak = Math.Min(peak, MostNits / WhiteNits);

        // The curve of BT.2390: a straight line up to the knee, after it a bend that ends at white. It works with the numbers of the PQ curve, because the eye sees equal steps there.
        double top = ToPq(peak * WhiteNits), white = ToPq(WhiteNits) / top, start = (1.5 * white) - 0.5;
        firstStep = StepOf((float)(FromPq(start * top) / WhiteNits));
        knee = BitConverter.Int32BitsToSingle(firstStep << StepBits);
        curve = new float[StepOf((float)peak) - firstStep + 1];
        for (int i = 0; i < curve.Length; i++)
        {
            double light = MiddleOf(firstStep + i), place = ToPq(light * WhiteNits) / top;
            double t = Math.Clamp((place - start) / (1 - start), 0, 1), t2 = t * t, t3 = t2 * t;
            double bent = (((2 * t3) - (3 * t2) + 1) * start) + ((t3 - (2 * t2) + t) * (1 - start)) + (((3 * t2) - (2 * t3)) * white);
            curve[i] = (float)(place <= start ? light : FromPq(bent * top) / WhiteNits);
        }
    }

    /// <summary>For pictures with the PQ curve. The peak is the brightest light, 1 is white.</summary>
    public static JpegXrTone ForPq(double peak) => new(peak, 1);

    /// <summary>
    /// For scRGB pictures. An ordinary picture ends at 1, there this is white. HDR pictures are made for a white of 203 candela, a number of about 2.5.
    /// Between both the brightest light becomes white.
    /// </summary>
    public static JpegXrTone ForScRgb(double peak)
    {
        double white = peak <= AlmostWhite ? 1 : Math.Min(peak, WhiteNits / ScRgbNits);
        return new JpegXrTone(peak / white, 1 / white);
    }

    /// <summary>The light for each number of a picture with the PQ curve and 10 bits, 1 is white.</summary>
    public static float[] PqTable()
    {
        var table = new float[1024];
        for (int i = 0; i < table.Length; i++) table[i] = (float)(FromPq(i / 1023.0) / WhiteNits);
        return table;
    }

    /// <summary>The strongest color of a pixel. When sRGB does not have the color, it is the one after the change in <see cref="ToPixel"/>.</summary>
    public static float StrongestOf(float r, float g, float b)
    {
        float low = Math.Min(r, Math.Min(g, b)), high = Math.Max(r, Math.Max(g, b));
        if (low >= 0) return high;
        float gray = GrayOf(r, g, b);
        return gray <= 0 ? 0 : gray + ((high - gray) * (gray / (gray - low)));
    }

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static float GrayOf(float r, float g, float b) => (0.2126f * r) + (0.7152f * g) + (0.0722f * b);

    /// <summary>A pixel of linear light with the colors of BT.709 as RGBA.</summary>
    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    public uint ToPixel(float r, float g, float b)
    {
        float low = r < g ? r : g;
        if (b < low) low = b;
        if (low < 0)
        {
            // A color that sRGB does not have. It moves in the direction of gray until it fits, that keeps brightness and hue.
            float gray = GrayOf(r, g, b);
            if (gray <= 0) return 0xFF000000;
            float part = gray / (gray - low);
            r = gray + ((r - gray) * part);
            g = gray + ((g - gray) * part);
            b = gray + ((b - gray) * part);
        }

        // All colors get the same factor, so the hue does not change.
        float high = r > g ? r : g;
        if (b > high) high = b;
        if (high > knee)
        {
            int step = StepOf(high) - firstStep;
            float gain = ((uint)step < (uint)curve.Length ? curve[step] : 1) / high;
            r *= gain;
            g *= gain;
            b *= gain;
        }
        return 0xFF000000 | ((uint)ToSrgb(b) << 16) | ((uint)ToSrgb(g) << 8) | ToSrgb(r);
    }

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static byte ToSrgb(float light)
    {
        int step = StepOf(light) - DarkestStep;
        return step < 0 ? (byte)0 : step >= srgb.Length ? (byte)255 : srgb[step];
    }

    private static byte[] MakeSrgb()
    {
        var table = new byte[DarkestPower << (MantissaBits - StepBits)];
        for (int i = 0; i < table.Length; i++)
        {
            double light = MiddleOf(DarkestStep + i);
            table[i] = (byte)(((light <= 0.0031308 ? light * 12.92 : (1.055 * Math.Pow(light, 1 / 2.4)) - 0.055) * 255) + 0.5);
        }
        return table;
    }

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    private static int StepOf(float light) => BitConverter.SingleToInt32Bits(light) >> StepBits;

    private static double MiddleOf(int step) => BitConverter.Int32BitsToSingle((step << StepBits) | (1 << (StepBits - 1)));

    // The curve of SMPTE ST 2084 between light and the numbers from 0 to 1.
    private const double M1 = 2610 / 16384.0, M2 = 2523 / 4096.0 * 128, C1 = 3424 / 4096.0, C2 = 2413 / 4096.0 * 32, C3 = 2392 / 4096.0 * 32;

    private static double ToPq(double nits)
    {
        double power = Math.Pow(nits / MostNits, M1);
        return Math.Pow((C1 + (C2 * power)) / (1 + (C3 * power)), M2);
    }

    private static double FromPq(double number)
    {
        double power = Math.Pow(number, 1 / M2);
        return MostNits * Math.Pow(Math.Max(power - C1, 0) / (C2 - (C3 * power)), 1 / M1);
    }
}

/// <summary>Counts how bright the pixels of a picture are and finds the brightest light that matters. A few very bright pixels do not count, they would make everything else darker.</summary>
internal sealed class JpegXrPeak
{
    // 64 steps for each power of two.
    private const int StepBits = 17, FirstStep = (127 - 10) << (23 - StepBits), LastStep = (127 + 17) << (23 - StepBits);
    private const double IgnoredPart = 0.0005;

    private readonly int[] counts = new int[LastStep - FirstStep];
    private int all;

    /// <summary>Adds the strongest color of a pixel.</summary>
    public void Add(float light)
    {
        counts[Math.Clamp((BitConverter.SingleToInt32Bits(light) >> StepBits) - FirstStep, 0, counts.Length - 1)]++;
        all++;
    }

    public double Find()
    {
        int left = (int)(all * IgnoredPart), step = counts.Length - 1;
        for (; step > 0 && counts[step] <= left; step--) left -= counts[step];
        return BitConverter.Int32BitsToSingle((FirstStep + step) << StepBits);
    }
}
