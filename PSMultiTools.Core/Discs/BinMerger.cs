using System.Globalization;
using System.Text;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Discs;

/// <summary>Joins the BIN files of a dump into one file, or splits it into one file per track.</summary>
public static class BinMerger
{
    private static string SameNames => T("The new files would have the same names as the source files. Choose another name or folder.");

    /// <summary>Writes one BIN file with a new CUE sheet. The result is the same as that of binmerge.</summary>
    /// <param name="sheet">Sheet with one or several BIN files.</param>
    /// <param name="targetCue">Path of the new sheet. The BIN file gets the same name.</param>
    /// <param name="operation">Progress and cancellation.</param>
    /// <returns>Path of the new BIN file.</returns>
    public static string Merge(CueSheet sheet, string targetCue, Operation operation)
    {
        Check(sheet);
        string targetBin = Path.ChangeExtension(targetCue, ".bin");
        if (sheet.AllFiles.Any(f => f.Equals(targetBin, StringComparison.OrdinalIgnoreCase) || f.Equals(targetCue, StringComparison.OrdinalIgnoreCase))) throw new UserException(SameNames);

        int sectorSize = sheet.Tracks[0].SectorSize;
        var starts = new Dictionary<string, long>(StringComparer.OrdinalIgnoreCase);
        long total = 0, done = 0;
        foreach (string file in sheet.Files)
        {
            starts[file] = total / sectorSize;
            long length = ByteSize.OfFile(file);
            if (length % sectorSize != 0 && file != sheet.Files[^1])
                throw new UserException(T($"The size of {Path.GetFileName(file)} is not a multiple of {sectorSize} bytes. The file is incomplete."));
            total += length;
        }
        var text = new StringBuilder($"FILE \"{Path.GetFileName(targetBin)}\" BINARY\r\n");
        foreach (var track in sheet.Tracks) AppendTrack(text, track, index => starts[index.File] + index.Sector);

        using var output = new OutputFile(targetBin, total);
        foreach (string file in sheet.Files)
        {
            using var input = new FileStream(file, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 20, FileOptions.SequentialScan);
            input.CopyBytesTo(output.Stream, input.Length, operation, done, total, T($"Adding {Path.GetFileName(file)}"));
            done += input.Length;
        }
        output.Commit();
        OutputFile.WriteAllText(targetCue, text.ToString());
        return targetBin;
    }

    /// <summary>Writes one BIN file per track with a new CUE sheet, named as in the Redump database.</summary>
    /// <returns>Paths of the new BIN files.</returns>
    public static IReadOnlyList<string> Split(CueSheet sheet, string targetCue, Operation operation)
    {
        Check(sheet);
        if (sheet.Files.Count > 1) throw new UserException(T($"{Path.GetFileName(sheet.Path)} already has one file per track."));
        string folder = Path.GetDirectoryName(Path.GetFullPath(targetCue))!, stem = Path.GetFileNameWithoutExtension(targetCue);
        var names = sheet.Tracks.Select(t => TrackFileName(stem, t.Number, sheet.Tracks.Count)).ToList();
        if (names.Any(n => sheet.Files.Contains(Path.Combine(folder, n), StringComparer.OrdinalIgnoreCase))) throw new UserException(SameNames);

        var text = new StringBuilder();
        var written = new List<string>();
        using var input = new FileStream(sheet.Files[0], FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 20, FileOptions.SequentialScan);
        for (int i = 0; i < sheet.Tracks.Count; i++)
        {
            var track = sheet.Tracks[i];
            int first = track.Indexes[0].Sector;
            long start = track.Offset - ((long)(track.Start.Sector - first) * track.SectorSize);
            // The last track takes everything up to the end of the file.
            long length = i + 1 < sheet.Tracks.Count ? (long)(track.Start.Sector - first + track.SectorCount) * track.SectorSize : input.Length - start;
            text.Append(CultureInfo.InvariantCulture, $"FILE \"{names[i]}\" BINARY\r\n");
            AppendTrack(text, track, index => index.Sector - first);
            using var output = new OutputFile(Path.Combine(folder, names[i]), length);
            input.Position = start;
            input.CopyBytesTo(output.Stream, length, operation, start, input.Length, T($"Writing {names[i]}"));
            written.Add(output.Commit());
        }
        OutputFile.WriteAllText(targetCue, text.ToString());
        return written;
    }

    /// <summary>"Name.bin" for one track, "Name (Track 1).bin" up to nine tracks, "Name (Track 01).bin" above.</summary>
    public static string TrackFileName(string name, int track, int count)
        => count == 1 ? $"{name}.bin" : $"{name} (Track {track.ToString(count > 9 ? "00" : "0", CultureInfo.InvariantCulture)}).bin";

    /// <summary>The lines of a track. Gaps that are not in the files move all following tracks, so they must not get lost.</summary>
    private static void AppendTrack(StringBuilder text, CueTrack track, Func<CueIndex, long> position)
    {
        text.Append(CultureInfo.InvariantCulture, $"  TRACK {track.Number:00} {track.ModeText}\r\n");
        if (track.Pregap > 0) text.Append(CultureInfo.InvariantCulture, $"    PREGAP {Msf.Format(track.Pregap)}\r\n");
        foreach (var index in track.Indexes) text.Append(CultureInfo.InvariantCulture, $"    INDEX {index.Number:00} {Msf.Format(position(index))}\r\n");
        if (track.Postgap > 0) text.Append(CultureInfo.InvariantCulture, $"    POSTGAP {Msf.Format(track.Postgap)}\r\n");
    }

    private static void Check(CueSheet sheet)
    {
        string name = Path.GetFileName(sheet.Path);
        if (sheet.Tracks.Any(t => t.FileType != CueFileType.Binary)) throw new UserException(T($"{name} contains tracks that are not BIN files. Only BIN files can be merged or split."));
        if (sheet.Tracks.Select(t => t.SectorSize).Distinct().Count() > 1) throw new UserException(T($"{name} mixes tracks with different sector sizes. They cannot be stored in one BIN file."));
    }
}
