using System.Text.RegularExpressions;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;

namespace PSMultiTools.Core.Files;

/// <summary>A placeholder for a pattern.</summary>
/// <param name="Name">Name between the braces.</param>
/// <param name="Description">What it is replaced with.</param>
public sealed record PatternField(string Name, string Description)
{
    public string Description { get => T(field); init; } = Description;

    public string Token => "{" + Name + "}";
}

/// <summary>
/// A pattern for file names such as "{Title} [{Id}]". The words of version 16 (GAMETITLE, GAMEID, REGION, EXTENSION) work too. The extension always stays.
/// </summary>
public static partial class NamePattern
{
    private const int MaxLength = 180;

    public static IReadOnlyList<PatternField> Fields { get; } =
    [
        new("Title", Mark("Title of the game")), new("Id", Mark("Title ID, for example BLES01234")), new("Region", Mark("Europe, USA, Japan, Asia, Korea or China")), new("Version", Mark("Version of the game")),
        new("Type", Mark("Game, Update or Add-on")), new("Console", "PS3, PS4, ..."), new("ContentId", Mark("Content ID of a package")), new("Firmware", Mark("Lowest firmware")),
        new("Redump", Mark("PS3 discs: title, region and languages from the Redump database")), new("Name", Mark("Current name without extension")),
    ];

    /// <summary>Patterns to choose from. The first five are those of version 16.</summary>
    public static IReadOnlyList<(string Name, string Pattern)> Presets { get; } =
    [
        (Mark("Title"), "{Title}"),
        (Mark("Title [ID]"), "{Title} [{Id}]"),
        (Mark("Title (ID)"), "{Title} ({Id})"),
        (Mark("ID-[Title]"), "{Id}-[{Title}]"),
        (Mark("Redump name"), "{Redump}"),
        (Mark("Title (Region) [ID]"), "{Title} ({Region}) [{Id}]"),
        (Mark("Title [ID] [Type] [Version]"), "{Title} [{Id}] [{Type}] [v{Version}]"),
    ];

    /// <summary>Says what is wrong with a pattern, or null.</summary>
    public static string? Check(string pattern)
    {
        pattern = Modern(pattern);
        if (pattern.Trim().Length == 0) return T("Enter a pattern, for example {Title} [{Id}].");
        foreach (Match match in Token().Matches(pattern))
            if (Fields.All(f => !f.Name.Equals(match.Groups[1].Value, StringComparison.OrdinalIgnoreCase))) return T($"There is no field {match.Value}.");
        if (Token().Replace(pattern, "").IndexOfAny(['{', '}', '/', '\\']) >= 0) return T("Use { and } only for fields. The characters / and \\ are not allowed.");
        if (!Token().IsMatch(pattern)) return T("The pattern needs at least one field, for example {Title}. Otherwise all names would be the same.");
        return pattern.Contains("{Redump}", StringComparison.OrdinalIgnoreCase) && !File.Exists(RedumpTitles.File)
            ? T($"The table with the Redump names is missing. Put {Path.GetFileName(RedumpTitles.File)} into {Path.GetDirectoryName(RedumpTitles.File)}.") : null;
    }

    /// <summary>
    /// The new name without extension. <paramref name="problem"/> says why there is none, for example because a value is missing.
    /// </summary>
    public static string? Apply(string pattern, BackupInfo info, string presentName, Func<string?> redumpName, out string? problem)
    {
        string? missing = null;
        bool hasValue = false;
        string name = Token().Replace(Modern(pattern), match =>
        {
            string field = Fields.First(f => f.Name.Equals(match.Groups[1].Value, StringComparison.OrdinalIgnoreCase)).Name;
            string? value = field switch
            {
                "Title" => info.Title,
                "Id" => info.Id,
                "Region" => info.Region,
                "Version" => info.Version,
                "Type" => info.Type,
                "Console" => NameOf(info.Console),
                "ContentId" => info.ContentId,
                "Firmware" => info.Firmware,
                "Redump" => redumpName(),
                _ => presentName,
            };
            // A name without its main part makes no sense. Other missing values only leave a gap.
            if (string.IsNullOrEmpty(value) && field is "Title" or "Id" or "Redump" or "ContentId") missing ??= field;
            hasValue |= !string.IsNullOrEmpty(value);
            return CleanValue(value ?? "");
        });
        problem = missing switch
        {
            "Title" => info.TitleProblem ?? T("It has no title."),
            "Id" => T("It has no title ID."),
            "ContentId" => T("It has no content ID."),
            "Redump" => info.Console != ConsoleId.PS3 ? T("Redump names are only available for PS3 discs.") : T($"The Redump table has no name for {info.Id}."),
            _ => hasValue ? null : T("None of the fields has a value."),
        };
        if (problem is not null) return null;
        // Brackets around missing values disappear.
        for (string before = ""; before != name;) (before, name) = (name, EmptyBrackets().Replace(name, " "));
        name = Spaces().Replace(name, " ").Trim(' ', '-', '_', '.');
        if (name.Length > MaxLength) name = name[..MaxLength].TrimEnd();
        if (name.Length == 0) { problem = T("The new name would be empty."); return null; }
        return FileNames.Clean(name, presentName);
    }

    /// <summary>Translates the words of version 16 into fields.</summary>
    public static string Modern(string pattern)
        => OldWord().Replace(OldExtension().Replace(pattern, ""), match => match.Value switch { "GAMETITLE" => "{Title}", "GAMEID" => "{Id}", _ => "{Region}" });

    public static string NameOf(ConsoleId console) => console == ConsoleId.Vita ? "PS Vita" : console.ToString();

    /// <summary>Characters that are not allowed in file names, replaced so that the text stays readable: "A: B" becomes "A - B".</summary>
    private static string CleanValue(string value) => Colon().Replace(value, " - ").Replace(':', '-').Replace('/', '-').Replace('\\', '-').Replace('|', '-').Replace('"', '\'')
        .Replace("?", "", StringComparison.Ordinal).Replace("*", "", StringComparison.Ordinal).Replace("<", "", StringComparison.Ordinal).Replace(">", "", StringComparison.Ordinal);

    [GeneratedRegex(@"\{(\w+)\}")]
    private static partial Regex Token();

    [GeneratedRegex(@"(?<!\{)(GAMETITLE|GAMEID|REGION)(?!\})")]
    private static partial Regex OldWord();

    [GeneratedRegex(@"\.?EXTENSION")]
    private static partial Regex OldExtension();

    [GeneratedRegex(@"\s*:\s+")]
    private static partial Regex Colon();

    [GeneratedRegex(@"\s*(\(\s*v?\s*\)|\[\s*v?\s*\])\s*")]
    private static partial Regex EmptyBrackets();

    [GeneratedRegex(@"\s+")]
    private static partial Regex Spaces();
}
