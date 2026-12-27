using System.Text.RegularExpressions;
using PSMultiTools.Core.Discs;

namespace PSMultiTools.Core.Library;

/// <summary>Reads title and title ID out of the file names that backup managers use: "BLES01234-[Game]", "Game [BLES01234].iso", "SLES_012.34.Game.iso".</summary>
public static partial class BackupNames
{
    private static readonly string[] Extensions = [".bin.enc", ".iso.0", ".iso", ".bin", ".cue", ".img", ".mdf", ".pkg", ".cso", ".zso"];

    /// <summary>The name without the known endings.</summary>
    public static string WithoutExtension(string name)
    {
        foreach (string extension in Extensions) if (name.EndsWith(extension, StringComparison.OrdinalIgnoreCase)) return name[..^extension.Length];
        return name;
    }

    /// <summary>Title and id. The id is "" when the name has none.</summary>
    public static (string Title, string Id) Parse(string fileName)
    {
        string name = WithoutExtension(fileName);
        // ps3netsrv and IRISMAN put the console in front: "[PS2ISO] Game".
        name = Prefix().Replace(name, "");
        string id = "";
        if (IdInFront().Match(name) is { Success: true } front)
        {
            id = front.Groups["id"].Value;
            name = front.Groups["name"].Value;
        }
        else if (IdInBrackets().Match(name) is { Success: true } inside)
        {
            id = inside.Groups["id"].Value;
            name = name.Remove(inside.Index, inside.Length);
        }
        name = name.Trim(' ', '.', '-', '_');
        return (name.Length > 0 ? name : WithoutExtension(fileName), Normalize(id));
    }

    /// <summary>PS1 and PS2 use "SLES-01234", all others "BLES01234".</summary>
    public static string Normalize(string id)
    {
        if (id.Length == 0) return "";
        return DiscIds.Normalize(id) is { } known && DiscIds.RegionOf(known).Length > 0
            ? known : id.Replace("-", "", StringComparison.Ordinal).Replace("_", "", StringComparison.Ordinal).Replace(".", "", StringComparison.Ordinal).ToUpperInvariant();
    }

    private const string Letters = "(?:[BUN][CLP][A-Z]{2}|S[CLI][A-Z]{2}|MRTC|KTGS|KOEI|XC[A-Z]{2}|XL[A-Z]{2})";

    [GeneratedRegex("^\\[(?:PS2ISO|PSPISO|PSXISO|PS3ISO)\\]\\s*", RegexOptions.IgnoreCase)]
    private static partial Regex Prefix();

    [GeneratedRegex("^(?<id>" + Letters + @"[-_]?\d{3}\.?\d{2})(?:[-_. ]+\[?(?<name>.+?)\]?)?$", RegexOptions.IgnoreCase)]
    private static partial Regex IdInFront();

    [GeneratedRegex(@"\s*[\[(](?<id>" + Letters + @"[-_]?\d{3}\.?\d{2})[\])]", RegexOptions.IgnoreCase)]
    private static partial Regex IdInBrackets();
}
