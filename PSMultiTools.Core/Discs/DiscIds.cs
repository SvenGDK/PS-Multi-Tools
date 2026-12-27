using System.Text;
using System.Text.RegularExpressions;

namespace PSMultiTools.Core.Discs;

/// <summary>Title IDs of PS1 and PS2 discs.</summary>
public static partial class DiscIds
{
    private const int TextSearchSize = 7 << 20;

    /// <summary>Title ID of a PS1 or PS2 disc as "SLES-01234", null when there is none.</summary>
    public static string? Read(DiscImage disc)
    {
        string? boot = BootFile(disc);
        if (boot is not null && Normalize(Path.GetFileName(boot)) is { } id) return id;
        // Early games start PSX.EXE. Some of them have a file or a disc label with the id, others only the names of their memory card files.
        if (!disc.FileExists("SYSTEM.CNF") && !disc.FileExists("PSX.EXE")) return null;
        foreach (string name in disc.Files().Where(f => !f.IsFolder).Select(f => f.Name).Prepend(disc.VolumeLabel))
            if (WholeId().IsMatch(name)) return Normalize(name);
        string program = boot is not null && disc.FileExists(boot) ? boot : "PSX.EXE";
        return disc.ReadFile(program, 4 << 20) is { } code && SaveFileId().Match(Encoding.Latin1.GetString(code)) is { Success: true } match ? Normalize(match.Groups[1].Value) : null;
    }

    /// <summary>The program that SYSTEM.CNF starts, as path on the disc, for example "SLES_012.34". Null when there is no SYSTEM.CNF.</summary>
    public static string? BootFile(DiscImage disc) => BootEntry(disc)?.Path;

    /// <summary>True when SYSTEM.CNF names a PS2 program (BOOT2).</summary>
    public static bool IsPs2(DiscImage disc) => BootEntry(disc) is { IsPs2: true };

    /// <summary>
    /// Title ID of an image file. Looks into the file system first. When it cannot be read, the start of the file is searched for the boot line.
    /// </summary>
    /// <param name="path">Disc image.</param>
    /// <param name="wholeFile">Searches the complete file instead of the first 7 MB. That takes a while.</param>
    /// <param name="token">Stops the search.</param>
    public static string? Find(string path, bool wholeFile = false, CancellationToken token = default)
    {
        using (var disc = DiscImage.TryOpen(path)) if (disc is not null && Read(disc) is { } id) return id;
        if (Common.FileNames.HasExtension(path, ".cue")) return null;
        Stream data;
        try { data = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite, 1 << 20, FileOptions.SequentialScan); }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { return null; }
        using (data) return SearchText(data, wholeFile ? data.Length : TextSearchSize, token);
    }

    /// <summary>Searches for a line such as "BOOT = cdrom:\SLUS_005.94;1" and returns its id.</summary>
    internal static string? SearchText(Stream data, long length, CancellationToken token)
    {
        const int Overlap = 256;
        byte[] buffer = new byte[(1 << 20) + Overlap];
        int kept = 0;
        for (long done = 0; done < length;)
        {
            token.ThrowIfCancellationRequested();
            int read = data.ReadAtLeast(buffer.AsSpan(kept, (int)Math.Min(buffer.Length - kept, length - done)), 1, throwOnEndOfStream: false);
            if (read == 0) break;
            done += read;
            int filled = kept + read;
            foreach (Match match in BootLine().Matches(Encoding.Latin1.GetString(buffer, 0, filled)))
                if (Normalize(Path.GetFileName(CleanBootPath(match.Groups[1].Value))) is { } id) return id;
            kept = Math.Min(Overlap, filled);
            buffer.AsSpan(filled - kept, kept).CopyTo(buffer);
        }
        return null;
    }

    /// <summary>Finds an id in a text: "cdrom0:\SLUS_200.62;1" and "SLUS20062" become "SLUS-20062". Null when there is none.</summary>
    public static string? Normalize(string text)
        => AnyId().Match(text.ToUpperInvariant()) is { Success: true } match ? $"{match.Groups[1].Value}-{match.Groups[2].Value}{match.Groups[3].Value}" : null;

    /// <summary>"SLUS-20062" as the name of the boot file: "SLUS_200.62". Other texts stay as they are.</summary>
    public static string ToBootName(string id)
        => AnyId().Match(id) is { Success: true } match && match.Length == id.Length ? $"{match.Groups[1].Value}_{match.Groups[2].Value}.{match.Groups[3].Value}" : id;

    /// <summary>Region of an id: Europe, US, Japan, Korea, Asia, China, or "" when it is not known.</summary>
    public static string RegionOf(string id) => id.Length < 4 ? "" : id[..4].ToUpperInvariant() switch
    {
        "SLES" or "SCES" or "SLED" or "SCED" or "PEPX" => Mark("Europe"),
        "SLUS" or "SCUS" or "PUPX" => "US",
        "SLPS" or "SLPM" or "SCPS" or "SCPM" or "SIPS" or "ESPM" or "PAPX" or "PCPX" => Mark("Japan"),
        "SLKA" or "SCKA" => Mark("Korea"),
        "SLAJ" or "SCAJ" => Mark("Asia"),
        "SCCS" => Mark("China"),
        _ => "",
    };

    private static (string Path, bool IsPs2)? BootEntry(DiscImage disc)
    {
        if (disc.ReadFile("SYSTEM.CNF", 64 << 10) is not { } text) return null;
        var lines = BootLine().Matches(Encoding.Latin1.GetString(text));
        // BOOT2 starts the PS2 program. A disc with both lines is a PS2 disc.
        if ((lines.FirstOrDefault(m => m.Groups[2].Length > 0) ?? lines.FirstOrDefault()) is not { } line) return null;
        return CleanBootPath(line.Groups[1].Value) is { Length: > 0 } path ? (path, line.Groups[2].Length > 0) : null;
    }

    private static string CleanBootPath(string value)
    {
        value = value.Trim('"', '\0');
        int device = value.IndexOf(':');
        if (device >= 0) value = value[(device + 1)..];
        int version = value.IndexOf(';');
        if (version >= 0) value = value[..version];
        return string.Join('/', value.Split(['/', '\\'], StringSplitOptions.RemoveEmptyEntries));
    }

    [GeneratedRegex(@"\bBOOT(?<2>2?)[ \t]*=[ \t]*(?<1>[^\s\x00-\x1F\x7F-\xFF]+)", RegexOptions.IgnoreCase)]
    private static partial Regex BootLine();

    [GeneratedRegex(@"(?<![A-Z])([A-Z]{4})[_\- ]?(\d{3})\.?(\d{2})(?!\d)")]
    private static partial Regex AnyId();

    [GeneratedRegex(@"^[A-Z]{4}[_\-]?\d{3}\.?\d{2}(;1)?$", RegexOptions.IgnoreCase)]
    private static partial Regex WholeId();

    /// <summary>Names on the memory card: region letters "BI", "BA" or "BE", then the id.</summary>
    [GeneratedRegex(@"B[IAE](S[LCI][PUEK][SMDA]-?\d{5})")]
    private static partial Regex SaveFileId();
}
