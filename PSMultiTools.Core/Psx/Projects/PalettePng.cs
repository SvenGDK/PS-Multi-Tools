using System.Buffers.Binary;
using System.IO.Compression;
using PSMultiTools.Core.Common;
using SkiaSharp;

namespace PSMultiTools.Core.Psx.Projects;

/// <summary>
/// Writes pictures as PNG with a palette of at most 256 colors, which is the small form the menu of the PSX expects. SkiaSharp only
/// writes full colors.
/// </summary>
public static class PalettePng
{
    private const int MaxColors = 256;
    private const int Rounds = 4;

    /// <summary>One color of the picture with the number of its pixels.</summary>
    private struct Shade
    {
        public uint Color;
        public int Count;

        public readonly int Channel(int index) => (int)(Color >> (index * 8)) & 0xFF;
    }

    /// <param name="bitmap">Any bitmap. Transparent pixels stay transparent.</param>
    public static byte[] Encode(SKBitmap bitmap)
    {
        uint[] pixels = ReadPixels(bitmap);
        var shades = pixels.CountBy(p => p).Select(p => new Shade { Color = p.Key, Count = p.Value }).ToArray();
        bool exact = shades.Length <= MaxColors;
        uint[] palette = exact ? [.. shades.Select(s => s.Color)] : Reduce(shades);
        // Transparent colors first: the table with the transparency can end after them.
        Array.Sort(palette, (a, b) => (a >> 24).CompareTo(b >> 24));
        return Write(bitmap.Width, bitmap.Height, palette, exact ? Map(pixels, palette) : Dither(pixels, bitmap.Width, palette));
    }

    /// <summary>Pixels as R, G, B, A from the lowest byte up, with plain alpha.</summary>
    private static uint[] ReadPixels(SKBitmap bitmap)
    {
        uint[] pixels = new uint[bitmap.Width * bitmap.Height];
        unsafe
        {
            fixed (uint* target = pixels)
                if (!bitmap.PeekPixels().ReadPixels(new SKImageInfo(bitmap.Width, bitmap.Height, SKColorType.Rgba8888, SKAlphaType.Unpremul), (nint)target, bitmap.Width * 4)) throw new UserException(T("The picture could not be converted."));
        }
        for (int i = 0; i < pixels.Length; i++) if (pixels[i] >> 24 == 0) pixels[i] = 0;
        return pixels;
    }

    /// <summary>Splits the colors into groups of similar ones and improves the averages in some rounds.</summary>
    private static uint[] Reduce(Shade[] shades)
    {
        var boxes = new List<(int Start, int Length)> { (0, shades.Length) };
        while (boxes.Count < MaxColors)
        {
            int best = -1, channel = 0;
            double bestSpread = 0;
            for (int i = 0; i < boxes.Count; i++)
            {
                if (boxes[i].Length < 2) continue;
                var (spread, widest) = Spread(shades.AsSpan(boxes[i].Start, boxes[i].Length));
                if (spread > bestSpread) (best, bestSpread, channel) = (i, spread, widest);
            }
            if (best < 0) break;
            var (start, length) = boxes[best];
            var part = shades.AsSpan(start, length);
            part.Sort((a, b) => a.Channel(channel).CompareTo(b.Channel(channel)));
            int cut = Middle(part, channel);
            boxes[best] = (start, cut);
            boxes.Add((start + cut, length - cut));
        }

        uint[] palette = [.. boxes.Select(b => Average(shades.AsSpan(b.Start, b.Length)))];
        for (int round = 0; round < Rounds; round++)
        {
            long[] sums = new long[palette.Length * 5];
            foreach (var shade in shades)
            {
                int index = Nearest(palette, shade.Channel(0), shade.Channel(1), shade.Channel(2), shade.Channel(3));
                for (int c = 0; c < 4; c++) sums[(index * 5) + c] += (long)shade.Channel(c) * shade.Count;
                sums[(index * 5) + 4] += shade.Count;
            }
            for (int i = 0; i < palette.Length; i++)
                if (sums[(i * 5) + 4] is > 0 and var count) palette[i] = Pack(sums[i * 5] / count, sums[(i * 5) + 1] / count, sums[(i * 5) + 2] / count, sums[(i * 5) + 3] / count);
        }
        return [.. palette.Distinct()];
    }

    /// <summary>How different the colors of a group are, and in which channel most.</summary>
    private static (double Spread, int Channel) Spread(ReadOnlySpan<Shade> part)
    {
        double worst = 0;
        int channel = 0;
        for (int c = 0; c < 4; c++)
        {
            double sum = 0, squares = 0, count = 0;
            foreach (var shade in part) { double v = shade.Channel(c); sum += v * shade.Count; squares += v * v * shade.Count; count += shade.Count; }
            double spread = squares - (sum * sum / count);
            if (spread > worst) (worst, channel) = (spread, c);
        }
        return (worst, channel);
    }

    /// <summary>Cuts at the average value, so both sides are not empty.</summary>
    private static int Middle(ReadOnlySpan<Shade> sorted, int channel)
    {
        double sum = 0, count = 0;
        foreach (var shade in sorted) { sum += (double)shade.Channel(channel) * shade.Count; count += shade.Count; }
        int cut = 1;
        while (cut < sorted.Length - 1 && sorted[cut].Channel(channel) <= sum / count) cut++;
        return cut;
    }

