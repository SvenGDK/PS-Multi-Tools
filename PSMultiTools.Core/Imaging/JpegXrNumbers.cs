namespace PSMultiTools.Core.Imaging;

/// <summary>Turns samples into the numbers of the picture: undoes the change of the color space, adds the middle value and removes what is out of range.</summary>
internal static unsafe class JpegXrNumbers
{
    private const int ScaledBits = 3;

    /// <summary>Largest number of each channel, 0 when all numbers are possible.</summary>
    public static int HighestOf(JpegXrDepth depth) => depth switch
    {
        JpegXrDepth.Bit1 => 1,
        JpegXrDepth.Bit5 => 31,
        JpegXrDepth.Bit565 => 63,
        JpegXrDepth.Bit8 => 255,
        JpegXrDepth.Bit10 => 1023,
        JpegXrDepth.Bit16 => 65535,
        _ => 0,
    };

    /// <summary>Converts a line of all color planes in place. RGB pictures with only one plane are gray.</summary>
    public static void Convert(JpegXrHeader header, int*[] lines, int count)
    {
        var planes = header.Planes;
        int shift = planes.IsScaled ? ScaledBits : 0, middle = header.Colors == JpegXrColors.Rgbe ? 0 : MiddleOf(header.Depth, planes.Shift) << shift;
        int rounding = RoundingOf(header.Depth, planes);
        int channels = planes.Channels;
        if (header.Depth == JpegXrDepth.Bit1)
        {
            int limit = planes.IsScaled ? 4 : 1, white = header.IsInverted ? 0 : 1;
            for (int x = 0; x < count; x++) lines[0][x] = lines[0][x] >= limit ? white : 1 - white;
            return;
        }

        if (channels >= 3 && header.Colors is JpegXrColors.Rgb or JpegXrColors.Rgbe)
        {
            channels = 3;
            ToRgb(lines[0], lines[1], lines[2], count, middle + rounding, shift);
            // The names of the packed formats start with the lowest bits: blue. Without the mark in the file the first color is there.
            if (header is { IsRedBlueSwapped: false, Depth: JpegXrDepth.Bit5 or JpegXrDepth.Bit565 or JpegXrDepth.Bit10 }) Swap(lines[0], lines[2], count);
        }
        else if (header.Colors == JpegXrColors.Cmyk && channels == 4) ToCmyk(lines[0], lines[1], lines[2], lines[3], count, middle, rounding, shift);
        else
            for (int channel = 0; channel < channels; channel++)
            {
                int* line = lines[channel];
                for (int x = 0; x < count; x++) line[x] = (line[x] + middle + rounding) >> shift;
            }

        if (header.Colors == JpegXrColors.Rgbe) return;
        for (int channel = 0; channel < channels; channel++) Finish(lines[channel], count, header.Depth, planes, isRedOrBlue: channels > 1 && channel != 1);
    }

    /// <summary>Converts a line of the transparency that is stored together with the colors.</summary>
    public static void ConvertAlpha(JpegXrHeader header, int* line, int count)
    {
        var planes = header.Alpha!;
        int shift = planes.IsScaled ? ScaledBits : 0, bias = (MiddleOf(header.Depth, planes.Shift) << shift) + RoundingOf(header.Depth, planes);
        for (int x = 0; x < count; x++) line[x] = (line[x] + bias) >> shift;
        Finish(line, count, header.Depth, planes, isRedOrBlue: false);
    }

    private static int MiddleOf(JpegXrDepth depth, int cutBits) => depth switch
    {
        JpegXrDepth.Bit5 => 16,
        JpegXrDepth.Bit565 => 32,
        JpegXrDepth.Bit8 => 128,
        JpegXrDepth.Bit10 => 512,
        JpegXrDepth.Bit16 => 32768 >> cutBits,
        JpegXrDepth.Bit32 => int.MinValue >> cutBits,
        _ => 0,
    };

