using System.Buffers.Binary;
using System.Globalization;
using System.Runtime.InteropServices;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Discs;

/// <summary>What to write for the data tracks of a disc.</summary>
public enum DataTrackOutput
{
    /// <summary>The 2048 data bytes of each sector. The result is an ISO that can be opened and mounted.</summary>
    Iso,

    /// <summary>The first 2336 bytes of each sector, as "bchunk -p" does it. Only for programs that ask for this form.</summary>
    Raw2336,

    None,
}

/// <summary>What to write for the sound tracks of a disc.</summary>
public enum AudioTrackOutput
{
    Wave,

    /// <summary>The samples without header (44.1 kHz, 16 bit, stereo).</summary>
    Cdr,
    None,
}

/// <summary>Writes the tracks of a CUE sheet into separate files: "Name01.iso", "Name02.wav" and so on.</summary>
public static class TrackExporter
{
    private const int BatchSectors = 256;
    private const int AudioSectorSize = 2352;

    /// <summary>The files that <see cref="Export"/> writes with the same values.</summary>
    public static IReadOnlyList<string> Plan(CueSheet sheet, string folder, string name, DataTrackOutput data, AudioTrackOutput audio)
        => [.. sheet.Tracks.Where(t => IsWanted(t, data, audio)).Select(t => PathOf(t, folder, name, audio))];

    /// <summary>Writes the tracks. Existing files are replaced.</summary>
    /// <returns>Paths of the new files.</returns>
    public static IReadOnlyList<string> Export(CueSheet sheet, string folder, string name, DataTrackOutput data, AudioTrackOutput audio, Operation operation)
    {
        var tracks = sheet.Tracks.Where(t => IsWanted(t, data, audio)).ToList();
        if (tracks.Count == 0) throw new UserException(T("There is no track to write with these options."));
        foreach (var track in tracks)
        {
            if (track.FileType is CueFileType.Aiff or CueFileType.Mp3)
                throw new UserException(T($"Track {track.Number} is stored as {track.FileType.ToString().ToUpperInvariant()}. Only BIN and WAV files can be converted."));
            if (!track.IsAudio && data == DataTrackOutput.Raw2336 && track.SectorSize != 2352)
                throw new UserException(T($"Track {track.Number} has no complete sectors ({track.ModeText}). It can only be written as ISO."));
        }

        long total = Math.Max(1, tracks.Sum(t => (long)t.SectorCount)), done = 0;
        var paths = new List<string>();
        foreach (var track in tracks)
        {
            string path = PathOf(track, folder, name, audio);
            var (skip, take) = track.IsAudio ? (0, AudioSectorSize) : data == DataTrackOutput.Raw2336 ? (0, 2336) : (track.DataOffset, 2048);
            long before = done;
            operation.Report(done, total, T($"Writing {Path.GetFileName(path)}"));
            using var output = new OutputFile(path, (long)track.SectorCount * take);
            if (track.IsAudio && audio == AudioTrackOutput.Wave) output.Stream.Write(WaveHeader((long)track.SectorCount * take));
            CopySectors(track, skip, take, output.Stream, sectors => operation.Report(before + sectors, total));
            paths.Add(output.Commit());
            done += track.SectorCount;
            operation.Log(T($"Track {track.Number:00}: {track.ModeText}, {Msf.Format(track.SectorCount)}, {Path.GetFileName(path)}"));
        }
        return paths;
    }

    private static bool IsWanted(CueTrack track, DataTrackOutput data, AudioTrackOutput audio) => track.IsAudio ? audio != AudioTrackOutput.None : data != DataTrackOutput.None;

    private static string PathOf(CueTrack track, string folder, string name, AudioTrackOutput audio)
        => Path.Combine(folder, name + track.Number.ToString("00", CultureInfo.InvariantCulture) + (!track.IsAudio ? ".iso" : audio == AudioTrackOutput.Wave ? ".wav" : ".cdr"));

    private static void CopySectors(CueTrack track, int skip, int take, Stream output, Action<long> report)
    {
        using var input = new FileStream(track.File, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 20, FileOptions.SequentialScan);
        input.Position = track.Offset;
        byte[] source = new byte[BatchSectors * track.SectorSize], target = new byte[BatchSectors * take];
        for (int done = 0; done < track.SectorCount;)
        {
            int count = Math.Min(BatchSectors, track.SectorCount - done);
            input.ReadExactly(source, 0, count * track.SectorSize);
            for (int i = 0; i < count; i++) source.AsSpan((i * track.SectorSize) + skip, take).CopyTo(target.AsSpan(i * take));
            var part = target.AsSpan(0, count * take);
            if (track.FileType == CueFileType.Motorola)
            {
                var samples = MemoryMarshal.Cast<byte, ushort>(part);
                BinaryPrimitives.ReverseEndianness(samples, samples);
            }
            output.Write(part);
            report(done += count);
        }
    }

    /// <summary>Header of a WAV file with the sound format of a CD.</summary>
    private static byte[] WaveHeader(long length)
    {
        byte[] header = new byte[44];
        "RIFF"u8.CopyTo(header);
        BinaryPrimitives.WriteUInt32LittleEndian(header.AsSpan(4), (uint)(length + 36));
        "WAVEfmt "u8.CopyTo(header.AsSpan(8));
        BinaryPrimitives.WriteInt32LittleEndian(header.AsSpan(16), 16);
        BinaryPrimitives.WriteInt16LittleEndian(header.AsSpan(20), 1);
        BinaryPrimitives.WriteInt16LittleEndian(header.AsSpan(22), 2);
        BinaryPrimitives.WriteInt32LittleEndian(header.AsSpan(24), 44100);
        BinaryPrimitives.WriteInt32LittleEndian(header.AsSpan(28), 44100 * 4);
        BinaryPrimitives.WriteInt16LittleEndian(header.AsSpan(32), 4);
        BinaryPrimitives.WriteInt16LittleEndian(header.AsSpan(34), 16);
        "data"u8.CopyTo(header.AsSpan(36));
        BinaryPrimitives.WriteUInt32LittleEndian(header.AsSpan(40), (uint)length);
        return header;
    }
}
