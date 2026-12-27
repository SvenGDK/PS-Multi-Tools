using System.Buffers.Binary;
using System.Numerics;
using System.Runtime.InteropServices;
using BCnEncoder.Decoder;
using BCnEncoder.Shared;
using LibProsperoPkg.PKG;
using PSMultiTools.Core.Common;
using SkiaSharp;

namespace PSMultiTools.Core.Imaging;

/// <summary>DDS textures: BC1 to BC7 and the common formats without compression. Only the first and largest picture of a file is read.</summary>
public static class DdsImage
{
    private const int HeaderSize = 128;
    private const int ExtendedHeaderSize = 148;

    /// <summary>Pixel layout: bits per pixel and the masks of red, green, blue and alpha. Grey formats use one mask for all colors.</summary>
    private readonly record struct Masks(int Bits, uint Red, uint Green, uint Blue, uint Alpha);

    private readonly record struct Header(int Width, int Height, int DataOffset, int Pitch, CompressionFormat Format, Masks? Raw);

    public static bool IsDds(ReadOnlySpan<byte> data) => data.Length >= HeaderSize && data.StartsWith("DDS "u8);

    public static (int Width, int Height) SizeOf(ReadOnlySpan<byte> dds)
    {
        var header = ReadHeader(dds);
        return (header.Width, header.Height);
    }

    /// <summary>The picture as PNG.</summary>
    public static byte[] ToPng(ReadOnlySpan<byte> dds)
    {
        using var bitmap = Decode(dds);
        return Pictures.Encode(bitmap);
    }

    /// <summary>
    /// Any readable picture as DDS in the format the PS5 uses for icon0.dds (512 x 512) and pic0.dds (3840 x 2160): BC7 without smaller copies.
    /// </summary>
    public static byte[] FromPicture(ReadOnlySpan<byte> picture, int width, int height)
    {
        using var source = Pictures.Decode(picture);
        using var sized = Pictures.Resize(source, width, height, PictureMode.Stretch, withoutTransparency: false);
        byte[] pixels = new byte[checked(width * height * 4)];
        unsafe
        {
            fixed (byte* target = pixels)
                if (!sized.PeekPixels().ReadPixels(new SKImageInfo(width, height, SKColorType.Rgba8888, SKAlphaType.Unpremul), (nint)target, width * 4))
                    throw new UserException(T("The picture could not be converted."));
        }
        return ProsperoDdsEncoder.EncodeRgbaToDds(pixels, width, height);
    }

    internal static SKBitmap Decode(ReadOnlySpan<byte> dds)
    {
        var header = ReadHeader(dds);
        var data = dds[header.DataOffset..];
        byte[] pixels = header.Raw is { } masks ? ReadPlain(data, header, masks) : ReadBlocks(data, header);

        var bitmap = new SKBitmap(new SKImageInfo(header.Width, header.Height, SKColorType.Rgba8888, HasAlpha(pixels) ? SKAlphaType.Premul : SKAlphaType.Opaque));
        unsafe
        {
            fixed (byte* source = pixels)
            {
                using var plain = new SKPixmap(new SKImageInfo(header.Width, header.Height, SKColorType.Rgba8888,
                    bitmap.AlphaType == SKAlphaType.Opaque ? SKAlphaType.Opaque : SKAlphaType.Unpremul), (nint)source, header.Width * 4);
                if (!plain.ReadPixels(bitmap.Info, bitmap.GetPixels(), bitmap.RowBytes)) { bitmap.Dispose(); throw new UserException(T("The DDS picture could not be converted.")); }
            }
        }
        return bitmap;
    }

    private static bool HasAlpha(ReadOnlySpan<byte> pixels)
    {
        for (int i = 3; i < pixels.Length; i += 4) if (pixels[i] != 255) return true;
        return false;
    }

