using System.Globalization;
using System.Text;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Discs;

namespace PSMultiTools.Core.Classics;

/// <summary>
/// A PS1 disc as the emulator needs it: one BIN file with all tracks and a table of contents. Several track files are joined while the package is written,
/// and gaps that a sheet only describes (PREGAP) are filled with silence, so every track is at its place on the disc.
/// </summary>
public sealed class Ps1Disc
{
    private const int SectorSize = 2352;
    private readonly List<StreamPart> parts = [];

    private Ps1Disc(string path, byte[] toc, string cueSheet) => (Path, Toc, CueSheet) = (path, toc, cueSheet);

    /// <summary>The file the user has chosen.</summary>
    public string Path { get; }

    /// <summary>Number of tracks.</summary>
    public int Tracks { get; private init; }

    public long Size { get; private init; }

    /// <summary>The BIN file, or null when the content is put together from several parts.</summary>
    public string? SingleFile { get; private init; }

    /// <summary>Table of contents in the format of the emulator.</summary>
    public byte[] Toc { get; }

    /// <summary>A sheet for the joined file.</summary>
    public string CueSheet { get; }

    /// <summary>Opens a CUE sheet, or a BIN file with or without a sheet.</summary>
    /// <param name="path">CUE sheet or BIN file.</param>
    /// <param name="name">Name of the BIN file in the package, for the new sheet.</param>
    public static Ps1Disc Open(string path, string name)
    {
        string? cue = FileNames.HasExtension(path, ".cue") ? path : Discs.CueSheet.FindFor(path);
        return cue is null ? FromImage(path, name) : FromSheet(Discs.CueSheet.Load(cue), path, name);
    }

    public Stream OpenRead() => SingleFile is { } file ? new FileStream(file, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 16, FileOptions.SequentialScan) : new JoinedStream(parts);

    /// <summary>A BIN file without sheet can only be a disc with one track.</summary>
    private static Ps1Disc FromImage(string path, string name)
    {
        long size = ByteSize.OfFile(path);
        CheckSize(path, size);
        using (var file = File.OpenRead(path))
        {
            var head = file.ReadUpTo(0, 16).Bytes;
            if (head.Length < 16 || head[0] != 0 || head[11] != 0 || head[1..11].IndexOfAnyExcept((byte)0xFF) >= 0) throw NotRaw(path);
        }
        return new Ps1Disc(path, CueToc.Create([(0, 0)], size / SectorSize), $"FILE \"{name}\" BINARY\r\n  TRACK 01 MODE2/2352\r\n    INDEX 01 00:00:00\r\n") { Tracks = 1, Size = size, SingleFile = path };
    }

    private static Ps1Disc FromSheet(CueSheet sheet, string path, string name)
    {
        if (sheet.Tracks.Any(t => t.FileType != CueFileType.Binary || t.SectorSize != SectorSize) || sheet.Tracks[0].IsAudio) throw NotRaw(path);
        foreach (string file in sheet.Files) CheckSize(file, ByteSize.OfFile(file));

        var parts = new List<StreamPart>();
        string current = sheet.Files[0];
        long sectors = 0, done = 0;
        foreach (var index in sheet.Tracks.SelectMany(t => t.Indexes))
        {
            if (index.File != current) { CopyUntil(SectorsOf(current)); (current, done) = (index.File, 0); }
            CopyUntil(index.Sector);
            AddSilence(index.DiscSector - sectors);
        }
        CopyUntil(SectorsOf(current));
        AddSilence(sheet.Tracks[^1].Postgap);

        var text = new StringBuilder($"FILE \"{name}\" BINARY\r\n");
        var positions = new List<(long Gap, long Start)>();
        foreach (var track in sheet.Tracks)
        {
            long start = track.StartSector, gap = track == sheet.Tracks[0] ? start : track.Pregap > 0 ? start - track.Pregap : track.Gap?.DiscSector ?? start;
            positions.Add((gap, start));
            text.Append(CultureInfo.InvariantCulture, $"  TRACK {track.Number:00} {track.ModeText}\r\n");
            if (gap < start) text.Append(CultureInfo.InvariantCulture, $"    INDEX 00 {Msf.Format(gap)}\r\n");
            text.Append(CultureInfo.InvariantCulture, $"    INDEX 01 {Msf.Format(start)}\r\n");
        }
        // One piece means that the package can take the file itself.
        var disc = new Ps1Disc(path, CueToc.Create(positions, sectors), text.ToString()) { Tracks = sheet.Tracks.Count, Size = sectors * SectorSize, SingleFile = sheet.Files.Count == 1 && parts.All(p => p.File is not null) ? sheet.Files[0] : null };
        disc.parts.AddRange(parts);
        return disc;

        void CopyUntil(long sector)
        {
            if (sector > done) parts.Add(StreamPart.FromFile(current, done * SectorSize, (sector - done) * SectorSize));
            sectors += sector - done;
            done = sector;
        }

        void AddSilence(long count)
        {
            if (count > 0) parts.Add(StreamPart.Zeros(count * SectorSize));
            sectors += count;
        }

        static long SectorsOf(string file) => ByteSize.OfFile(file) / SectorSize;
    }

    private static void CheckSize(string path, long size)
    {
        if (size == 0 || size % SectorSize != 0) throw new UserException(T($"The size of {System.IO.Path.GetFileName(path)} is not a multiple of {SectorSize} bytes. It is not a raw CD image or it is incomplete."));
    }

    private static UserException NotRaw(string path) => new(T($"{System.IO.Path.GetFileName(path)} is not a raw PS1 image. The emulator needs BIN files with 2352 bytes per sector and a data track at the start."));
}
