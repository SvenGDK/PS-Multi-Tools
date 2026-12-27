using System.Buffers.Binary;
using System.Globalization;
using System.Text;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Discs;

/// <summary>Options for <see cref="PopsImage.Create"/>. The names of cue2pops are in brackets.</summary>
public sealed record PopsOptions
{
    /// <summary>Moves the start of all tracks after the first: +2 (gap++), 0 or -2 (gap--) seconds.</summary>
    public int GapSeconds { get; init; }

    /// <summary>Changes PAL games to NTSC and moves the picture (vmode).</summary>
    public bool PatchVideoMode { get; init; }

    /// <summary>Unlocks the test menu for saving in the games that are known for it (trainer).</summary>
    public bool EnableCheats { get; init; }
}

/// <summary>Converts PS1 dumps to VCD files for POPS on the PS2 and back.</summary>
public static class PopsImage
{
    private const int SectorSize = 2352;
    private const int HeaderSize = DiscImage.PopsHeaderSize;
    private const int BlockSize = 1 << 20;
    private const int FirstEntry = 0x1E;
    private const int EntrySize = 10;

    /// <summary>Largest number of tracks in the header: it is written with two decimal digits.</summary>
    private const int MaxTracks = 99;

    /// <summary>
    /// Writes a VCD file. The result is the same as that of cue2pops 2.0, except for positions that cue2pops calculates wrong.
    /// Sheets with several BIN files are joined on the way.
    /// </summary>
    public static void Create(CueSheet sheet, string target, PopsOptions options, Operation operation)
    {
        string name = Path.GetFileName(sheet.Path);
        if (sheet.Tracks[0].Mode != TrackMode.Mode2Raw) throw new UserException(T($"The first track of {name} is {sheet.Tracks[0].ModeText}. PS1 discs start with a MODE2/2352 track."));
        if (sheet.Tracks.Any(t => t.SectorSize != SectorSize || t.FileType != CueFileType.Binary))
            throw new UserException(T($"{name} contains tracks that are not stored with 2352 bytes per sector in BIN files."));
        if (sheet.Tracks.Count > MaxTracks) throw new UserException(T($"{name} has too many tracks."));

        // Position of each file in the joined image.
        var starts = new Dictionary<string, long>(StringComparer.OrdinalIgnoreCase);
        long size = 0;
        foreach (string file in sheet.Files)
        {
            starts[file] = size;
            size += ByteSize.OfFile(file);
        }
        if (size % SectorSize != 0) throw new UserException(T($"The BIN files of {name} are incomplete. Their size is not a multiple of {SectorSize} bytes."));
        int Position(CueIndex index) => (int)(starts[index.File] / SectorSize) + index.Sector;

        // A single PREGAP is the mark of CDRWIN: the two silent seconds before the first sound track are missing in the file.
        int pregaps = sheet.Tracks.Count(t => t.Pregap > 0), postgaps = sheet.Tracks.Count(t => t.Postgap > 0);
        bool insertGap = pregaps == 1 && postgaps == 0;
        if (insertGap) operation.Log(T("The sheet was made by CDRWIN. The missing gap of two seconds is inserted before the first sound track."));
        long sectors = (size / SectorSize) + (Msf.LeadIn * (pregaps + postgaps));
        var firstAudio = sheet.Tracks.FirstOrDefault(t => t.IsAudio);
        long audioStart = firstAudio is null ? size : (long)Position(firstAudio.Gap ?? firstAudio.Start) * SectorSize;

        byte[] header = new byte[HeaderSize];
        byte lastType = TypeOf(sheet.Tracks[^1]);
        (header[0x00], header[0x02], header[0x07], header[0x08]) = (0x41, 0xA0, 0x01, 0x20);
        (header[0x0A], header[0x0C], header[0x11]) = (lastType, 0xA1, Msf.ToBcd(sheet.Tracks[^1].Number));
        (header[0x14], header[0x16]) = (lastType, 0xA2);
        Msf.WriteBcd(header.AsSpan(0x1B), sectors + Msf.LeadIn);
        int shift = Msf.LeadIn + (insertGap ? Msf.LeadIn : 0) + (options.GapSeconds * Msf.PerSecond);
        for (int i = 0; i < sheet.Tracks.Count; i++)
        {
            var track = sheet.Tracks[i];
            var entry = header.AsSpan(FirstEntry + (i * EntrySize), EntrySize);
            entry[0] = TypeOf(track);
            entry[2] = Msf.ToBcd(track.Number);
            Msf.WriteBcd(entry[3..], Math.Max(0, Position(track.Gap ?? track.Start) + (i == 0 ? 0 : shift)));
            Msf.WriteBcd(entry[7..], Math.Max(0, Position(track.Start) + (i == 0 ? Msf.LeadIn : shift)));
        }
        "kHn "u8.CopyTo(header.AsSpan(0x400));
        BinaryPrimitives.WriteUInt32LittleEndian(header.AsSpan(0x408), (uint)sectors);
        BinaryPrimitives.WriteUInt32LittleEndian(header.AsSpan(0x40C), (uint)sectors);

        using var output = new OutputFile(target, HeaderSize + (sectors * SectorSize));
        output.Stream.Write(header);
        operation.Report(0, size, T($"Writing {Path.GetFileName(target)}"));
        var patcher = new Patcher(options, operation);
        byte[] block = new byte[BlockSize];
        using var input = new JoinedFiles(sheet.Files);
        for (long done = 0; done < size;)
        {
            int length = (int)Math.Min(BlockSize, size - done);
            input.ReadExactly(block, 0, length);
            if (insertGap && done + BlockSize >= audioStart)
            {
                int before = (int)(audioStart - done);
                output.Stream.Write(block, 0, before);
                output.Stream.WriteZeros(Msf.LeadIn * SectorSize);
                output.Stream.Write(block, before, length - before);
                insertGap = false;
            }
            else
            {
                // Only the data track contains code. Sound would be damaged by the patches.
                if (done <= audioStart) patcher.Apply(block.AsSpan(0, length), done);
                output.Stream.Write(block, 0, length);
            }
            operation.Report(done += length, size);
        }
        patcher.Finish();
        output.Commit();
    }

