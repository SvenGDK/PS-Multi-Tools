using System.Text.RegularExpressions;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Library;

/// <summary>File and folder names made from the values of a backup, for example "{title} [{id}]".</summary>
public static partial class Ps5Names
{
    public const string DefaultPattern = "{title} [{id}] [{version}]";

    private static readonly Dictionary<string, Func<Ps5Item, string>> Values = new(StringComparer.OrdinalIgnoreCase)
    {
        ["title"] = i => i.Title,
        ["id"] = i => i.Id,
        ["contentid"] = i => i.ContentId,
        ["version"] = i => i.Version,
        ["firmware"] = i => i.Firmware,
        ["region"] = i => i.Region,
        ["type"] = i => i.Group switch { Ps5Item.Games => "Game", Ps5Item.Applications => "App", Ps5Item.Updates => "Update", Ps5Item.AddOns => "Add-on", var other => other },
    };

    /// <summary>All placeholders for a help text.</summary>
    public static string Placeholders { get; } = string.Join(" ", Values.Keys.Select(k => $"{{{k}}}"));

    /// <summary>Returns an error text for a pattern, or null.</summary>
    public static string? Check(string pattern)
    {
        var used = Placeholder().Matches(pattern);
        if (used.Count == 0) return T($"Use at least one of {Placeholders}.");
        if (used.FirstOrDefault(m => !Values.ContainsKey(m.Groups[1].Value)) is { } unknown) return T($"{unknown.Value} is unknown. Use {Placeholders}.");
        return Placeholder().Replace(pattern, "").AsSpan().ContainsAny("{}/\\") ? T("The name cannot contain / \\ { or }.") : null;
    }

    /// <summary>The new name without folder. Packages keep their extension. Brackets around unknown values are left out.</summary>
    public static string Create(string pattern, Ps5Item item)
    {
        string name = Placeholder().Replace(pattern, m => Values.TryGetValue(m.Groups[1].Value, out var value) ? Trademarks().Replace(value(item), "").Trim() : m.Value);
        name = string.Join(' ', EmptyBrackets().Replace(name, "").Split(' ', StringSplitOptions.RemoveEmptyEntries));
        string clean = FileNames.Clean(name, item.Id.Length > 0 ? item.Id : "backup");
        return item.Source == Ps5Source.Package ? clean + ".pkg" : clean;
    }

    [GeneratedRegex(@"\{(\w+)\}", RegexOptions.CultureInvariant)]
    private static partial Regex Placeholder();

    [GeneratedRegex("[™®©]")]
    private static partial Regex Trademarks();

    [GeneratedRegex(@"\[\s*\]|\(\s*\)")]
    private static partial Regex EmptyBrackets();
}
