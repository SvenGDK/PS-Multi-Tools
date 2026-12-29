using System.Runtime.ExceptionServices;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Imaging;

/// <summary>JPEG XR pictures (.jxr, .wdp, .hdp). The PS5 stores its screenshots in this format while the TV shows HDR.</summary>
public static unsafe class JpegXrImage
{
    private const int LargestReduction = 16;

    public static bool IsJpegXr(ReadOnlySpan<byte> data) => JpegXrContainer.IsJpegXr(data);

    /// <summary>Size of the upright picture. The first part of the file is enough when it contains the tags.</summary>
    public static (int Width, int Height) SizeOf(ReadOnlySpan<byte> data)
    {
        try
        {
            return ReadSize(data);
        }
        catch (Exception error) when (Explain(error) is { } explained)
        {
            throw explained;
        }
    }

    private static (int Width, int Height) ReadSize(ReadOnlySpan<byte> data)
    {
        var container = ReadContainer(data);
        var (width, height) = (container.Width, container.Height);
        fixed (byte* start = data)
        {
            try
            {
                var header = new JpegXrHeader(new JpegXrBitReader(start, data.Length), container.ImageOffset, withPackets: false);
                (width, height) = (header.Width, header.Height);
            }
            catch (UserException) when (width > 0 && height > 0)
            {
                Pictures.CheckSize(width, height);
            }
        }
        return container.Orientation > 3 ? (height, width) : (width, height);
    }

    /// <summary>
    /// The upright picture as RGBA with 8 bits for each color, not premultiplied. HDR pictures become ordinary sRGB pictures: only the parts that are brighter than white get darker.
    /// </summary>
    /// <param name="minSize">For previews: the result can be smaller, but its longer side has at least this number of pixels. 0 for the full size.</param>
    public static (int Width, int Height, byte[] Pixels) Decode(ReadOnlySpan<byte> data, int minSize = 0, Operation? operation = null)
    {
        try
        {
            fixed (byte* start = data) return Decode(start, data, minSize, operation ?? Operation.None);
        }
        catch (AggregateException error)
        {
            // Several threads can fail for the same reason.
            var first = error.Flatten().InnerExceptions[0];
            ExceptionDispatchInfo.Throw(Explain(first) ?? first);
            throw;
        }
        catch (Exception error) when (Explain(error) is { } explained)
        {
            throw explained;
        }
    }

    /// <summary>Everything that the parts of the decoder do not check on their own ends here as an error in the file.</summary>
    private static UserException? Explain(Exception error) => error switch
    {
        ArithmeticException or IndexOutOfRangeException or ArgumentException => new(T("The picture is damaged."), error),
        OutOfMemoryException => new(T("The picture is too large to be shown."), error),
        _ => null,
    };

    private static JpegXrContainer ReadContainer(ReadOnlySpan<byte> data) => JpegXrContainer.Read(data) ?? throw new UserException(T("The picture is damaged."));

    private static (int Width, int Height, byte[] Pixels) Decode(byte* start, ReadOnlySpan<byte> data, int minSize, Operation operation)
    {
        var container = ReadContainer(data);
        var header = new JpegXrHeader(new JpegXrBitReader(start, data.Length), container.ImageOffset, withPackets: true);
        CheckColors(header, data.Length);
        int reduction = 1;
        while (minSize > 0 && reduction < LargestReduction && Math.Max(header.Width, header.Height) / (reduction * 2) >= minSize) reduction *= 2;

        // The profile tells if the numbers are HDR colors. Pictures with 10 bits and without a profile only come from HDR programs.
        var profile = data.Slice(container.ProfileOffset, container.ProfileLength);
        bool isPq = profile.IsEmpty ? header.Depth == JpegXrDepth.Bit10 : JpegXrProfile.IsPq(profile);
        var decoder = new JpegXrDecoder(start, data.Length, header, reduction);
        var painter = new JpegXrPainter(header, decoder.Width, decoder.Height, container.Orientation, isPq, container.IsPremultiplied);
        if (container.AlphaOffset > 0 && header.Alpha is null)
        {
            var alphaHeader = new JpegXrHeader(new JpegXrBitReader(start, data.Length), container.AlphaOffset, withPackets: true);
            CheckColors(alphaHeader, data.Length);
            if ((alphaHeader.Width, alphaHeader.Height, alphaHeader.Alpha) != (header.Width, header.Height, null)) throw new UserException(T("The picture is damaged."));
            painter.ReadAlpha(new JpegXrDecoder(start, data.Length, alphaHeader, reduction), alphaHeader, operation);
        }
        decoder.Decode(painter.Paint, operation);
        painter.Finish();
        return (painter.Width, painter.Height, painter.Pixels);
    }

    /// <summary>Refuses colors that nobody uses for pictures, and sizes that cannot be in such a small file.</summary>
    private static void CheckColors(JpegXrHeader header, long length)
    {
        if (header.Colors is JpegXrColors.Yuv420 or JpegXrColors.Yuv422 or JpegXrColors.Yuv444)
        {
            var colors = header.Colors;
            throw new UserException(T($"PS Multi Tools cannot read the JPEG XR format {colors}."));
        }
        // Every macroblock has at least one bit.
        if ((long)header.Columns * header.Rows > length * 8) throw new UserException(T("The file ends too early. It is damaged or incomplete."));
    }
}
