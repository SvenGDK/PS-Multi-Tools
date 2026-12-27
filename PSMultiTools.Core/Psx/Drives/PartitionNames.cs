using System.Text;

namespace PSMultiTools.Core.Psx.Drives;

/// <summary>Rules for the names of partitions.</summary>
public static class PartitionNames
{
    /// <summary>Partitions with this start appear in the menu of the PSX.</summary>
    public const string VisiblePrefix = "PP.";

    public const string HiddenPrefix = "__.";

    /// <summary>The field has 32 bytes and ends with a zero.</summary>
    public const int MaxLength = FieldSize - 1;

    internal const int FieldSize = 32;

    /// <summary>
    /// Partitions of the console: __mbr, __net, __system, __sysconf, __common and more on a PSX. Hidden games start with "__." and are not meant.
    /// </summary>
    public static bool IsSystem(string name) => name.StartsWith("__", StringComparison.Ordinal) && !name.StartsWith(HiddenPrefix, StringComparison.Ordinal);

    /// <summary>What is wrong with a name for the menu of the PSX, or null.</summary>
    public static string? CheckVisible(string name)
    {
        if (!name.StartsWith(VisiblePrefix, StringComparison.Ordinal)) return T("The name has to start with \"PP.\" to appear in the menu of the PSX.");
        if (name.Length == VisiblePrefix.Length) return T("Enter a name after \"PP.\".");
        return name.Contains('+') ? T("A + sign is not allowed here. Use _ instead.") : Check(name);
    }

    /// <summary>What is wrong with the name of any other partition, or null.</summary>
    public static string? Check(string name)
    {
        if (name.Length == 0) return T("Enter a name.");
        if (name.Any(char.IsWhiteSpace)) return T("Spaces are not allowed. Use _ instead.");
        if (name.FirstOrDefault(c => !IsAllowed(c)) is not '\0' and var wrong) return T($"The character {wrong} is not allowed. Use letters, digits and . _ - +");
        if (name.Length > MaxLength) return T($"The name has {name.Length} characters. At most {MaxLength} are possible.");
        return IsSystem(name) ? T("Names that start with \"__\" belong to the console.") : null;
    }

    private static bool IsAllowed(char c) => char.IsAsciiLetterOrDigit(c) || c is '.' or '_' or '-' or '+';

    /// <summary>
    /// The name hdl_dump gives a game: SLUS_209.46 and "Gran Turismo 4" become "PP.SLUS-20946..GRAN_TURISMO_4". The launcher finds
    /// the game by this name, so the visible and the hidden partition have to match.
    /// </summary>
    public static string ForGame(string startup, string title, bool hidden)
    {
        string id = startup.Trim().Replace(".", "", StringComparison.Ordinal).ToUpperInvariant();
        string letters = id.PadRight(4)[..4], digits = id.Length > 5 ? id[5..] : "";
        var name = new StringBuilder(hidden ? HiddenPrefix : VisiblePrefix);
        foreach (char c in letters) name.Append(char.IsAsciiLetter(c) ? c : 'X');
        name.Append('-');
        for (int i = 0; i < 5; i++) name.Append(i < digits.Length && char.IsAsciiDigit(digits[i]) ? digits[i] : '0');
        name.Append("..");
        foreach (char c in ToAscii(title).Take(16)) name.Append(char.IsAsciiLetterOrDigit(c) ? char.ToUpperInvariant(c) : '_');
        return name.ToString();
    }

    /// <summary>
    /// A title without letters that hdl_dump would write differently on each system: "Ragnarök" becomes "Ragnarok", unknown signs become _.
    /// </summary>
    public static string ToAscii(string title)
    {
        var text = new StringBuilder();
        foreach (char c in title.Normalize(NormalizationForm.FormD))
        {
            if (char.GetUnicodeCategory(c) == System.Globalization.UnicodeCategory.NonSpacingMark) continue;
            text.Append(c switch { >= ' ' and < '\x7F' => c, '’' or '‘' => '\'', '–' or '—' => '-', _ => '_' });
        }
        return text.ToString();
    }

    /// <summary>The same name with the other start.</summary>
    public static string Visible(string name) => VisiblePrefix + name[3..];

    public static string Hidden(string name) => HiddenPrefix + name[3..];

    /// <summary>Title for a name: letters without accents, digits and _.</summary>
    public static string Simplify(string title, int maxLength)
    {
        var text = new StringBuilder();
        foreach (char c in ToAscii(title))
        {
            if (char.IsAsciiLetterOrDigit(c)) text.Append(char.ToUpperInvariant(c));
            else if (text.Length > 0 && text[^1] != '_') text.Append('_');
        }
        if (text.Length > maxLength) text.Length = maxLength;
        return text.ToString().Trim('_');
    }

    private static readonly (string[] Words, string Name)[] KnownPrograms =
    [
        (["Open PS2 Loader", "OPL"], "PP.APPS-00001..OPL"),
        (["LaunchELF", "uLE", "wLE"], "PP.APPS-00002..WLE"),
        (["hdl_srv", "hdl_server", "hdl server"], "PP.APPS-00003..HDL"),
        (["SMS", "Simple Media System"], "PP.APPS-00004..SMS"),
        (["GSM"], "PP.APPS-00005..GSM"),
    ];

    /// <summary>Name for a program. Well-known homebrew always gets the same one.</summary>
    /// <param name="exists">Tells whether a name is taken on the drive.</param>
    public static string ForProgram(string title, Func<string, bool>? exists = null)
    {
        foreach (var (words, known) in KnownPrograms) if (Array.Exists(words, w => title.Contains(w, StringComparison.Ordinal))) return known;
        string end = Simplify(title, 16) is { Length: > 0 } simple ? simple : "HOMEBREW";
        for (int number = KnownPrograms.Length + 1; ; number++)
        {
            string name = $"PP.APPS-{number:00000}..{end}";
            if (exists is null || !exists(name)) return name;
        }
    }
}
