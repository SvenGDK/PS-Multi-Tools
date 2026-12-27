using System.Collections.Concurrent;
using System.Collections.Frozen;
using System.Diagnostics.CodeAnalysis;
using System.Globalization;
using System.Runtime.CompilerServices;

namespace PSMultiTools.Core.Languages;

/// <summary>
/// Translates the texts of the program. The source code has the English ones: T("Open folder"), T($"{name} is saved.") or, with a number,
/// T(count, $"{count} file is saved.", $"{count} files are saved."). A text without translation stays English.
/// After changes run Build/Translations, which writes new texts into the files of the folder Translations. See Docs/Translations.md.
/// </summary>
public static class Texts
{
    /// <summary>The signs of Build/PackTranslations.cs between texts, between plural forms, and between an explanation and its text.</summary>
    private const char TextEnd = '\0', FormEnd = '\u0001', ContextEnd = '\u0004';
    private const int MostRemembered = 500;
    private const CompareOptions SearchOptions = CompareOptions.IgnoreCase | CompareOptions.IgnoreNonSpace | CompareOptions.IgnoreKanaType | CompareOptions.IgnoreWidth;
    private static readonly ConcurrentQueue<string> Order = [];
    private static readonly ConcurrentDictionary<string, string> Known = new(StringComparer.Ordinal);
    private static volatile State state = new(Language.English, FrozenDictionary<string, string[]>.Empty);

    private sealed record State(Language Language, FrozenDictionary<string, string[]> Translations, bool ShowsMarks = false)
    {
        public Lazy<LibraryTexts> Library { get; } = new(() => new LibraryTexts(Translations, Language.IsRightToLeft));
    }

    /// <summary>The language of all texts.</summary>
    public static Language Current => state.Language;

    /// <summary>Switches texts, numbers and dates to a language.</summary>
    /// <param name="code">Code of the language, or nothing for the one of the system.</param>
    public static void Use(string? code)
    {
        var chosen = Language.Find(code);
        var language = chosen ?? SystemLanguage.Current;
        state = new State(language, Load(language).ToFrozenDictionary(StringComparer.Ordinal));
        // Without a choice the formats of the computer stay as they are. On macOS they always belong to the language.
        CultureInfo.DefaultThreadCurrentCulture = chosen is null && !language.IsRightToLeft && !OperatingSystem.IsMacOS() ? Language.SystemCulture : language.CultureOn(Language.SystemCulture);
        CultureInfo.DefaultThreadCurrentUICulture = CultureInfo.GetCultureInfo(language.Code);
    }

    /// <summary>Puts marks around every text that comes from here. Tests find the texts that were forgotten this way.</summary>
    internal static void UseMarks() => state = new State(Language.English, FrozenDictionary<string, string[]>.Empty, ShowsMarks: true);

    /// <summary>Translates a text without values.</summary>
    [return: NotNullIfNotNull(nameof(text))]
    public static string? T(string? text) => text is not { Length: > 0 } ? text : state.Translations.TryGetValue(text, out var forms) ? Remember(forms[0], text) : English(text);

    /// <summary>Translates a word that has more than one meaning. The explanation tells which one is meant.</summary>
    public static string T(string text, string explanation) => state.Translations.TryGetValue(KeyOf(text, explanation), out var forms) ? Remember(forms[0], text) : English(text);

    /// <summary>Translates a text with values. When all values are constants, the compiler would join them itself and take the method for texts without values.</summary>
    [OverloadResolutionPriority(1)]
    public static string T(TextBuilder text)
    {
        var now = state;
        string own = text.Text;
        return now.Translations.TryGetValue(own, out var forms) ? Remember(text.Fill(forms[0], now.Language.IsRightToLeft), text, own) : English(text.Fill(own, isRightToLeft: false));
    }

    /// <summary>Translates a text that depends on a number. Both texts need the same values in the same order.</summary>
    public static string T(long count, TextBuilder one, TextBuilder other)
    {
        var now = state;
        var english = count == 1 ? one : other;
        if (!now.Translations.TryGetValue(one.Text, out var forms)) return English(english.Fill(english.Text, isRightToLeft: false));
        return Remember(other.Fill(forms[Math.Min(now.Language.Plural(Math.Abs(count)), forms.Length - 1)], now.Language.IsRightToLeft), english, english.Text);
    }