    /// <summary>Writes the BIN file and the CUE sheet of a VCD file.</summary>
    /// <param name="source">VCD file.</param>
    /// <param name="targetCue">Path of the new sheet. The BIN file gets the same name.</param>
    /// <param name="operation">Progress and cancellation.</param>
    /// <returns>Path of the BIN file.</returns>
    public static string Extract(string source, string targetCue, Operation operation)
    {
        string targetBin = Path.ChangeExtension(targetCue, ".bin");
        using var input = new FileStream(source, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 20, FileOptions.SequentialScan);
        var header = input.ReadUpTo(0, HeaderSize).Bytes;
        if (!DiscImage.IsPops(header)) throw new UserException(T($"{Path.GetFileName(source)} is not a VCD file for POPS."));
        long size = input.Length - HeaderSize;
        if (size <= 0 || size % SectorSize != 0) throw new UserException(T($"{Path.GetFileName(source)} is incomplete."));
        int last = Msf.FromBcd(header[0x11]);
        if (last is < 1 or > MaxTracks) throw new UserException(T($"The list of tracks in {Path.GetFileName(source)} is damaged."));

        var text = new StringBuilder($"FILE \"{Path.GetFileName(targetBin)}\" BINARY\r\n");
        for (int i = 0; i < last; i++)
        {
            var entry = header.Slice(FirstEntry + (i * EntrySize), EntrySize);
            if (entry[2] != Msf.ToBcd(i + 1) || Msf.ReadBcd(entry[3..]) is not { } gap || Msf.ReadBcd(entry[7..]) is not { } start)
                throw new UserException(T($"The list of tracks in {Path.GetFileName(source)} is damaged at track {i + 1}."));
            bool isAudio = entry[0] == 0x01;
            (gap, start) = i == 0 ? (0, 0) : (gap - Msf.LeadIn, start - Msf.LeadIn);
            if (start < 0 || gap < 0 || (long)start * SectorSize >= size) throw new UserException(T($"Track {i + 1} in {Path.GetFileName(source)} starts outside of the file."));
            // Dumps without INDEX 00 name the same position twice. The silence before the sound is still there.
            if (isAudio && gap == start && start >= Msf.LeadIn && IsSilent(input, HeaderSize + ((long)(start - Msf.LeadIn) * SectorSize))) gap = start - Msf.LeadIn;
            text.Append(CultureInfo.InvariantCulture, $"  TRACK {i + 1:00} {(isAudio ? "AUDIO" : "MODE2/2352")}\r\n");
            if (gap < start) text.Append(CultureInfo.InvariantCulture, $"    INDEX 00 {Msf.Format(gap)}\r\n");
            text.Append(CultureInfo.InvariantCulture, $"    INDEX 01 {Msf.Format(start)}\r\n");
        }

        using var output = new OutputFile(targetBin, size);
        input.Position = HeaderSize;
        input.CopyBytesTo(output.Stream, size, operation, status: T($"Writing {Path.GetFileName(targetBin)}"));
        output.Commit();
        OutputFile.WriteAllText(targetCue, text.ToString());
        return targetBin;
    }

