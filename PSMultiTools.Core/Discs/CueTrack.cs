namespace PSMultiTools.Core.Discs;

/// <summary>What the sectors of a track contain.</summary>
public enum TrackMode
{
    /// <summary>Sound, 2352 bytes per sector (2448 with graphics).</summary>
    Audio,

    /// <summary>MODE1/2352: complete sectors, data at byte 16.</summary>
    Mode1Raw,

    /// <summary>MODE1/2048: only the data.</summary>
    Mode1,

    /// <summary>MODE2/2352 and CDI/2352: complete sectors, data at byte 24.</summary>
    Mode2Raw,

    /// <summary>MODE2/2048: only the data.</summary>
    Mode2Form1,

    /// <summary>MODE2/2336 and CDI/2336: sectors without the first 16 bytes, data at byte 8.</summary>
    Mode2,
}

/// <summary>How a file of a CUE sheet is stored.</summary>
public enum CueFileType
{
    Binary,

    /// <summary>Sound with swapped bytes.</summary>
    Motorola,
    Wave,
    Aiff,
    Mp3,
}

/// <summary>An index of a track. <paramref name="Sector"/> counts from the start of the file, <paramref name="DiscSector"/> from the start of the disc.</summary>
public sealed record CueIndex(int Number, string File, int Sector, int DiscSector);

/// <summary>A track of a CUE sheet.</summary>
public sealed class CueTrack
{
    public required int Number { get; init; }

    public required TrackMode Mode { get; init; }

    /// <summary>The type as written in the sheet, for example MODE2/2352.</summary>
    public required string ModeText { get; init; }

    /// <summary>Bytes per sector in the file.</summary>
    public required int SectorSize { get; init; }

    /// <summary>Full path of the file with INDEX 01.</summary>
    public required string File { get; init; }

    public CueFileType FileType { get; init; }

    /// <summary>Silent sectors before the track that are not in the file (PREGAP).</summary>
    public int Pregap { get; init; }

    /// <summary>Silent sectors after the track that are not in the file (POSTGAP).</summary>
    public int Postgap { get; init; }

    public required IReadOnlyList<CueIndex> Indexes { get; init; }

    /// <summary>INDEX 01 on the disc. The first track starts at 0.</summary>
    public int StartSector => Start.DiscSector;

    /// <summary>Number of sectors from INDEX 01 to the next track.</summary>
    public required int SectorCount { get; init; }

    /// <summary>Position of INDEX 01 in the file, in bytes.</summary>
    public required long Offset { get; init; }

    /// <summary>INDEX 01, the place where the track starts.</summary>
    public CueIndex Start => Indexes.First(i => i.Number == 1);

    /// <summary>INDEX 00, the start of the gap before the track, or null.</summary>
    public CueIndex? Gap => Indexes.FirstOrDefault(i => i.Number == 0);

    public bool IsAudio => Mode == TrackMode.Audio;

    /// <summary>Position of the 2048 data bytes inside of a sector.</summary>
    public int DataOffset => Mode switch { TrackMode.Mode1Raw => 16, TrackMode.Mode2Raw => 24, TrackMode.Mode2 => 8, _ => 0 };

    /// <summary>Other lines of the track: FLAGS, ISRC, TITLE, PERFORMER, SONGWRITER.</summary>
    public IReadOnlyDictionary<string, string> Texts { get; init; } = new Dictionary<string, string>();

    public string? Title => Texts.GetValueOrDefault("TITLE");

    public string? Performer => Texts.GetValueOrDefault("PERFORMER");
}
