using System.Text.Json;
using System.Text.Json.Nodes;

namespace PSMultiTools.Core.Ps5;

/// <summary>What a value is, and with that which editor fits.</summary>
public enum JsonKeyType
{
    Text,

    /// <summary>Whole number.</summary>
    Number,

    /// <summary>One of several fixed texts or numbers.</summary>
    Choice,

    /// <summary>true or false.</summary>
    Switch,

    /// <summary>Firmware as text with 16 hexadecimal digits, for example "0x0451000000000000".</summary>
    Firmware,

    /// <summary>List of texts.</summary>
    List,

    /// <summary>List of objects with one text, the kind of activity.</summary>
    Intents,

    /// <summary>Titles by language with the default language.</summary>
    Languages,

    /// <summary>Ages by country.</summary>
    Ages,
}

/// <summary>An allowed value. <see cref="Json"/> is the value as JSON text, for example "\"free\"" or "65536".</summary>
public sealed record JsonChoice(string Json, string Label)
{
    public string Label { get => T(field); init; } = Label;

    /// <summary>The value without quotes, for the page.</summary>
    public string Text => Json.Trim('"');
}

/// <summary>A known key of param.json or manifest.json.</summary>
public sealed class JsonKey(string path, string label, JsonKeyType type)
{
    /// <summary>For example "titleId" or "pubtools.toolVersion".</summary>
    public string Path => path;

    public string[] Parts { get; } = path.Split('.');

    public string Label => T(label);

    public JsonKeyType Type => type;

    public string? Help { get => T(field); init; }

    public IReadOnlyList<JsonChoice> Choices { get; init; } = [];

    /// <summary>JSON text of the value a new entry starts with.</summary>
    public string Start { get; init; } = type switch
    {
        JsonKeyType.Number => "0",
        JsonKeyType.Switch => "false",
        JsonKeyType.Firmware => "\"0x0100000000000000\"",
        JsonKeyType.List or JsonKeyType.Intents => "[]",
        JsonKeyType.Languages => "{\"defaultLanguage\":\"en-US\",\"en-US\":{\"titleName\":\"Title\"}}",
        JsonKeyType.Ages => "{\"default\":0}",
        _ => "\"\"",
    };

    /// <summary>Returns an error text for a value that is not allowed, or null. For lists it checks each entry.</summary>
    public Func<string, string?>? Check { get; init; }

    /// <summary>Entries of a list are filled with blanks up to this length, 0 for no change.</summary>
    public int EntryLength { get; init; }

    public JsonNode? CreateStart() => JsonNode.Parse(Start);

    /// <summary>What is wrong with a value, or null.</summary>
    public string? Problem(JsonNode? value) => type switch
    {
        JsonKeyType.Number when !IsWholeNumber(value) => T("The value has to be a whole number."),
        JsonKeyType.Switch when value is not JsonValue flag || flag.GetValueKind() is not (JsonValueKind.True or JsonValueKind.False) => T("The value has to be true or false."),
        JsonKeyType.List or JsonKeyType.Intents when value is not JsonArray => T("The value has to be a list."),
        JsonKeyType.Languages or JsonKeyType.Ages when value is not JsonObject => T("The value has to be a group of values."),
        JsonKeyType.Text or JsonKeyType.Firmware when value is not JsonValue text || text.GetValueKind() != JsonValueKind.String => T("The value has to be text."),
        JsonKeyType.Choice when !Choices.Any(c => c.Json == value?.ToJsonString()) => T($"Known values: {ListOf(Choices.Select(c => c.Json.Trim('"')))}."),
        JsonKeyType.List => ((JsonArray)value!).Select(v => v.AsText().Trim()).Where(t => t.Length > 0)
            .Select(t => Check?.Invoke(t) is { } error ? Titled(t, error) : null).FirstOrDefault(e => e is not null),
        JsonKeyType.Text or JsonKeyType.Number or JsonKeyType.Firmware => Check?.Invoke(value.AsText().Trim()),
        _ => null,
    };

    private static bool IsWholeNumber(JsonNode? value) => value is JsonValue number && number.GetValueKind() == JsonValueKind.Number && number.TryGetValue(out long _);
}

/// <summary>Keys that belong together.</summary>
public sealed record JsonKeyGroup(string Name, IReadOnlyList<JsonKey> Keys)
{
    public string Name { get => T(field); init; } = Name;
}

/// <summary>A file to start with.</summary>
public sealed record JsonTemplate(string Name, string Description, Func<string> Text)
{
    public string Name { get => T(field); init; } = Name;

    public string Description { get => T(field); init; } = Description;
}

/// <summary>Something in a file that needs attention.</summary>
public sealed record JsonIssue(string Path, string Text);

/// <summary>What the program knows about param.json or manifest.json.</summary>
public sealed class JsonFileType(string fileName, IReadOnlyList<JsonKeyGroup> groups, IReadOnlyList<JsonTemplate> templates, Func<JsonObject, IEnumerable<JsonIssue>> checkTogether)
{
    public static JsonFileType Param { get; } = JsonParamKeys.Create();

    public static JsonFileType Manifest { get; } = JsonManifestKeys.Create();

    public string FileName => fileName;

    public IReadOnlyList<JsonKeyGroup> Groups => groups;

    /// <summary>The first one is the usual one.</summary>
    public IReadOnlyList<JsonTemplate> Templates => templates;

    public IEnumerable<JsonKey> Keys => groups.SelectMany(g => g.Keys);

    public JsonKey? Key(string path) => Keys.FirstOrDefault(k => k.Path == path);

    /// <summary>Everything that looks wrong, in the order of the page.</summary>
    public IReadOnlyList<JsonIssue> Check(JsonObject root)
    {
        var issues = new List<JsonIssue>();
        foreach (var key in Keys)
            if (root.Has(key.Parts) && key.Problem(root.Find(key.Parts)) is { } problem) issues.Add(new JsonIssue(key.Path, Titled(key.Label, problem)));
        issues.AddRange(checkTogether(root));
        return issues;
    }

    /// <summary>Paths of all values that have no own editor, for example keys of newer firmware versions.</summary>
    public IReadOnlyList<string[]> FindUnknown(JsonObject root)
    {
        var found = new List<string[]>();
        Search(root, []);
        return found;

        void Search(JsonObject item, string[] parents)
        {
            foreach (var (name, value) in item)
            {
                string[] path = [.. parents, name];
                if (Keys.Any(k => k.Parts.AsSpan().SequenceEqual(path))) continue;
                // An empty group such as "share": {} is no value.
                if (value is JsonObject child && Keys.Any(k => k.Parts.Length > path.Length && k.Parts.AsSpan(0, path.Length).SequenceEqual(path))) Search(child, path);
                else found.Add(path);
            }
        }
    }
}
