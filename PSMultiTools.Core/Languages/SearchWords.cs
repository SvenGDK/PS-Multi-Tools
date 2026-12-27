namespace PSMultiTools.Core.Languages;

/// <summary>
/// The words of a search. Most languages change the endings of words, for example "trophy" and "trophies", so a word only has to begin like
/// a word of the text. Names such as PARAM.SFO, and languages that write without spaces, are compared completely.
/// </summary>
public sealed class SearchWords
{
    private const int LeastLetters = 3, MostTries = 3;
    private readonly string[] words, beginnings;

    private SearchWords(string text, int less)
    {
        words = text.Split(default(char[]), StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);
        beginnings = [.. words.Select(w => BeginningOf(w, less))];
    }

    /// <summary>Searches with shorter and shorter beginnings until something is found.</summary>
    /// <returns>Nothing when the text is empty.</returns>
    public static IReadOnlyList<T> Find<T>(string text, Func<SearchWords, IEnumerable<T>> search)
    {
        if (string.IsNullOrWhiteSpace(text)) return [];
        for (int less = 0; less < MostTries; less++)
            if (search(new SearchWords(text, less)).ToList() is { Count: > 0 } found) return found;
        return [];
    }

    /// <summary>True when the text has all words.</summary>
    public bool FitIn(string text) => beginnings.All(b => Texts.Contains(text, b));

    /// <summary>Compares two texts that both fit. A complete word counts more than its beginning.</summary>
    public int HitsIn(string text) => words.Count(w => Texts.Contains(text, w)) + beginnings.Count(b => Texts.Contains(text, b));

    private static string BeginningOf(string word, int less)
    {
        if (!word.All(char.IsLetter) || word.Any(IsEastAsian)) return word;
        int ending = word.Length switch { > 7 => 3, 7 => 2, > 4 => 1, 4 when IsCyrillic(word[^1]) => 1, _ => 0 };
        return word[..Math.Min(word.Length, Math.Max(LeastLetters, word.Length - ending - less))];
    }

    private static bool IsCyrillic(char letter) => letter is >= '\u0400' and <= '\u04FF';

    private static bool IsEastAsian(char letter) => letter is (>= '\u1100' and <= '\u11FF') or >= '\u2E80' and <= '\uD7FF' or >= '\uF900' and <= '\uFAFF' or >= '\uFF00';
}
