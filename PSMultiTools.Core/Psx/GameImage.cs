using PSMultiTools.Core.Common;
using PSMultiTools.Core.Discs;

namespace PSMultiTools.Core.Psx;

/// <summary>The disc image of a game: which game it is and in which form hdl_dump has to read it.</summary>
public sealed record GameImage
{
    /// <summary>Decides between CD and DVD only when the disc itself does not tell.</summary>
    private const long LargestCd = 750L << 20;

    /// <summary>File with the data: the image itself, or the BIN file of a CUE sheet.</summary>
    public required string DataFile { get; init; }

    /// <summary>2048 for ISO files, 2352 for raw data.</summary>
    public int SectorSize { get; init; } = DiscImage.SectorSize;

    /// <summary>1 or 2 for raw data.</summary>
    public int TrackMode { get; init; } = 2;

    /// <summary>Size of the data in bytes, 2048 for each sector.</summary>
    public long DataSize { get; init; }

    /// <summary>Title ID such as SLUS-20946, or empty.</summary>
    public string TitleId { get; init; } = "";

    /// <summary>The disc is from a PS2 game. False for PS1.</summary>
    public bool IsPs2 { get; init; }

    public bool IsDvd { get; init; }

    /// <summary>Why hdl_dump cannot write this image, or null.</summary>
    public string? Problem { get; init; }

    /// <summary>Reads ISO, BIN, IMG, CUE, VCD and compressed ISO files.</summary>
    public static GameImage Open(string path)
    {
        using var disc = DiscImage.Open(path);
        var image = new GameImage { DataFile = path, DataSize = disc.Data.Length, TitleId = DiscIds.Read(disc) ?? "", IsPs2 = DiscIds.IsPs2(disc) };
        switch (disc.Format)
        {
            case "ISO": return image with { IsDvd = IsDvdDisc(disc.Data) };
            case "VCD": return image with { Problem = T("This is an image of a PS1 game.") };
            case "BIN" or "CUE": break;
            default: return image with { Problem = T($"hdl_dump cannot read {disc.Format} files. Unpack the image to an ISO file first.") };
        }
        if (disc.Format == "CUE")
        {
            var sheet = CueSheet.Load(path);
            image = image with { DataFile = sheet.Tracks[0].File };
            if (sheet.Tracks.Count > 1) return image with { Problem = T(sheet.Tracks.Count, $"The disc has {sheet.Tracks.Count} track. hdl_dump can only write discs with one track.", $"The disc has {sheet.Tracks.Count} tracks. hdl_dump can only write discs with one track.") };
            if (sheet.Tracks[0].SectorSize == DiscImage.SectorSize) return image;
        }
        using var file = File.OpenRead(image.DataFile);
        var head = file.ReadUpTo(0, 2352 + 12).Bytes;
        return head.Length < 2352 + 12 || !head[..12].SequenceEqual(DiscImage.Sync) || !head[2352..].SequenceEqual(DiscImage.Sync)
            ? image with { Problem = T("hdl_dump cannot read this kind of BIN file. Convert it to an ISO file first.") }
            : image with { SectorSize = 2352, TrackMode = head[15] == 1 ? 1 : 2 };
    }

    /// <summary>
    /// The volume description of CDs has the sign "CD-XA001" where DVDs have zeros. hdl_dump uses the same rule for its command "install".
    /// </summary>
    private static bool IsDvdDisc(Stream data)
    {
        var sign = data.ReadUpTo((16 * DiscImage.SectorSize) + 1024, 8).Bytes;
        return !sign.SequenceEqual("CD-XA001"u8) && (sign.IndexOfAnyExcept((byte)0) < 0 || data.Length > LargestCd);
    }
}
