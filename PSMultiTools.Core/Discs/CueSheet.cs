using System.Globalization;
using System.Text;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Psx.Drives;

namespace PSMultiTools.Core.Discs;

/// <summary>CUE sheet with one or several files.</summary>
public sealed class CueSheet
{
    private static readonly char[] Spaces = [' ', '\t'];

    private CueSheet(string path, IReadOnlyList<CueTrack> tracks, IReadOnlyList<string> files, IReadOnlyDictionary<string, string> texts)
        => (Path, Tracks, Files, Texts) = (path, tracks, files, texts);

    public string Path { get; }

    public IReadOnlyList<CueTrack> Tracks { get; }

    /// <summary>Full paths in the order of the sheet, without duplicates.</summary>
    public IReadOnlyList<string> Files { get; }

    /// <summary>Lines that belong to the whole disc: CATALOG, TITLE, PERFORMER, SONGWRITER.</summary>
    public IReadOnlyDictionary<string, string> Texts { get; }

    /// <summary>Sectors of the disc, with the gaps that are not in the files.</summary>
    public int SectorCount => Tracks[^1] is var last ? last.StartSector + last.SectorCount + last.Postgap : 0;

    /// <summary>The first track with data, or null for an audio CD.</summary>
    public CueTrack? DataTrack => Tracks.FirstOrDefault(t => !t.IsAudio);

    /// <summary>The sheet and all its files, for copying a backup.</summary>
    public IReadOnlyList<string> AllFiles => Files.Contains(Path) ? Files : [Path, .. Files];

    /// <summary>Reads a sheet, finds its files (also when upper and lower case differ) and calculates all positions.</summary>
    public static CueSheet Load(string path)
    {
        path = System.IO.Path.GetFullPath(path);
        var info = new FileInfo(path);
        if (!info.Exists) throw new FileNotFoundException(null, path);
        if (info.Size > 1 << 20) throw new UserException(T($"{info.Name} is too large for a CUE sheet."));
        byte[] data = File.ReadAllBytes(path);

        // Old sheets are not UTF-8. The right code page is the one that leads to existing files.
        CueText? first = null;
        foreach (string text in Decode(data))
        {
            var sheet = CueText.Parse(text, path);
            if (sheet.Missing.Count == 0) return sheet.Build();
            first ??= sheet;
        }
        var missing = first!.Missing;
        throw new UserException(missing.Count == 1 ? T($"Could not read {info.Name}: the file \"{missing[0]}\" is missing. It has to be in the folder of the CUE sheet.")
            : T(missing.Count, $"Could not read {info.Name}: {missing.Count} file is missing, for example \"{missing[0]}\". It has to be in the folder of the CUE sheet.",
                $"Could not read {info.Name}: {missing.Count} files are missing, for example \"{missing[0]}\". They have to be in the folder of the CUE sheet."));
    }

    /// <summary>Opens a sheet, or an image without sheet. The sheet that belongs to a BIN file is used when it exists, otherwise the image counts as one track.</summary>
    public static CueSheet Open(string path)
    {
        if (FileNames.HasExtension(path, ".cue")) return Load(path);
        return FindFor(path) is { } sheet ? Load(sheet) : FromImage(path);
    }

