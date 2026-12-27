namespace PSMultiTools.Core.Ps5;

/// <summary>A language or country with the code used in the files.</summary>
public sealed record JsonRegion(string Code, string Name)
{
    public string Name { get => T(field); init; } = Name;

    public override string ToString() => $"{Name} ({Code})";
}

/// <summary>The languages and countries a PS5 knows.</summary>
public static class JsonRegions
{
    public const string DefaultLanguage = "defaultLanguage";
    public const string DefaultAge = "default";
    public const string TitleName = "titleName";

    /// <summary>Sorted by code, as in the files.</summary>
    public static IReadOnlyList<JsonRegion> Languages { get; } =
    [
        new("ar-AE", Mark("Arabic")), new("cs-CZ", Mark("Czech")), new("da-DK", Mark("Danish")), new("de-DE", Mark("German")), new("el-GR", Mark("Greek")), new("en-GB", Mark("English (UK)")),
        new("en-US", Mark("English (US)")), new("es-419", Mark("Spanish (Latin America)")), new("es-ES", Mark("Spanish (Spain)")), new("fi-FI", Mark("Finnish")),
        new("fr-CA", Mark("French (Canada)")), new("fr-FR", Mark("French (France)")), new("hu-HU", Mark("Hungarian")), new("id-ID", Mark("Indonesian")), new("it-IT", Mark("Italian")),
        new("ja-JP", Mark("Japanese")), new("ko-KR", Mark("Korean")), new("nl-NL", Mark("Dutch")), new("no-NO", Mark("Norwegian")), new("pl-PL", Mark("Polish")), new("pt-BR", Mark("Portuguese (Brazil)")),
        new("pt-PT", Mark("Portuguese (Portugal)")), new("ro-RO", Mark("Romanian")), new("ru-RU", Mark("Russian")), new("sv-SE", Mark("Swedish")), new("th-TH", Mark("Thai")), new("tr-TR", Mark("Turkish")),
        new("vi-VN", Mark("Vietnamese")), new("zh-Hans", Mark("Chinese (simplified)")), new("zh-Hant", Mark("Chinese (traditional)")),
    ];

    /// <summary>The countries with an own age limit, sorted by code.</summary>
    public static IReadOnlyList<JsonRegion> Countries { get; } =
    [
        new("AE", Mark("United Arab Emirates")), new("AR", Mark("Argentina")), new("AT", Mark("Austria")), new("AU", Mark("Australia")), new("BE", Mark("Belgium")), new("BG", Mark("Bulgaria")),
        new("BH", Mark("Bahrain")), new("BO", Mark("Bolivia")), new("BR", Mark("Brazil")), new("CA", Mark("Canada")), new("CH", Mark("Switzerland")), new("CL", Mark("Chile")), new("CN", Mark("China")),
        new("CO", Mark("Colombia")), new("CR", Mark("Costa Rica")), new("CY", Mark("Cyprus")), new("CZ", Mark("Czechia")), new("DE", Mark("Germany")), new("DK", Mark("Denmark")), new("EC", Mark("Ecuador")),
        new("ES", Mark("Spain")), new("FI", Mark("Finland")), new("FR", Mark("France")), new("GB", Mark("United Kingdom")), new("GR", Mark("Greece")), new("GT", Mark("Guatemala")), new("HK", Mark("Hong Kong")),
        new("HN", Mark("Honduras")), new("HR", Mark("Croatia")), new("HU", Mark("Hungary")), new("ID", Mark("Indonesia")), new("IE", Mark("Ireland")), new("IL", Mark("Israel")), new("IN", Mark("India")),
        new("IS", Mark("Iceland")), new("IT", Mark("Italy")), new("JP", Mark("Japan")), new("KR", Mark("South Korea")), new("KW", Mark("Kuwait")), new("LB", Mark("Lebanon")), new("LU", Mark("Luxembourg")),
        new("MT", Mark("Malta")), new("MX", Mark("Mexico")), new("MY", Mark("Malaysia")), new("NI", Mark("Nicaragua")), new("NL", Mark("Netherlands")), new("NO", Mark("Norway")), new("NZ", Mark("New Zealand")),
        new("OM", Mark("Oman")), new("PA", Mark("Panama")), new("PE", Mark("Peru")), new("PL", Mark("Poland")), new("PT", Mark("Portugal")), new("PY", Mark("Paraguay")), new("QA", Mark("Qatar")),
        new("RO", Mark("Romania")), new("RU", Mark("Russia")), new("SA", Mark("Saudi Arabia")), new("SE", Mark("Sweden")), new("SG", Mark("Singapore")), new("SI", Mark("Slovenia")), new("SK", Mark("Slovakia")),
        new("SV", Mark("El Salvador")), new("TH", Mark("Thailand")), new("TR", Mark("Turkey")), new("TW", Mark("Taiwan")), new("UA", Mark("Ukraine")), new("US", Mark("United States")),
        new("UY", Mark("Uruguay")), new("ZA", Mark("South Africa")),
    ];

    /// <summary>Name of a language, or the code itself when it is unknown.</summary>
    public static string LanguageName(string code) => Languages.FirstOrDefault(l => l.Code == code)?.Name ?? code;

    public static string CountryName(string code) => code == DefaultAge ? T("All other countries") : Countries.FirstOrDefault(c => c.Code == code)?.Name ?? code;
}
