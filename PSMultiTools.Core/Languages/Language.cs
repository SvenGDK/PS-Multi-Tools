using System.Globalization;

namespace PSMultiTools.Core.Languages;

/// <summary>A language of the user interface. Its texts are in the folder Translations.</summary>
public sealed class Language
{
    private Language(string code, string name, string culture, Func<long, int> plural, string? parent = null)
        => (Code, Name, Culture, Plural, Parent) = (code, name, culture, plural, parent);

    /// <summary>Region and formats of the computer. The program changes the current culture when another language is chosen, so keep this one for questions about the system.</summary>
    public static CultureInfo SystemCulture { get; } = CultureInfo.CurrentCulture is { NumberFormat.NumberDecimalSeparator: "\u066B" } arabic ? WithPlainNumbers(arabic) : CultureInfo.CurrentCulture;

    /// <summary>Language of the menus of the system as .NET sees it, see <see cref="SystemLanguage"/>.</summary>
    internal static CultureInfo SystemMenuCulture { get; } = CultureInfo.CurrentUICulture;

    /// <summary>The language of the texts in the source code.</summary>
    public static Language English { get; } = new("en", "English", "en-US", Plurals.One);

    /// <summary>All languages in the order of the list in the settings.</summary>
    public static IReadOnlyList<Language> All { get; } =
    [
        new("de", "Deutsch", "de-DE", Plurals.One),
        English,
        new("es", "Español (España)", "es-ES", Plurals.One),
        new("es-419", "Español (Latinoamérica)", "es-MX", Plurals.One, parent: "es"),
        new("fr", "Français", "fr-FR", Plurals.ZeroAndOne),
        new("it", "Italiano", "it-IT", Plurals.One),
        new("nl", "Nederlands", "nl-NL", Plurals.One),
        new("pl", "Polski", "pl-PL", Plurals.Polish),
        new("pt-BR", "Português (Brasil)", "pt-BR", Plurals.ZeroAndOne),
        new("pt-PT", "Português (Portugal)", "pt-PT", Plurals.One, parent: "pt-BR"),
        new("tr", "Türkçe", "tr-TR", Plurals.One),
        new("ru", "Русский", "ru-RU", Plurals.Russian),
        new("ar", "العربية", "ar", Plurals.Arabic),
        new("fa", "فارسی", "fa-IR", Plurals.ZeroAndOne),
        new("ko", "한국어", "ko-KR", Plurals.None),
        new("ja", "日本語", "ja-JP", Plurals.None),
        new("zh-Hans", "简体中文", "zh-CN", Plurals.None),
        new("zh-Hant", "繁體中文", "zh-TW", Plurals.None),
    ];

    /// <summary>Name of the file with the texts, for example "pt-BR".</summary>
    public string Code { get; }

    /// <summary>The language in its own words.</summary>
    public string Name { get; }

    public bool IsRightToLeft => Code is "ar" or "fa";

    /// <summary>Number of forms that a word can have behind a number.</summary>
    public int PluralForms => Plurals.CountOf(Plural);

    /// <summary>Stands between the words of a list.</summary>
    internal string ListSeparator => Code switch { "ar" or "fa" => "، ", "ja" or "zh-Hans" or "zh-Hant" => "、", _ => ", " };

    /// <summary>Stands between a title and its text. French has a space in front of the colon that does not begin a new line.</summary>
    internal string TitleSeparator => Code switch { "fr" => "\u00A0: ", "zh-Hans" or "zh-Hant" => "：", _ => ": " };

    /// <summary>Stands at the end of a sentence.</summary>
    internal string SentenceEnd => Code is "ja" or "zh-Hans" or "zh-Hant" ? "。" : ".";

    /// <summary>Stands between two sentences.</summary>
    internal string SentenceSeparator => Code is "ja" or "zh-Hans" or "zh-Hant" ? "" : " ";

    /// <summary>Formats for numbers and dates when the region of the computer does not fit.</summary>
    internal string Culture { get; }

    /// <summary>Gives the form for a number.</summary>
    internal Func<long, int> Plural { get; }

    /// <summary>The language with the texts that are missing in this one, for example the ones that are the same in Spain and Latin America.</summary>
    internal string? Parent { get; }

    public static Language? Find(string? code) => All.FirstOrDefault(l => l.Code.Equals(code, StringComparison.OrdinalIgnoreCase));

    /// <summary>The best language for a culture of the system, English when there is none.</summary>
    public static Language For(CultureInfo culture) => FindFor(culture) ?? English;

    internal static Language? FindFor(CultureInfo culture)
    {
        // "zh-Hant-TW", "zh_TW" and "zh-TW" are all possible.
        string[] parts = culture.Name.Split('-', '_');
        string region = parts.Skip(1).FirstOrDefault(p => p.Length is 2 or 3)?.ToUpperInvariant() ?? "", script = parts.Skip(1).FirstOrDefault(p => p.Length == 4) ?? "";
        string code = parts[0].ToLowerInvariant() switch
        {
            "es" => region is "" or "ES" or "EA" or "IC" or "GQ" or "AD" or "GI" ? "es" : "es-419",
            "pt" => region is "" or "BR" ? "pt-BR" : "pt-PT",
            "zh" => script.Equals("Hant", StringComparison.OrdinalIgnoreCase) || (script.Length == 0 && region is "TW" or "HK" or "MO") ? "zh-Hant" : "zh-Hans",
            var other => other,
        };
        return Find(code);
    }

    /// <summary>Formats for numbers and dates. The region of the computer stays when the language is spoken there.</summary>
    internal CultureInfo CultureOn(CultureInfo system)
    {
        string language = Code.Split('-')[0];
        if (system.TwoLetterISOLanguageName != language)
        {
            string region = system.Name.Split('-').LastOrDefault(p => p.Length == 2 && p.All(char.IsAsciiLetterUpper)) ?? "";
            system = Known($"{language}-{region}") ?? CultureInfo.GetCultureInfo(Culture);
        }
        return IsRightToLeft ? WithPlainNumbers(system) : system;
    }

    /// <summary>.NET always writes numbers with the digits 0 to 9, so the signs between them have to fit. Arabic regions have the ones for their own digits.</summary>
    private static CultureInfo WithPlainNumbers(CultureInfo system)
    {
        var culture = (CultureInfo)system.Clone();
        (culture.NumberFormat.NumberDecimalSeparator, culture.NumberFormat.NumberGroupSeparator, culture.NumberFormat.NegativeSign) = (".", ",", "-");
        return culture;
    }

    private static CultureInfo? Known(string name)
    {
        try { return CultureInfo.GetCultureInfo(name, predefinedOnly: true); }
        catch (CultureNotFoundException) { return null; }
    }
}
