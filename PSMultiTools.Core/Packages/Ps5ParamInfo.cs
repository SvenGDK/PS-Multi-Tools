using System.Globalization;
using System.Text.Json;
using System.Text.Json.Nodes;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Packages;

/// <summary>The values of a PS5 param.json that are shown to the user. For editing use the JSON itself, so unknown keys stay.</summary>
public sealed class Ps5ParamInfo
{
    private static readonly JsonDocumentOptions Tolerant = new() { AllowTrailingCommas = true, CommentHandling = JsonCommentHandling.Skip, AllowDuplicateProperties = false };
    private static readonly JsonSerializerOptions Readable = new() { WriteIndented = true, Encoder = System.Text.Encodings.Web.JavaScriptEncoder.UnsafeRelaxedJsonEscaping };

    private Ps5ParamInfo(JsonObject root) => Root = root;

    public JsonObject Root { get; }

    public string ContentId => Text("contentId");
    public string TitleId => Text("titleId") is { Length: > 0 } id ? id : TitleIdOf(ContentId);
    public string ConceptId => Text("conceptId");
    public string ContentVersion => Text("contentVersion");
    public string MasterVersion => Text("masterVersion");
    public string SdkVersion => Text("sdkVersion");
    public string RequiredSystemVersion => Text("requiredSystemSoftwareVersion");
    public string DrmType => Text("applicationDrmType");
    public string DeeplinkUri => Text("deeplinkUri");

    /// <summary>applicationCategoryType, null when missing.</summary>
    public long? Category => Root["applicationCategoryType"] is JsonValue value && value.TryGetValue(out long number) ? number : null;

    /// <summary>"Game", "Media app", ... or "" when there is no category.</summary>
    public string CategoryText => Category is { } category ? DescribeCategory(category) : "";

    /// <summary>Required firmware as "09.00", "" when any version is fine.</summary>
    public string RequiredFirmware => FirmwareText(RequiredSystemVersion);

    /// <summary>The title in the default language, else in English, else in any language.</summary>
    public string Title
    {
        get
        {
            if (Root["localizedParameters"] is not JsonObject languages) return "";
            string[] order = [TextOf(languages["defaultLanguage"]), "en-US", "en-GB", "ja-JP", "ko-KR", "zh-Hant", "zh-Hans", "ar-AE", .. languages.Select(l => l.Key)];
            return order.Select(l => languages[l] is JsonObject language ? TextOf(language["titleName"]).Trim() : "").FirstOrDefault(t => t.Length > 0) ?? "";
        }
    }

    /// <summary>Reads the text of a param.json. Fails with a clear message when it is no JSON object.</summary>
    public static Ps5ParamInfo Parse(string json)
    {
        try
        {
            return JsonNode.Parse(json.Trim('\uFEFF', '\0', ' ', '\r', '\n', '\t'), documentOptions: Tolerant) is JsonObject root ? new Ps5ParamInfo(root)
                : throw new UserException(T("param.json has no content."));
        }
        catch (JsonException ex) { throw new UserException(Sentences(T("param.json is damaged."), UserException.PlaceOf(ex)), ex); }
    }

    /// <summary>The complete param.json with all unknown keys, in the form the publishing tools write it.</summary>
    public string ToJson() => Root.ToJsonString(Readable);

    /// <summary>"0x0451000000000000" becomes "04.51", "0x0200000900000000" becomes "02.00.00.09". Zero and unreadable values become "".</summary>
    public static string FirmwareText(string version)
    {
        string digits = version.StartsWith("0x", StringComparison.OrdinalIgnoreCase) ? version[2..] : version;
        if (digits.Length is 0 or > 16 || !ulong.TryParse(digits, NumberStyles.AllowHexSpecifier, CultureInfo.InvariantCulture, out ulong value) || value == 0) return "";
        // Short values such as 0x09000000 hold the same digits without the second half.
        string full = digits.Length <= 8 ? digits.PadLeft(8, '0') : digits.PadLeft(16, '0')[..8];
        int parts = full[4..] == "0000" ? 2 : full[6..] == "00" ? 3 : 4;
        return string.Join('.', Enumerable.Range(0, parts).Select(i => full.Substring(i * 2, 2)));
    }

    public static string DescribeCategory(long category) => category switch
    {
        0 => Mark("Game"),
        65536 => Mark("Media app"),
        65792 => Mark("RNPS media app"),
        131328 => Mark("System built-in app"),
        131584 => Mark("Big daemon"),
        16777216 => "ShellUI",
        33554432 => Mark("Daemon"),
        67108864 => "ShellApp",
        _ => T($"Unknown ({category})"),
    };

    /// <summary>"UP9000-PPSA01234_00-SAMPLEPACKAGE001" becomes "PPSA01234".</summary>
    public static string TitleIdOf(string contentId) => contentId.Length >= 16 && contentId[6] == '-' ? contentId.Substring(7, 9) : "";

    /// <summary>Region of the store a content ID belongs to, "" when unknown.</summary>
    public static string RegionOf(string contentId) => contentId.Length == 0 ? "" : contentId[0] switch
    {
        'U' => Mark("America"),
        'E' => Mark("Europe"),
        'J' => Mark("Japan"),
        'H' => Mark("Asia"),
        'K' => Mark("Korea"),
        'C' => Mark("China"),
        'I' => Mark("International"),
        _ => "",
    };

    private string Text(string key) => TextOf(Root[key]);

    private static string TextOf(JsonNode? node) => node is JsonValue value ? value.GetValueKind() == JsonValueKind.String ? value.GetValue<string>() : value.ToJsonString() : "";
}