    private static int RoundingOf(JpegXrDepth depth, JpegXrPlanes planes) => !planes.IsScaled ? 0 : depth is JpegXrDepth.Bit16 or JpegXrDepth.Bit32 ? 4 : 3;

    private static void ToRgb(int* first, int* second, int* third, int count, int bias, int shift)
    {
        for (int x = 0; x < count; x++)
        {
            int g = first[x] + bias, r = -second[x], b = third[x];
            g -= r >> 1;
            r -= ((b + 1) >> 1) - g;
            b += r;
            first[x] = r >> shift;
            second[x] = g >> shift;
            third[x] = b >> shift;
        }
    }

    private static void Swap(int* first, int* second, int count)
    {
        for (int x = 0; x < count; x++) (first[x], second[x]) = (second[x], first[x]);
    }

    private static void ToCmyk(int* first, int* second, int* third, int* fourth, int count, int middle, int rounding, int shift)
    {
        for (int x = 0; x < count; x++)
        {
            int m = middle - first[x], c = second[x], y = -third[x], k = fourth[x] + rounding;
            k -= (m + 1) >> 1;
            m -= (c >> 1) - k;
            c -= ((y + 1) >> 1) - m;
            y += c;
            (first[x], second[x], third[x], fourth[x]) = (c >> shift, m >> shift, y >> shift, k >> shift);
        }
    }

    private static void Finish(int* line, int count, JpegXrDepth depth, JpegXrPlanes planes, bool isRedOrBlue)
    {
        int cutBits = planes.Shift, highest = HighestOf(depth);
        switch (depth)
        {
            case JpegXrDepth.Bit565 when isRedOrBlue:
                for (int x = 0; x < count; x++) line[x] = Math.Clamp(line[x] >> 1, 0, 31);
                break;
            case JpegXrDepth.Bit16 when cutBits > 0:
                for (int x = 0; x < count; x++) line[x] = Math.Clamp(line[x] << cutBits, 0, highest);
                break;
            case JpegXrDepth.Signed16:
                for (int x = 0; x < count; x++) line[x] = Math.Clamp(line[x] << cutBits, short.MinValue, short.MaxValue);
                break;
            case JpegXrDepth.Bit32 or JpegXrDepth.Signed32:
                for (int x = 0; x < count; x++) line[x] <<= cutBits;
                break;
            case JpegXrDepth.Half:
                // The numbers are the bits of the floating point number, negative ones count backwards.
                for (int x = 0; x < count; x++)
                {
                    int value = line[x], sign = value >> 31;
                    line[x] = (((value & 0x7FFF) ^ sign) - sign) & 0xFFFF;
                }
                break;
            case JpegXrDepth.Float:
                for (int x = 0; x < count; x++) line[x] = ToFloat(line[x], planes.ExponentBias, cutBits);
                break;
            default:
                for (int x = 0; x < count; x++) line[x] = Math.Clamp(line[x], 0, highest);
                break;
        }
    }

    /// <summary>Makes the bits of a floating point number from a shorter one with its own length of the mantissa and its own exponents.</summary>
    private static int ToFloat(int value, int exponentBias, int mantissaBits)
    {
        const int FloatBits = 23, FloatBias = 127;
        int sign = value >> 31, one = 1 << mantissaBits;
        value = (value ^ sign) - sign;
        int exponent = (int)((uint)value >> mantissaBits), mantissa = value & (one - 1);
        if (exponent == 0) exponent = 1;
        else mantissa |= one;
        exponent += FloatBias - exponentBias;
        while (mantissa < one && exponent > 1 && mantissa > 0)
        {
            exponent--;
            mantissa <<= 1;
        }
        if (mantissa < one) exponent = 0;
        else mantissa ^= one;
        return (sign & int.MinValue) | (exponent << FloatBits) | (mantissa << (FloatBits - mantissaBits));
    }
}