    private static uint Average(ReadOnlySpan<Shade> part)
    {
        long r = 0, g = 0, b = 0, a = 0, count = 0;
        foreach (var shade in part) { r += (long)shade.Channel(0) * shade.Count; g += (long)shade.Channel(1) * shade.Count; b += (long)shade.Channel(2) * shade.Count; a += (long)shade.Channel(3) * shade.Count; count += shade.Count; }
        return Pack(r / count, g / count, b / count, a / count);
    }

    private static uint Pack(long r, long g, long b, long a) => (uint)(r | (g << 8) | (b << 16) | (a << 24));

    private static int Nearest(uint[] palette, int r, int g, int b, int a)
    {
        int best = 0, bestError = int.MaxValue;
        for (int i = 0; i < palette.Length; i++)
        {
            uint p = palette[i];
            int dr = (int)(p & 0xFF) - r, dg = (int)((p >> 8) & 0xFF) - g, db = (int)((p >> 16) & 0xFF) - b, da = (int)(p >> 24) - a;
            int error = (dr * dr) + (dg * dg) + (db * db) + (da * da);
            if (error < bestError) (best, bestError) = (i, error);
        }
        return best;
    }

    private static byte[] Map(uint[] pixels, uint[] palette)
    {
        var index = new Dictionary<uint, byte>();
        for (int i = 0; i < palette.Length; i++) index[palette[i]] = (byte)i;
        return [.. pixels.Select(p => index[p])];
    }

    /// <summary>Passes the error of each pixel on to its neighbours (Floyd and Steinberg), so color gradients stay smooth.</summary>
    private static byte[] Dither(uint[] pixels, int width, uint[] palette)
    {
        byte[] result = new byte[pixels.Length];
        int[] line = new int[(width + 2) * 4], next = new int[line.Length];
        var known = new Dictionary<uint, byte>();
        Span<int> wanted = stackalloc int[4];
        for (int y = 0; y * width < pixels.Length; y++)
        {
            for (int x = 0; x < width; x++)
            {
                uint pixel = pixels[(y * width) + x];
                int at = (x + 1) * 4;
                // Fully transparent and opaque pixels keep their alpha value.
                for (int c = 0; c < 4; c++) wanted[c] = Math.Clamp((int)((pixel >> (c * 8)) & 0xFF) + (c == 3 && pixel >> 24 is 0 or 255 ? 0 : line[at + c] / 16), 0, 255);
                uint key = Pack(wanted[0], wanted[1], wanted[2], wanted[3]);
                if (!known.TryGetValue(key, out byte index)) known[key] = index = (byte)Nearest(palette, wanted[0], wanted[1], wanted[2], wanted[3]);
                result[(y * width) + x] = index;
                for (int c = 0; c < 4; c++)
                {
                    int error = wanted[c] - (int)((palette[index] >> (c * 8)) & 0xFF);
                    line[at + 4 + c] += error * 7;
                    next[at - 4 + c] += error * 3;
                    next[at + c] += error * 5;
                    next[at + 4 + c] += error;
                }
            }
            (line, next) = (next, line);
            Array.Clear(next);
        }
        return result;
    }

    private static byte[] Write(int width, int height, uint[] palette, byte[] indexes)
    {
        using var png = new MemoryStream();
        png.Write([0x89, (byte)'P', (byte)'N', (byte)'G', 0x0D, 0x0A, 0x1A, 0x0A]);
        byte[] head = new byte[13];
        BinaryPrimitives.WriteInt32BigEndian(head, width);
        BinaryPrimitives.WriteInt32BigEndian(head.AsSpan(4), height);
        (head[8], head[9]) = (8, 3);
        Chunk(png, "IHDR"u8, head);
        Chunk(png, "PLTE"u8, [.. palette.SelectMany(p => (byte[])[(byte)p, (byte)(p >> 8), (byte)(p >> 16)])]);
        if (palette[0] >> 24 != 255) Chunk(png, "tRNS"u8, [.. palette.Select(p => (byte)(p >> 24)).TakeWhile(a => a != 255)]);

        using var packed = new MemoryStream();
        using (var zlib = new ZLibStream(packed, CompressionLevel.SmallestSize, leaveOpen: true))
            for (int y = 0; y < height; y++) { zlib.WriteByte(0); zlib.Write(indexes, y * width, width); }
        Chunk(png, "IDAT"u8, packed.ToArray());
        Chunk(png, "IEND"u8, []);
        return png.ToArray();
    }

    private static void Chunk(MemoryStream png, ReadOnlySpan<byte> type, byte[] data)
    {
        Span<byte> number = stackalloc byte[4];
        BinaryPrimitives.WriteInt32BigEndian(number, data.Length);
        png.Write(number);
        byte[] content = [.. type, .. data];
        png.Write(content);
        BinaryPrimitives.WriteUInt32BigEndian(number, Checksums.Crc32(content));
        png.Write(number);
    }
}
