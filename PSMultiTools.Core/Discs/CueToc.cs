using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Discs;

/// <summary>
/// Creates the TOC file that the PS1 emulator of the PS4 needs next to a BIN file. The result is the same as that of cue2toc.
/// </summary>
public static class CueToc
{
    private const int EntrySize = 10;

    /// <summary>TOC of a sheet with one BIN file. Join the tracks first when there are several files.</summary>
    public static byte[] Create(CueSheet sheet)
    {
        string name = Path.GetFileName(sheet.Path);
        if (sheet.Files.Count > 1) throw new UserException(T($"{name} has one BIN file per track. Merge the tracks first."));
        if (sheet.Tracks.All(t => t.Mode != TrackMode.Mode2Raw)) throw new UserException(T($"{name} has no MODE2/2352 track. PS1 discs always have one."));
        long length = ByteSize.OfFile(sheet.Files[0]);
        if (length % 2352 != 0) throw new UserException(T($"The size of {Path.GetFileName(sheet.Files[0])} is not a multiple of 2352 bytes. It is not a raw CD image or it is incomplete."));

        // Without INDEX 00 the gap has no length.
        return Create([.. sheet.Tracks.Select(t => ((long)(t.Pregap > 0 ? t.Start : t.Gap ?? t.Start).Sector, (long)t.Start.Sector))], length / 2352);
    }

    /// <summary>TOC of a disc whose content is put together from several files. Positions count from the start of the first track.</summary>
    /// <param name="tracks">Start of the gap (INDEX 00) and of the track (INDEX 01).</param>
    /// <param name="sectors">Sectors of the disc.</param>
    public static byte[] Create(IReadOnlyList<(long Gap, long Start)> tracks, long sectors)
    {
        byte[] toc = new byte[EntrySize * (3 + tracks.Count)];
        // First track (always 1) and disc type (CD-XA), number of the last track, end of the disc.
        (toc[0], toc[2], toc[7], toc[8]) = (0x41, 0xA0, 0x01, 0x20);
        (toc[10], toc[12], toc[17]) = (0x01, 0xA1, Msf.ToBcd(tracks.Count));
        (toc[20], toc[22]) = (0x01, 0xA2);
        WritePosition(toc.AsSpan(27), sectors);
        for (int i = 0; i < tracks.Count; i++)
        {
            var entry = toc.AsSpan(EntrySize * (3 + i), EntrySize);
            entry[0] = (byte)(i == 0 ? 0x41 : 0x01);
            entry[2] = Msf.ToBcd(i + 1);
            if (i == 0) { Msf.WriteBcd(entry[7..], Msf.LeadIn); continue; }
            WritePosition(entry[3..], tracks[i].Gap);
            WritePosition(entry[7..], tracks[i].Start);
        }
        return toc;
    }

    /// <summary>Writes a position on the disc. A full second is written as frame 75 of the second before, as the PSIO tools do it.</summary>
    private static void WritePosition(Span<byte> target, long sector)
    {
        sector += Msf.LeadIn;
        long frame = sector % Msf.PerSecond;
        if (frame == 0) sector--;
        Msf.WriteBcd(target, sector);
        if (frame == 0) target[2] = 0x75;
    }
}