    private static byte[] ReadBlocks(ReadOnlySpan<byte> data, Header header)
    {
        int blockSize = header.Format is CompressionFormat.Bc1WithAlpha or CompressionFormat.Bc4 ? 8 : 16;
        long size = (long)((header.Width + 3) / 4) * ((header.Height + 3) / 4) * blockSize;
        if (data.Length < size) throw new UserException(T("The DDS picture is incomplete."));
        byte[] blocks = data[..(int)size].ToArray();
        var decoder = new BcDecoder();
        byte[] pixels = new byte[checked(header.Width * header.Height * 4)];

        if (header.Format is CompressionFormat.Bc6U or CompressionFormat.Bc6S)
        {
            var light = decoder.DecodeRawHdr(blocks, header.Width, header.Height, header.Format);
            for (int i = 0; i < light.Length; i++)
                (pixels[i * 4], pixels[(i * 4) + 1], pixels[(i * 4) + 2], pixels[(i * 4) + 3]) = (Gamma(light[i].r), Gamma(light[i].g), Gamma(light[i].b), 255);
            return pixels;
        }

        MemoryMarshal.AsBytes<ColorRgba32>(decoder.DecodeRaw(blocks, header.Width, header.Height, header.Format)).CopyTo(pixels);
        if (header.Format == CompressionFormat.Bc4)
            for (int i = 0; i < pixels.Length; i += 4) pixels[i + 1] = pixels[i + 2] = pixels[i];
        if (header.Format == CompressionFormat.Bc5)
            for (int i = 0; i < pixels.Length; i += 4) pixels[i + 2] = ThirdDirection(pixels[i], pixels[i + 1]);
        return pixels;
    }

    private static byte Gamma(float light) => (byte)Math.Clamp(MathF.Round(255 * MathF.Pow(Math.Clamp(light, 0, 1), 1 / 2.2f)), 0, 255);

    /// <summary>BC5 stores two directions of a surface, the third one follows from them.</summary>
    private static byte ThirdDirection(byte red, byte green)
    {
        float x = (red / 127.5f) - 1, y = (green / 127.5f) - 1;
        return (byte)Math.Clamp(MathF.Round((MathF.Sqrt(Math.Max(0, 1 - (x * x) - (y * y))) + 1) * 127.5f), 0, 255);
    }

    private static byte[] ReadPlain(ReadOnlySpan<byte> data, Header header, Masks masks)
    {
        int bytes = masks.Bits / 8, line = header.Width * bytes;
        int pitch = header.Pitch >= line && (long)header.Pitch * header.Height <= data.Length ? header.Pitch : line;
        if (((long)pitch * (header.Height - 1)) + line > data.Length) throw new UserException(T("The DDS picture is incomplete."));
        byte[] pixels = new byte[checked(header.Width * header.Height * 4)];
        for (int y = 0, at = 0; y < header.Height; y++)
        {
            var row = data.Slice(y * pitch, line);
            for (int x = 0; x < header.Width; x++, at += 4)
            {
                uint value = bytes switch { 1 => row[x], 2 => BinaryPrimitives.ReadUInt16LittleEndian(row[(x * 2)..]),
                    3 => row[x * 3] | ((uint)row[(x * 3) + 1] << 8) | ((uint)row[(x * 3) + 2] << 16), _ => BinaryPrimitives.ReadUInt32LittleEndian(row[(x * 4)..]) };
                (pixels[at], pixels[at + 1], pixels[at + 2], pixels[at + 3]) = (Channel(value, masks.Red, 0), Channel(value, masks.Green, 0), Channel(value, masks.Blue, 0),
                    Channel(value, masks.Alpha, 255));
            }
        }
        return pixels;
    }

    /// <summary>Cuts out one color and scales it to 0 to 255.</summary>
    private static byte Channel(uint value, uint mask, byte missing)
    {
        if (mask == 0) return missing;
        int shift = BitOperations.TrailingZeroCount(mask);
        ulong highest = mask >> shift;
        return (byte)((((value & mask) >> shift) * 255UL + (highest / 2)) / highest);
    }