    /// <summary>A sheet for an image without CUE file: one data track with the whole file.</summary>
    public static CueSheet FromImage(string path)
    {
        path = System.IO.Path.GetFullPath(path);
        using var file = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite);
        bool HasVolume(int sectorSize, int offset) => file.ReadUpTo((16L * sectorSize) + offset + 1, 5).AsSpan().SequenceEqual("CD001"u8);
        TrackMode mode;
        if (file.ReadUpTo(0, 12).AsSpan().SequenceEqual(DiscImage.Sync)) mode = file.ReadAt(15, 1)[0] == 1 ? TrackMode.Mode1Raw : TrackMode.Mode2Raw;
        else if (HasVolume(2048, 0)) mode = TrackMode.Mode1;
        else if (HasVolume(2336, 8)) mode = TrackMode.Mode2;
        else throw new UserException(T($"{System.IO.Path.GetFileName(path)} is not a CD image and has no CUE sheet."));
        var (text, size) = mode switch { TrackMode.Mode1Raw => ("MODE1/2352", 2352), TrackMode.Mode2Raw => ("MODE2/2352", 2352), TrackMode.Mode1 => ("MODE1/2048", 2048), _ => ("MODE2/2336", 2336) };
        var track = new CueTrack
        {
            Number = 1, Mode = mode, ModeText = text, SectorSize = size, File = path, SectorCount = (int)(file.Length / size), Offset = 0, Indexes = [new CueIndex(1, path, 0, 0)],
        };
        return new CueSheet(path, [track], [path], new Dictionary<string, string>());
    }

    /// <summary>The CUE sheet that belongs to a BIN file: same name, or the only sheet of the folder that names the file. Null when there is none.</summary>
    public static string? FindFor(string binFile)
    {
        string full = System.IO.Path.GetFullPath(binFile), folder = System.IO.Path.GetDirectoryName(full)!;
        var sheets = Directory.EnumerateFiles(folder, "*.cue", FileNames.TopFiles).ToList();
        string stem = System.IO.Path.GetFileNameWithoutExtension(full);
        if (sheets.FirstOrDefault(s => System.IO.Path.GetFileNameWithoutExtension(s).Equals(stem, StringComparison.OrdinalIgnoreCase)) is { } same) return same;
        foreach (string sheet in sheets)
        {
            try { if (Load(sheet).Files.Contains(full, StringComparer.OrdinalIgnoreCase)) return sheet; }
            catch (Exception ex) when (ex is UserException or IOException or UnauthorizedAccessException) { /* A broken sheet of another game. */ }
        }
        return null;
    }

    /// <summary>Files without the ones that belong to a CUE sheet among them. A sheet and its BIN files are one disc, also when the user chooses all of them.</summary>
    public static IReadOnlyList<string> WithoutOwnFiles(IReadOnlyList<string> paths)
    {
        var own = new HashSet<string>(OperatingSystem.IsLinux() ? StringComparer.Ordinal : StringComparer.OrdinalIgnoreCase);
        var sheets = paths.Where(p => FileNames.HasExtension(p, ".cue")).ToList();
        if (sheets.Count == paths.Count) return paths;
        foreach (string sheet in sheets)
        {
            try { own.UnionWith(Load(sheet).Files); }
            catch (Exception ex) when (ex is UserException or IOException or UnauthorizedAccessException) { /* The page that opens the sheet shows the reason. */ }
        }
        return own.Count == 0 ? paths : [.. paths.Where(p => FileNames.HasExtension(p, ".cue") || !own.Contains(System.IO.Path.GetFullPath(p)))];
    }

    private static IEnumerable<string> Decode(byte[] data)
    {
        if (data is [0xFF, 0xFE, ..]) { yield return Encoding.Unicode.GetString(data.AsSpan(2)); yield break; }
        if (data is [0xFE, 0xFF, ..]) { yield return Encoding.BigEndianUnicode.GetString(data.AsSpan(2)); yield break; }
        ReadOnlyMemory<byte> body = data is [0xEF, 0xBB, 0xBF, ..] ? data.AsMemory(3) : data;
        if (System.Text.Unicode.Utf8.IsValid(body.Span)) yield return Encoding.UTF8.GetString(body.Span);
        if (Ascii.IsValid(body.Span)) yield break;
        Encoding.RegisterProvider(CodePagesEncodingProvider.Instance);
        foreach (int page in new[] { ToolPaths.SystemLetters?.CodePage ?? 0, Language.SystemCulture.TextInfo.ANSICodePage, 1252, 932 }.Distinct())
            if (page > 0) yield return Encoding.GetEncoding(page).GetString(body.Span);
    }

    /// <summary>The lines of a sheet before the positions are known.</summary>
    private sealed class CueText(string path)
    {
        private readonly List<Entry> tracks = [];
        private readonly Dictionary<string, string> texts = new(StringComparer.OrdinalIgnoreCase);
        private readonly List<(string Path, CueFileType Type)> files = [];

        public List<string> Missing { get; } = [];

        private string Name => System.IO.Path.GetFileName(path);

        public static CueText Parse(string text, string path)
        {
            var sheet = new CueText(path);
            var names = new List<(string Name, CueFileType Type)>();
            using var reader = new StringReader(text);
            for (int number = 1; reader.ReadLine() is { } raw; number++)
            {
                string line = raw.Trim().Trim('\uFEFF', '\0', '\u001A');
                int space = line.IndexOfAny(Spaces);
                string command = (space < 0 ? line : line[..space]).ToUpperInvariant(), rest = space < 0 ? "" : line[(space + 1)..].Trim();
                switch (command)
                {
                    case "FILE":
                        names.Add(SplitFile(rest));
                        break;
                    case "TRACK":
                        if (names.Count == 0) throw sheet.Error(number, T("TRACK comes before FILE"));
                        sheet.tracks.Add(sheet.ParseTrack(number, rest));
                        break;
                    case "INDEX" or "PREGAP" or "POSTGAP":
                        if (sheet.tracks.Count == 0) throw sheet.Error(number, T($"{command} comes before TRACK"));
                        string[] parts = rest.Split(Spaces, StringSplitOptions.RemoveEmptyEntries);
                        var track = sheet.tracks[^1];
                        if (Msf.Parse(parts.LastOrDefault() ?? "") is not { } position) throw sheet.Error(number, T($"\"{rest}\" is not a position in the form MM:SS:FF"));
                        if (command == "PREGAP") track.Pregap = position;
                        else if (command == "POSTGAP") track.Postgap = position;
                        else if (parts.Length == 2 && int.TryParse(parts[0], NumberStyles.None, CultureInfo.InvariantCulture, out int index)) track.Indexes.Add((index, names.Count - 1, position));
                        else throw sheet.Error(number, T("INDEX needs a number and a position"));
                        break;
                    case "CATALOG" or "TITLE" or "PERFORMER" or "SONGWRITER" or "ISRC" or "FLAGS" or "CDTEXTFILE":
                        (sheet.tracks.Count == 0 ? sheet.texts : sheet.tracks[^1].Texts)[command] = rest.Trim('"');
                        break;
                }
            }
            if (sheet.tracks.Count == 0) throw new UserException(T($"Could not read {sheet.Name}: it contains no tracks. It is not a CUE sheet."));
            foreach (var track in sheet.tracks) if (track.Indexes.All(i => i.Number != 1)) throw new UserException(T($"Could not read {sheet.Name}: track {track.Number} has no INDEX 01."));
            foreach (var (name, type) in names) sheet.files.Add((sheet.Resolve(name, names.Count == 1), type));
            return sheet;
        }

        public CueSheet Build()
        {
            var positions = new Dictionary<(int Track, int Index), (long Offset, int DiscSector)>();
            var ends = new int[tracks.Count];
            long disc = 0;
            int gaps = 0;
            for (int f = 0; f < files.Count; f++)
            {
                var (start, length) = files[f].Type == CueFileType.Wave ? WaveData(files[f].Path) : (0, ByteSize.OfFile(files[f].Path));
                var entries = tracks.SelectMany((t, i) => t.Indexes.Select((x, j) => (Track: i, Index: j, x.File, x.Sector))).Where(e => e.File == f).ToList();
                long offset = 0;
                int before = 0;
                var size = entries.Count > 0 ? tracks[entries[0].Track].SectorSize : 2352;
                for (int e = 0; e < entries.Count; e++)
                {
                    var entry = entries[e];
                    if (entry.Sector < before) throw new UserException(T($"Could not read {Name}: the positions of track {tracks[entry.Track].Number} are not in order."));
                    // Tracks of one file may have different sector sizes, so the bytes are counted track by track.
                    offset += (long)(entry.Sector - before) * size;
                    before = entry.Sector;
                    size = tracks[entry.Track].SectorSize;
                    if (offset > length)
                        throw new UserException(T($"Could not read {Name}: track {tracks[entry.Track].Number} starts after the end of {System.IO.Path.GetFileName(files[f].Path)}. The file is incomplete."));
                    if (entry.Index == 0)
                    {
                        // The two seconds before the first track are always there and do not count.
                        if (entry.Track > 0) gaps += tracks[entry.Track - 1].Postgap + tracks[entry.Track].Pregap;
                        if (e > 0) ends[entries[e - 1].Track] = entry.Sector;
                    }
                    positions[(entry.Track, entry.Index)] = (start + offset, checked((int)(disc + entry.Sector + gaps)));
                }
                int total = before + (int)((length - offset) / size);
                if (entries.Count > 0) ends[entries[^1].Track] = total;
                disc += total;
            }

            var result = new List<CueTrack>();
            for (int t = 0; t < tracks.Count; t++)
            {
                var track = tracks[t];
                int main = track.Indexes.FindIndex(i => i.Number == 1);
                var (_, file, sector) = track.Indexes[main];
                result.Add(new CueTrack
                {
                    Number = track.Number, Mode = track.Mode, ModeText = track.ModeText, SectorSize = track.SectorSize, Pregap = track.Pregap, Postgap = track.Postgap, Texts = track.Texts,
                    File = files[file].Path, FileType = files[file].Type, SectorCount = Math.Max(0, ends[t] - sector), Offset = positions[(t, main)].Offset,
                    Indexes = [.. track.Indexes.Select((x, i) => new CueIndex(x.Number, files[x.File].Path, x.Sector, positions[(t, i)].DiscSector))],
                });
            }
            return new CueSheet(path, result, [.. files.Select(f => f.Path).Distinct(StringComparer.OrdinalIgnoreCase)], texts);
        }

        private static (string Name, CueFileType Type) SplitFile(string rest)
        {
            int quote = rest.IndexOf('"'), end = rest.LastIndexOf('"');
            string name, type;
            if (quote >= 0 && end > quote) (name, type) = (rest[(quote + 1)..end], rest[(end + 1)..]);
            else
            {
                int space = rest.LastIndexOfAny(Spaces);
                (name, type) = space < 0 ? (rest, "") : (rest[..space], rest[space..]);
            }
            return (name.Trim(), type.Trim().ToUpperInvariant() switch
            {
                "WAVE" => CueFileType.Wave,
                "MOTOROLA" => CueFileType.Motorola,
                "AIFF" => CueFileType.Aiff,
                "MP3" => CueFileType.Mp3,
                _ => CueFileType.Binary,
            });
        }

        private Entry ParseTrack(int line, string rest)
        {
            string[] parts = rest.Split(Spaces, StringSplitOptions.RemoveEmptyEntries);
            if (parts.Length < 2 || !int.TryParse(parts[0], NumberStyles.None, CultureInfo.InvariantCulture, out int number)) throw Error(line, T("TRACK needs a number and a type"));
            var (mode, size) = parts[1].ToUpperInvariant() switch
            {
                "AUDIO" => (TrackMode.Audio, 2352),
                "CDG" => (TrackMode.Audio, 2448),
                "MODE1/2352" => (TrackMode.Mode1Raw, 2352),
                "MODE1/2048" => (TrackMode.Mode1, 2048),
                "MODE2/2352" or "CDI/2352" => (TrackMode.Mode2Raw, 2352),
                "MODE2/2048" => (TrackMode.Mode2Form1, 2048),
                "MODE2/2336" or "CDI/2336" => (TrackMode.Mode2, 2336),
                _ => throw Error(line, T($"the track type {parts[1]} is not supported")),
            };
            return new Entry(number, mode, parts[1], size);
        }

        /// <summary>Full path of a file. The name counts first, then the same name next to the sheet, then a file that is called like the sheet.</summary>
        private string Resolve(string name, bool isOnlyFile)
        {
            string folder = System.IO.Path.GetDirectoryName(path)!;
            // Server addresses are not opened: a sheet from the internet must not cause connections.
            string local = name.StartsWith(@"\\", StringComparison.Ordinal) || name.StartsWith("//", StringComparison.Ordinal) ? "" : name.Replace('\\', System.IO.Path.DirectorySeparatorChar);
            string plain = name.Split('/', '\\')[^1];
            foreach (string candidate in new[] { local, plain })
            {
                // A damaged sheet can have a NUL character in a name. No file is called like that.
                if (candidate.Length == 0 || candidate.Contains('\0')) continue;
                string full = System.IO.Path.GetFullPath(System.IO.Path.Combine(folder, candidate));
                if (File.Exists(full)) return full;
                if (System.IO.Path.GetDirectoryName(full) is { } parent && Directory.Exists(parent) && Find(parent, System.IO.Path.GetFileName(full)) is { } found) return found;
            }
            if (isOnlyFile)
                foreach (string extension in new[] { ".bin", ".img", ".iso" })
                    if (Find(folder, System.IO.Path.GetFileNameWithoutExtension(path) + extension) is { } renamed) return renamed;
            Missing.Add(plain.Replace("\0", "", StringComparison.Ordinal));
            return name;
        }

        private static string? Find(string folder, string name) => name.Length == 0 ? null : Directory.EnumerateFiles(folder, "*", FileNames.TopFiles)
            .FirstOrDefault(f => System.IO.Path.GetFileName(f).Equals(name, StringComparison.OrdinalIgnoreCase));

        /// <summary>Position and length of the sound in a WAV file.</summary>
        private static (long Start, long Length) WaveData(string file)
        {
            using var stream = File.OpenRead(file);
            long position = 12;
            while (position + 8 <= stream.Length)
            {
                var head = stream.ReadAt(position, 8).Bytes;
                long length = head.U32Le(4);
                if (head[..4].SequenceEqual("data"u8)) return (position + 8, Math.Min(length, stream.Length - position - 8));
                position += 8 + length + (length & 1);
            }
            throw new UserException(T($"{System.IO.Path.GetFileName(file)} is not a WAV file."));
        }

        private UserException Error(int line, string text) => new(T($"Could not read {Name}, line {line}: {text}."));

        private sealed class Entry(int number, TrackMode mode, string modeText, int sectorSize)
        {
            public int Number => number;
            public TrackMode Mode => mode;
            public string ModeText => modeText;
            public int SectorSize => sectorSize;
            public int Pregap { get; set; }
            public int Postgap { get; set; }
            public List<(int Number, int File, int Sector)> Indexes { get; } = [];
            public Dictionary<string, string> Texts { get; } = new(StringComparer.OrdinalIgnoreCase);
        }
    }
}
