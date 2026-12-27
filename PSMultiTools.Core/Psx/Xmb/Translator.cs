using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using System.Text.Json.Serialization;
using System.Text.RegularExpressions;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Net;

namespace PSMultiTools.Core.Psx.Xmb;

/// <summary>A language of the translation service.</summary>
public sealed record TranslationLanguage(string Code, string Name)
{
    public override string ToString() => $"{Name} ({Code})";
}

/// <summary>Address and key of a LibreTranslate server.</summary>
/// <param name="Pause">Waiting time before each request, and three times as long before every fifth. Public servers block faster clients.</param>
public sealed record TranslationService(string Address, string Key, TimeSpan Pause);

/// <summary>Translates the texts of a file with a LibreTranslate server.</summary>
public sealed partial class Translator(TranslationService service, HttpClient? client = null)
{
    private const int LongPauseEvery = 5;
    private readonly HttpClient http = client ?? Http.Web;

    public static IReadOnlyList<TranslationLanguage> Languages =>
    [
        .. new (string Code, string Name)[]
        {
            ("ar", T("Arabic")), ("az", T("Azerbaijani")), ("bg", T("Bulgarian")), ("bn", T("Bengali")), ("ca", T("Catalan")), ("cs", T("Czech")), ("da", T("Danish")), ("de", T("German")), ("el", T("Greek")), ("en", T("English")),
            ("eo", T("Esperanto")), ("es", T("Spanish")), ("et", T("Estonian")), ("fa", T("Persian")), ("fi", T("Finnish")), ("fr", T("French")), ("ga", T("Irish")), ("he", T("Hebrew")), ("hi", T("Hindi")), ("hu", T("Hungarian")),
            ("id", T("Indonesian")), ("it", T("Italian")), ("ja", T("Japanese")), ("ko", T("Korean")), ("lt", T("Lithuanian")), ("lv", T("Latvian")), ("ms", T("Malay")), ("nb", T("Norwegian")), ("nl", T("Dutch")), ("pl", T("Polish")),
            ("pt", T("Portuguese")), ("ro", T("Romanian")), ("ru", T("Russian")), ("sk", T("Slovak")), ("sl", T("Slovenian")), ("sq", T("Albanian")), ("sr", T("Serbian")), ("sv", T("Swedish")), ("th", T("Thai")), ("tl", T("Tagalog")),
            ("tr", T("Turkish")), ("uk", T("Ukrainian")), ("ur", T("Urdu")), ("vi", T("Vietnamese")), ("zh", T("Chinese (simplified)")), ("zt", T("Chinese (traditional)")),
        }.Select(l => new TranslationLanguage(l.Code, l.Name)).OrderBy(l => l.Name, StringComparer.CurrentCultureIgnoreCase),
    ];

    private sealed record Request(string q, string source, string target, string format, string? api_key);

    private sealed record Answer(string? translatedText, string? error);

    private sealed record ServerLanguage(string code);

    [JsonSourceGenerationOptions(DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull)]
    [JsonSerializable(typeof(Request))]
    [JsonSerializable(typeof(Answer))]
    [JsonSerializable(typeof(List<ServerLanguage>))]
    private sealed partial class TranslatorJson : JsonSerializerContext;

    /// <summary>Translates all texts and returns the new content of the file. Texts that lose a placeholder such as %s stay unchanged.</summary>
    /// <returns>The new text, the number of translated texts and the number of texts that were left out.</returns>
    public async Task<(string Text, int Translated, int Skipped)> TranslateAsync(string text, XmbSyntax syntax, string language, Operation operation)
    {
        var strings = XmbStrings.Find(text, syntax);
        if (strings.Count == 0) throw new UserException(T("The file has no texts to translate."));
        operation.Begin(T("Connecting to the translation service"));
        string target = await FindLanguageAsync(language, operation.Token).ConfigureAwait(false);

        var known = new Dictionary<string, string?>();
        for (int i = 0, requests = 0; i < strings.Count; i++)
        {
            string value = strings[i].Text;
            operation.Report(i, strings.Count, T($"Translating {i + 1} of {strings.Count}"));
            if (known.ContainsKey(value)) continue;
            var pause = requests > 0 && requests % LongPauseEvery == 0 ? service.Pause * 3 : service.Pause;
            if (pause > TimeSpan.Zero) await Task.Delay(pause, operation.Token).ConfigureAwait(false);
            string translated = await RequestAsync(value, target, operation.Token).ConfigureAwait(false);
            requests++;
            bool usable = translated.Length > 0 && Placeholders(value).SequenceEqual(Placeholders(translated));
            known[value] = usable ? translated : null;
            operation.Log(usable ? $"{value}  =  {translated}" : T($"{value}  (not changed because the translation lost a placeholder)"));
        }

        // From the end to the start, so the positions in front stay correct.
        foreach (var entry in strings.Reverse())
            if (known[entry.Text] is { } translation) text = XmbStrings.Replace(text, entry, translation, syntax);
        operation.Report(1, 1);
        int skipped = strings.Count(s => known[s.Text] is null);
        return (text, strings.Count - skipped, skipped);
    }

