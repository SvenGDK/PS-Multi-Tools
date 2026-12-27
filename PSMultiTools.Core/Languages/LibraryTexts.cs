using System.Text.RegularExpressions;

namespace PSMultiTools.Core.Languages;

/// <summary>
/// Translates the messages of LibProsperoPkg, which are always English and contain their values already. The files of the folder Translations
/// have the pattern of every message, for example "{0} is missing.", with <see cref="Context"/> as explanation.
/// </summary>
internal sealed class LibraryTexts
{
    public const string Context = "LibProsperoPkg";
    private const string Start = "LibProsperoPkg\u0004";
    private readonly Dictionary<string, string> plain = new(StringComparer.Ordinal);
    private readonly List<(Regex Pattern, int Letters, string Translation)> patterns = [];
    private readonly bool isRightToLeft;

    public LibraryTexts(IEnumerable<KeyValuePair<string, string[]>> translations, bool isRightToLeft)
    {
        this.isRightToLeft = isRightToLeft;
        foreach (var (key, forms) in translations.Where(t => t.Key.StartsWith(Start, StringComparison.Ordinal)))
        {
            string text = key[Start.Length..];
            string[] parts = Regex.Split(text, @"\{\d+\}");
            if (parts.Length == 1) { plain[Unescape(text)] = Unescape(forms[0]); continue; }
            string pattern = string.Join("(.+?)", parts.Select(p => Regex.Escape(Unescape(p))));
            patterns.Add((new Regex($"^{pattern}$", RegexOptions.CultureInvariant | RegexOptions.Singleline), parts.Sum(p => p.Length), forms[0]));
        }
        // A message can fit to several patterns. The one with the most words in common is the right one.
        patterns.Sort((a, b) => b.Letters.CompareTo(a.Letters));
    }

    /// <summary>The translated message, or null when it is not known.</summary>
    public string? Find(string message)
    {
        if (plain.TryGetValue(message, out string? text)) return text;
        foreach (var (pattern, _, translation) in patterns)
            if (pattern.Match(message) is { Success: true } match) return Fill(translation, [.. match.Groups.Values.Skip(1).Select(g => Find(g.Value) ?? g.Value)]);
        return null;
    }

    private string Fill(string translation, string[] values) => Unescape(Regex.Replace(translation, @"\{(\d+)\}",
        m => int.Parse(m.Groups[1].ValueSpan, System.Globalization.CultureInfo.InvariantCulture) is var index && index < values.Length ? isRightToLeft ? $"\u2068{values[index]}\u2069" : values[index] : m.Value));

    private static string Unescape(string text) => text.Replace("{{", "{", StringComparison.Ordinal).Replace("}}", "}", StringComparison.Ordinal);
}