    /// <summary>Translates a message of LibProsperoPkg. An unknown one stays English.</summary>
    public static string FromLibrary(string message)
    {
        // .NET adds the name of the wrong argument to such an error.
        int argument = message.LastIndexOf(" (Parameter '", StringComparison.Ordinal);
        if (argument > 0) message = message[..argument];
        return state.Library.Value.Find(message) is { } translated ? Remember(translated, message) : English(message);
    }

    /// <summary>Marks a text that is translated later, where it is shown: T(variable).</summary>
    public static string Mark(string text) => text;

    /// <summary>Marks a word that has more than one meaning. The result is only good for T(variable), because it has the explanation in front.</summary>
    public static string Mark(string text, string explanation) => KeyOf(text, explanation);

    /// <summary>Joins words to a list and leaves out empty ones: "a, b, c".</summary>
    public static string ListOf(IEnumerable<string?> words) => Join(state.Language.ListSeparator, ", ", words);

    /// <summary>Joins words that exclude each other: "a or b".</summary>
    public static string AnyOf(IEnumerable<string> words) => words.Aggregate((a, b) => T($"{a} or {b}"));

    /// <summary>The first words of a long list: "a, b, c and 5 more".</summary>
    /// <param name="most">Longer lists are shortened to one word less than this.</param>
    public static string FirstOf(IReadOnlyCollection<string> words, int most = 4)
        => words.Count <= most ? ListOf(words) : T($"{ListOf(words.Take(most - 1))} and {words.Count - most + 1} more");

    /// <summary>Finds a word in a text. Upper and lower case, accents and different forms of the same letter make no difference.</summary>
    public static bool Contains(string text, string word) => CultureInfo.InvariantCulture.CompareInfo.IndexOf(text, word, SearchOptions) >= 0
        || CultureInfo.CurrentCulture.CompareInfo.IndexOf(text, word, SearchOptions) >= 0;

    /// <summary>Joins complete sentences and leaves out empty ones.</summary>
    public static string Sentences(params IEnumerable<string?> sentences) => Join(state.Language.SentenceSeparator, " ", sentences);

    /// <summary>Makes a sentence of a list or a name: "a, b, c."</summary>
    public static string Sentence(string words) => Remember(words + state.Language.SentenceEnd, InEnglish(words) + ".");

    /// <summary>Puts a title in front of a text: "Title: text".</summary>
    public static string Titled(string title, string text) => Join(state.Language.TitleSeparator, ": ", [title, text]);

    /// <summary>The English words of a text that was translated a short time ago. The log file is for the people who look for a fault.</summary>
    public static string InEnglish(string text) => Known.GetValueOrDefault(text, text);

    /// <summary>All translated texts of a language by their English ones.</summary>
    internal static Dictionary<string, string[]> Load(Language language)
    {
        var texts = language.Parent is { } parent ? Load(Language.Find(parent)!) : new Dictionary<string, string[]>(StringComparer.Ordinal);
        string[] english = Packed("english"), translated = Packed(language.Code);
        for (int i = 0; i < translated.Length; i++) if (translated[i].Length > 0) texts[english[i]] = translated[i].Split(FormEnd);
        return texts;
    }

    /// <summary>The texts of a file that Build/PackTranslations.cs has written. All files have the same order.</summary>
    private static string[] Packed(string name)
    {
        using var file = typeof(Texts).Assembly.GetManifestResourceStream($"Translations.{name}");
        if (file is null) return [];
        using var reader = new StreamReader(file);
        return reader.ReadToEnd().Split(TextEnd);
    }

    private static string KeyOf(string text, string explanation) => explanation + ContextEnd + text;

    private static string English(string text)
    {
        int explained = text.IndexOf(ContextEnd);
        if (explained >= 0) text = text[(explained + 1)..];
        return state.ShowsMarks ? $"\u27E6{text}\u27E7" : text;
    }

    private static string Join(string separator, string englishSeparator, IEnumerable<string?> parts)
    {
        string[] texts = [.. parts.Where(p => !string.IsNullOrEmpty(p)).Select(p => p!)];
        return texts.Length == 1 ? texts[0] : Remember(string.Join(separator, texts), string.Join(englishSeparator, texts.Select(InEnglish)));
    }

    private static string Remember(string translated, TextBuilder text, string own) => Remember(translated, text.FillInEnglish(own));

    private static string Remember(string translated, string english)
    {
        if (translated == english || !Known.TryAdd(translated, english)) return translated;
        Order.Enqueue(translated);
        while (Order.Count > MostRemembered && Order.TryDequeue(out string? oldest)) Known.TryRemove(oldest, out _);
        return translated;
    }
}