    private static byte TypeOf(CueTrack track) => (byte)(track.IsAudio ? 0x01 : 0x41);

    private static bool IsSilent(Stream input, long position) => input.ReadAt(position, Msf.LeadIn * SectorSize).AsSpan().IndexOfAnyExcept((byte)0) < 0;

    /// <summary>Several files as one stream.</summary>
    private sealed class JoinedFiles(IReadOnlyList<string> files) : IDisposable
    {
        private FileStream? current;
        private int next;

        public void ReadExactly(byte[] buffer, int offset, int count)
        {
            while (count > 0)
            {
                if (current is null && next == files.Count) throw new EndOfStreamException();
                current ??= new FileStream(files[next++], FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 20, FileOptions.SequentialScan);
                int read = current.Read(buffer, offset, count);
                if (read == 0) { current.Dispose(); current = null; continue; }
                offset += read;
                count -= read;
            }
        }

        public void Dispose() => current?.Dispose();
    }

    /// <summary>The changes that cue2pops makes in the code of a game. They work on blocks of 1 MB, a place on the border of two blocks is not found.</summary>
    private sealed class Patcher(PopsOptions options, Operation operation)
    {
        private static readonly (byte[] Mark, string Id, byte Cheat0, byte Cheat1)[] Games =
        [
            ("SCES-00344      "u8.ToArray(), "SCES-00344", 0x7C, 0x16),
            ("SCUS-94900      "u8.ToArray(), "SCUS-94900", 0x9C, 0x19),
            ("SCPS_10031      "u8.ToArray(), "SCPS-10031", 0x84, 0x19),
            (" 1999081614163300$"u8.ToArray(), "SLES-02136", 0, 0),
        ];

        private int game = -1;
        private bool cheatDone;
        private bool swapDone;
        private bool videoDone;

        private bool HasCheats => game is >= 0 and < 3;

        private bool HasSwapFix => game == 3;

        public void Apply(Span<byte> block, long position)
        {
            if (position == 0) Identify(block);
            if (options.EnableCheats && HasCheats && !cheatDone) Cheat(block);
            if (HasSwapFix && !swapDone) FixDiscSwap(block);
            if (options.PatchVideoMode) PatchVideo(block, position);
        }

