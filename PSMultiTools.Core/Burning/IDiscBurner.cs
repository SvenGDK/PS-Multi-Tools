using PSMultiTools.Core.Common;
using PSMultiTools.Core.Formats;

namespace PSMultiTools.Core.Burning;

/// <summary>Access to optical drives. Every operating system has its own class, tests use a stand-in.</summary>
public interface IDiscBurner
{
    Task<IReadOnlyList<DiscDrive>> ListDrivesAsync(CancellationToken token);

    /// <summary>Reads what kind of disc is in the drive.</summary>
    Task<DiscMedia> ReadMediaAsync(DiscDrive drive, CancellationToken token);

    /// <summary>Burns an image.</summary>
    /// <param name="media">The disc as it was read right before. When it has content, this content is lost.</param>
    Task BurnAsync(DiscDrive drive, DiscMedia media, BurnJob job, Operation operation);

    /// <summary>Erases a rewritable disc.</summary>
    /// <param name="complete">Overwrites everything, which can take an hour. Otherwise only the start, so the disc counts as empty.</param>
    Task EraseAsync(DiscDrive drive, bool complete, Operation operation);

    Task EjectAsync(DiscDrive drive, CancellationToken token);
}

/// <summary>Chooses the class for this system and checks images before anything is written.</summary>
public static class DiscBurner
{
    /// <summary>The burning service of this system, or null when there is none.</summary>
    public static IDiscBurner? ForThisSystem() => OperatingSystem.IsWindows() ? new ImapiBurner() : OperatingSystem.IsMacOS() ? new HdiutilBurner()
        : OperatingSystem.IsLinux() || OperatingSystem.IsFreeBSD() ? new XorrisoBurner() : null;

    /// <summary>Says why an image cannot be burned at all, or null.</summary>
    public static string? CheckImage(string image)
    {
        var file = new FileInfo(image);
        if (!file.Exists) return T("This file does not exist.");
        var kind = FileInspector.Identify(image);
        if (kind is FileKind.CompressedIso) return T("This image is compressed. Convert it to ISO first.");
        if (kind is FileKind.RawImage or FileKind.Cue) return T("This is a CD image with raw sectors (BIN and CUE). Only ISO images can be burned.");
        return file.Size == 0 || file.Size % MediaTypes.SectorSize != 0 ? T($"This is not an ISO image. Its size has to be a multiple of {MediaTypes.SectorSize} bytes.") : null;
    }

    /// <summary>Usual discs with their size in sectors.</summary>
    private static readonly (long Sectors, string Name)[] Discs =
    [
        (360_000, "CD"), (2_295_104, "DVD"), (4_171_712, Mark("DVD with two layers")), (12_219_392, Mark("Blu-ray disc with 25 GB")),
        (24_438_784, Mark("Blu-ray disc with 50 GB")), (48_878_592, Mark("Blu-ray disc with 100 GB")), (62_500_864, Mark("Blu-ray disc with 128 GB")),
    ];

    /// <summary>The smallest usual disc an image fits on, for example "DVD with two layers". Null when it is too large for all of them.</summary>
    public static string? SmallestDisc(long imageSize) => Discs.FirstOrDefault(d => d.Sectors * MediaTypes.SectorSize >= imageSize).Name is { } name ? T(name) : null;

    /// <summary>Says why an image of this size cannot be burned on a disc, or null.</summary>
    public static string? CheckDisc(long imageSize, DiscMedia media)
    {
        if (!media.IsPresent) return T("There is no disc in the drive.");
        if (media.Problem is { } problem) return problem;
        if (!media.IsBlank && !media.IsRewritable) return T($"This {media.Type} disc has content and cannot be written again. Insert an empty disc.");
        return media.Space > 0 && imageSize > media.Space ? T($"The image is too large for the disc. It has {ByteSize.Format(imageSize)}, but the disc has only {ByteSize.Format(media.Space)}.") : null;
    }

    /// <summary>Compares a disc with its image. Stops with the position of the first difference.</summary>
    /// <param name="disc">Content of the disc from the first sector.</param>
    internal static void Compare(Stream disc, Stream image, Operation operation)
    {
        const int Block = 256 * MediaTypes.SectorSize;
        byte[] expected = new byte[Block], found = new byte[Block];
        long total = image.Length;
        operation.Report(0, total, T("Checking the disc"));
        for (long done = 0; done < total;)
        {
            int count = (int)Math.Min(Block, total - done);
            image.ReadExactly(expected, 0, count);
            int read = disc.ReadAtLeast(found.AsSpan(0, count), count, throwOnEndOfStream: false), same = expected.AsSpan(0, count).CommonPrefixLength(found.AsSpan(0, read));
            if (same < count)
            {
                long sector = (done + same) / MediaTypes.SectorSize;
                throw new UserException(same == read ? T($"The disc can only be read up to sector {sector}. Burn another disc at a lower speed.") : T($"The disc differs from the image at sector {sector}. Burn another disc at a lower speed."));
            }
            operation.Report(done += count, total);
        }
    }
}