    /// <summary>Asks the server for its languages, which also shows that it works. New versions use other codes for Chinese.</summary>
    private async Task<string> FindLanguageAsync(string language, CancellationToken token)
    {
        using var response = await SendAsync(new HttpRequestMessage(HttpMethod.Get, Address("languages")), token).ConfigureAwait(false);
        List<ServerLanguage> languages;
        try { languages = await response.Content.ReadFromJsonAsync(TranslatorJson.Default.ListServerLanguage, token).ConfigureAwait(false) ?? []; }
        catch (JsonException ex) { throw new UserException(T($"{service.Address} is not a LibreTranslate server."), ex); }
        string[] names = language switch { "zt" => ["zt", "zh-Hant"], "zh" => ["zh", "zh-Hans"], "pt" => ["pt", "pt-BR"], _ => [language] };
        return names.FirstOrDefault(n => languages.Any(l => l.code.Equals(n, StringComparison.OrdinalIgnoreCase))) ?? throw new UserException(T($"The translation service does not know this language. It offers: {ListOf(languages.Select(l => l.code))}."));
    }

    private async Task<string> RequestAsync(string text, string target, CancellationToken token)
    {
        using var message = new HttpRequestMessage(HttpMethod.Post, Address("translate"))
        {
            Content = JsonContent.Create(new Request(text, "auto", target, "text", service.Key.Length > 0 ? service.Key : null), TranslatorJson.Default.Request),
        };
        using var response = await SendAsync(message, token).ConfigureAwait(false);
        var answer = await response.Content.ReadFromJsonAsync(TranslatorJson.Default.Answer, token).ConfigureAwait(false);
        return answer?.translatedText?.Trim() ?? "";
    }

    private async Task<HttpResponseMessage> SendAsync(HttpRequestMessage message, CancellationToken token)
    {
        using var limit = CancellationTokenSource.CreateLinkedTokenSource(token);
        limit.CancelAfter(TimeSpan.FromSeconds(60));
        HttpResponseMessage response;
        try { response = await http.SendAsync(message, limit.Token).ConfigureAwait(false); }
        catch (HttpRequestException ex) { throw new UserException(T($"The translation service {service.Address} cannot be reached. Check the address."), ex); }
        catch (OperationCanceledException) when (!token.IsCancellationRequested) { throw new UserException(T($"The translation service {service.Address} does not answer.")); }
        if (response.IsSuccessStatusCode) return response;

        string detail = "";
        try { detail = (await response.Content.ReadFromJsonAsync(TranslatorJson.Default.Answer, token).ConfigureAwait(false))?.error ?? ""; }
        catch (JsonException) { /* The answer is a web page. */ }
        var status = response.StatusCode;
        response.Dispose();
        throw new UserException(status switch
        {
            HttpStatusCode.TooManyRequests => T("The translation service allows no more requests for now. Wait a few minutes or use a longer pause."),
            HttpStatusCode.Forbidden or HttpStatusCode.BadRequest when detail.Length > 0 => T($"The translation service refused the request: {detail}"),
            _ => Sentences(T($"The translation service answered with error {(int)status}."), detail),
        });
    }

    private string Address(string path)
    {
        string address = service.Address.Trim();
        if (!Uri.TryCreate(address, UriKind.Absolute, out var uri) || uri.Scheme is not ("http" or "https")) throw new UserException(T("Enter the address of a LibreTranslate server, for example http://localhost:5000."));
        // The address of version 16 pointed directly to the function.
        address = address.TrimEnd('/');
        if (address.EndsWith("/translate", StringComparison.OrdinalIgnoreCase)) address = address[..^"/translate".Length];
        return $"{address}/{path}";
    }

    private static IEnumerable<string> Placeholders(string text) => Placeholder().Matches(text).Select(m => m.Value).Order(StringComparer.Ordinal);

    [GeneratedRegex(@"%[-+ #0]*\d*(?:\.\d+)?[a-zA-Z]|\{\d+\}|%%")]
    private static partial Regex Placeholder();
}