        /// <summary>Tells what could not be done.</summary>
        public void Finish()
        {
            if (options.EnableCheats && game < 0) operation.Log(T("There are no cheats for this game."));
            else if (options.EnableCheats && !HasCheats) operation.Log(T($"There are no cheats for {Games[game].Id}."));
            else if (options.EnableCheats && !cheatDone) operation.Log(T("The place for the cheat was not found. The game is unchanged."));
            if (HasSwapFix && !swapDone) operation.Log(T("The place for the disc swap fix was not found. The game is unchanged."));
            if (options.PatchVideoMode && !videoDone) operation.Log(T("No video mode was found that could be changed."));
        }

        private void Identify(ReadOnlySpan<byte> block)
        {
            for (int i = 0; i < block.Length && game < 0; i += 4)
                for (int g = 0; g < Games.Length && game < 0; g++) if (block[i..].StartsWith(Games[g].Mark)) game = g;
            if (game >= 0) operation.Log(T($"Recognized game: {Games[game].Id}"));
        }

        private void Cheat(Span<byte> block)
        {
            ReadOnlySpan<byte> code = [Games[game].Cheat0, Games[game].Cheat1, 0x20, 0xAC];
            for (int i = 0; i < block.Length; i += 4)
            {
                if (!block[i..].StartsWith(code)) continue;
                block[i + 2] = 0x22;
                cheatDone = true;
                operation.Log(T("The test menu for saving is unlocked."));
                return;
            }
        }

        private void FixDiscSwap(Span<byte> block)
        {
            for (int i = 0; i < block.Length; i += 4)
            {
                if (block[i..].StartsWith((ReadOnlySpan<byte>)[0x78, 0x26, 0x43, 0x8C])) block[i] = 0x74;
                if (i < 8 || !block[i..].StartsWith((ReadOnlySpan<byte>)[0xE8, 0x75, 0x06, 0x80])) continue;
                block[i - 8] = 0x07;
                swapDone = true;
                operation.Log(T("The disc swap of the game is fixed."));
                return;
            }
        }

        private void PatchVideo(Span<byte> block, long position)
        {
            for (int i = 0; i + 8 <= block.Length; i += 4)
            {
                var code = block[i..];
                if (IsPicturePosition(code) && IsPicturePosition(code[4..], 0x10))
                {
                    (code[0], code[1], code[4], code[5]) = (0xF8, 0xFF, 0xF8, 0xFF);
                    operation.Log(T($"Picture position changed at sector {(position + i) / SectorSize}."));
                    continue;
                }
                if (code.Length < 28 || !IsVideoMode(code)) continue;
                videoDone = true;
                // This game would run at the wrong speed in NTSC.
                if (game == 0) { operation.Log(T($"The video mode of {Games[game].Id} stays as it is. The game does not run at the right speed in NTSC.")); continue; }
                ((ReadOnlySpan<byte>)[0, 0, 0, 0, 0, 0, 0x02, 0x24]).CopyTo(code[12..]);
                foreach (int place in (ReadOnlySpan<int>)[2, 6, 10])
                {
                    if (code[place] != 0x24 || code[place + 1] != 0xAC) continue;
                    code[place] = 0x20;
                    break;
                }
                operation.Log(T($"Video mode changed to NTSC at sector {(position + i) / SectorSize}."));
            }
        }

        private static bool IsPicturePosition(ReadOnlySpan<byte> code, byte first = 0x13) => code[0] == first && code[1] == 0 && code[2] is 0x90 or 0x91 && code[3] == 0x24;

        private static bool IsVideoMode(ReadOnlySpan<byte> code)
            => code[2] != 0xBD && code[3] != 0x27 && code[4..8].SequenceEqual((ReadOnlySpan<byte>)[0x08, 0, 0xE0, 0x03])
            && code[14] == 0x02 && code[15] == 0x3C && code[18] == 0x42 && code[19] == 0x8C
            && code[20..28].SequenceEqual((ReadOnlySpan<byte>)[0x08, 0, 0xE0, 0x03, 0, 0, 0, 0])
            && ((code[2] == 0x24 && code[3] == 0xAC) || (code[6] == 0x24 && code[7] == 0xAC) || (code[10] == 0x24 && code[11] == 0xAC));
    }
}