    private static Header ReadHeader(ReadOnlySpan<byte> dds)
    {
        if (!IsDds(dds)) throw new UserException(T("This is not a DDS picture."));
        uint flags = dds.U32Le(8), pixelFlags = dds.U32Le(0x50), code = dds.U32Le(0x54);
        long height = dds.U32Le(0x0C), width = dds.U32Le(0x10);
        Pictures.CheckSize(width, height);
        int pitch = (flags & 0x8) != 0 && dds.U32Le(0x14) is <= int.MaxValue and var p ? (int)p : 0;
        Header Result(int offset, CompressionFormat format, Masks? raw = null) => new((int)width, (int)height, offset, pitch, format, raw);

        if ((pixelFlags & 0x4) == 0)
        {
            var masks = new Masks((int)dds.U32Le(0x58), dds.U32Le(0x5C), dds.U32Le(0x60), dds.U32Le(0x64), (pixelFlags & 0x3) != 0 ? dds.U32Le(0x68) : 0);
            // Grey pictures use only the red mask.
            if ((pixelFlags & 0x20000) != 0) masks = masks with { Green = masks.Red, Blue = masks.Red };
            if (masks.Bits is not (8 or 16 or 24 or 32)) throw new UserException(T($"DDS pictures with {masks.Bits} bits per pixel cannot be read."));
            return Result(HeaderSize, CompressionFormat.Unknown, masks);
        }

        string name = System.Text.Encoding.ASCII.GetString(dds.Slice(0x54, 4));
        switch (name)
        {
            case "DXT1": return Result(HeaderSize, CompressionFormat.Bc1WithAlpha);
            case "DXT2" or "DXT3": return Result(HeaderSize, CompressionFormat.Bc2);
            case "DXT4" or "DXT5": return Result(HeaderSize, CompressionFormat.Bc3);
            case "ATI1" or "BC4U": return Result(HeaderSize, CompressionFormat.Bc4);
            case "ATI2" or "BC5U": return Result(HeaderSize, CompressionFormat.Bc5);
            case "DX10" when dds.Length >= ExtendedHeaderSize: break;
            default: throw new UserException(T($"The DDS format {(name.All(c => c is > ' ' and < '\x7F') ? name : code.ToString(System.Globalization.CultureInfo.InvariantCulture))} cannot be read."));
        }

        uint format = dds.U32Le(0x80);
        return format switch
        {
            >= 70 and <= 72 => Result(ExtendedHeaderSize, CompressionFormat.Bc1WithAlpha),
            >= 73 and <= 75 => Result(ExtendedHeaderSize, CompressionFormat.Bc2),
            >= 76 and <= 78 => Result(ExtendedHeaderSize, CompressionFormat.Bc3),
            79 or 80 => Result(ExtendedHeaderSize, CompressionFormat.Bc4),
            82 or 83 => Result(ExtendedHeaderSize, CompressionFormat.Bc5),
            94 or 95 => Result(ExtendedHeaderSize, CompressionFormat.Bc6U),
            96 => Result(ExtendedHeaderSize, CompressionFormat.Bc6S),
            >= 97 and <= 99 => Result(ExtendedHeaderSize, CompressionFormat.Bc7),
            >= 27 and <= 30 => Raw(32, 0xFF, 0xFF00, 0xFF0000, 0xFF000000),
            87 or 90 or 91 => Raw(32, 0xFF0000, 0xFF00, 0xFF, 0xFF000000),
            88 or 92 or 93 => Raw(32, 0xFF0000, 0xFF00, 0xFF, 0),
            24 => Raw(32, 0x3FF, 0xFFC00, 0x3FF00000, 0xC0000000),
            61 => Raw(8, 0xFF, 0xFF, 0xFF, 0),
            65 => Raw(8, 0, 0, 0, 0xFF),
            49 => Raw(16, 0xFF, 0xFF00, 0, 0),
            85 => Raw(16, 0xF800, 0x7E0, 0x1F, 0),
            86 => Raw(16, 0x7C00, 0x3E0, 0x1F, 0x8000),
            115 => Raw(16, 0xF00, 0xF0, 0xF, 0xF000),
            _ => throw new UserException(T($"The DDS format {format} cannot be read.")),
        };

        Header Raw(int bits, uint red, uint green, uint blue, uint alpha) => Result(ExtendedHeaderSize, CompressionFormat.Unknown, new Masks(bits, red, green, blue, alpha));
    }
}
