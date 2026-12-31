using System.Collections.ObjectModel;
using System.Globalization;
using System.Text.Json;
using System.Text.Json.Nodes;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Packages;
using PSMultiTools.Core.Ps5;

namespace PSMultiTools.Features.Ps5Library;

/// <summary>One value of the file with its editor. Each kind of value has an own type and template.</summary>
public abstract partial class JsonRow(JsonEditorTool editor, string[] path, string label, string? help) : ObservableObject
{
    protected JsonEditorTool Editor => editor;

    public string[] Path => path;

    public string KeyName { get; } = string.Join('.', path);

    public string Label => label;

    /// <summary>False for unknown values, whose name is the key itself.</summary>
    public bool HasOwnLabel => label != KeyName;

    public string? Help => help;

    public bool HasHelp => !string.IsNullOrEmpty(help);

    /// <summary>True for tables that need the whole width.</summary>
    public virtual bool IsWide => false;

    /// <summary>The row again, for the template that fits to its width.</summary>
    public JsonRow? Narrow => IsWide ? null : this;

    public JsonRow? Wide => IsWide ? this : null;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsMissing))]
    public partial bool IsSet { get; private set; }

    public bool IsMissing => !IsSet;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasError))]
    public partial string? Error { get; protected set; }

    public bool HasError => Error is not null;

    /// <summary>True while the typed text cannot be taken over, for example letters in a number.</summary>
    public bool IsInvalid { get; protected set; }

    /// <summary>Number of values, shown next to the name of the group.</summary>
    public virtual int Count => IsSet ? 1 : 0;

    protected bool IsReading { get; private set; }

    /// <summary>Takes the value from the file.</summary>
    internal void Read(JsonObject root)
    {
        IsReading = true;
        IsInvalid = false;
        IsSet = root.Has(Path);
        if (IsSet) ReadValue(root.Find(Path));
        IsReading = false;
        Validate(root);
    }

    /// <summary>Shows what is wrong with the value of the file.</summary>
    internal void Validate(JsonObject root)
    {
        if (!IsInvalid) Error = IsSet ? Check(root.Find(Path)) : null;
    }

    protected abstract void ReadValue(JsonNode? value);

    protected virtual string? Check(JsonNode? value) => null;

    protected virtual JsonNode? CreateStart() => JsonValue.Create("");

    /// <summary>Changes the file while the user edits this row. The row itself is not read again, so the cursor stays.</summary>
    protected void Write(JsonNode? value)
    {
        IsInvalid = false;
        Editor.Change(this, root => root.Put(Path, value));
    }

    [RelayCommand]
    private void Add() => Editor.Change(null, root => root.Put(Path, CreateStart()));

    [RelayCommand]
    private void Remove() => Editor.Change(null, root => root.Take(Path));
}

/// <summary>A value whose key is known.</summary>
public abstract class JsonKeyRow(JsonEditorTool editor, JsonKey key) : JsonRow(editor, key.Parts, key.Label, key.Help)
{
    public JsonKey Key => key;

    protected override string? Check(JsonNode? value) => key.Problem(value);

    protected override JsonNode? CreateStart() => key.CreateStart();

    internal static JsonRow Create(JsonEditorTool editor, JsonKey key) => key.Type switch
    {
        JsonKeyType.Choice => new JsonChoiceRow(editor, key),
        JsonKeyType.Switch => new JsonSwitchRow(editor, key),
        JsonKeyType.List => new JsonListRow(editor, key),
        JsonKeyType.Intents => new JsonIntentsRow(editor, key),
        JsonKeyType.Languages => new JsonLanguagesRow(editor, key),
        JsonKeyType.Ages => new JsonAgesRow(editor, key),
        _ => new JsonTextRow(editor, key),
    };
}

/// <summary>A text, number or firmware version.</summary>
public sealed partial class JsonTextRow(JsonEditorTool editor, JsonKey key) : JsonKeyRow(editor, key)
{
    private int length;

    [ObservableProperty]
    public partial string Text { get; set; } = "";

    /// <summary>The value in another form: firmware as 04.51, attributes hexadecimal, memory in MB.</summary>
    [ObservableProperty]
    public partial string Meaning { get; private set; } = "";

    protected override void ReadValue(JsonNode? value)
    {
        string text = value.AsText();
        // Some values are filled with blanks up to a fixed length. A new value keeps this length.
        length = text.EndsWith(' ') ? text.Length : 0;
        Text = text.TrimEnd();
        ShowMeaning(value);
    }

    partial void OnTextChanged(string value)
    {
        if (IsReading) return;
        JsonNode? fresh;
        if (Key.Type == JsonKeyType.Number)
        {
            if (!JsonRules.TryParseNumber(value, out long number)) { IsInvalid = true; Error = T("Enter a whole number."); return; }
            fresh = number;
        }
        else if (Key.Type == JsonKeyType.Firmware) fresh = JsonRules.ToFirmware(value) ?? value.Trim();
        else fresh = value.PadRight(length);
        ShowMeaning(fresh);
        Write(fresh);
    }

    private void ShowMeaning(JsonNode? value)
    {
        long number = value is JsonValue single && single.GetValueKind() == JsonValueKind.Number && single.TryGetValue(out long n) ? n : 0;
        Meaning = Key.Type == JsonKeyType.Firmware ? Ps5ParamInfo.FirmwareText(value.AsText()) is { Length: > 0 } version ? T($"Firmware {version}") : ""
            : Key.Path.StartsWith("attribute", StringComparison.Ordinal) && number > 9 ? "0x" + number.ToString("X", CultureInfo.InvariantCulture)
            : Key.Path.StartsWith("kernel.", StringComparison.Ordinal) && number > 1023 ? ByteSize.Format(number) : "";
    }
}

/// <summary>One of several known values. A value that is not known stays selectable.</summary>
public sealed partial class JsonChoiceRow : JsonKeyRow
{
    public JsonChoiceRow(JsonEditorTool editor, JsonKey key) : base(editor, key) => Choices = [.. key.Choices];

    public ObservableCollection<JsonChoice> Choices { get; }

    [ObservableProperty]
    public partial JsonChoice? Selected { get; set; }

    protected override void ReadValue(JsonNode? value)
    {
        string json = value?.ToJsonString() ?? "null";
        if (Choices.FirstOrDefault(c => c.Json == json) is not { } choice) Choices.Add(choice = new JsonChoice(json, T("Unknown")));
        Selected = choice;
    }

    partial void OnSelectedChanged(JsonChoice? value)
    {
        if (!IsReading && value is not null) Write(JsonNode.Parse(value.Json));
    }
}

/// <summary>true or false.</summary>
public sealed partial class JsonSwitchRow(JsonEditorTool editor, JsonKey key) : JsonKeyRow(editor, key)
{
    [ObservableProperty]
    public partial bool IsOn { get; set; }

    protected override void ReadValue(JsonNode? value) => IsOn = value is JsonValue flag && flag.GetValueKind() == JsonValueKind.True;

    partial void OnIsOnChanged(bool value)
    {
        if (!IsReading) Write(value);
    }
}

/// <summary>One text of a list.</summary>
public sealed partial class JsonListEntry(JsonListRow row, string text) : ObservableObject
{
    [ObservableProperty]
    public partial string Text { get; set; } = text;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasError))]
    public partial string? Error { get; internal set; }

    public bool HasError => Error is not null;

    partial void OnTextChanged(string value) => row.Set(this, value);

    [RelayCommand]
    private void Remove() => row.RemoveEntry(this);
}

/// <summary>A list of texts.</summary>
public sealed partial class JsonListRow(JsonEditorTool editor, JsonKey key) : JsonKeyRow(editor, key)
{
    public ObservableCollection<JsonListEntry> Items { get; } = [];

    protected override void ReadValue(JsonNode? value)
    {
        Items.Clear();
        if (value is not JsonArray list) return;
        foreach (var node in list) Items.Add(new JsonListEntry(this, node.AsText().Trim()));
        CheckItems();
    }

    internal void Set(JsonListEntry entry, string text)
    {
        int index = Items.IndexOf(entry);
        if (IsReading || index < 0) return;
        Editor.Change(this, root => root.List(Path)[index] = text.Trim().PadRight(Key.EntryLength));
        CheckItems();
    }

    internal void RemoveEntry(JsonListEntry entry)
    {
        int index = Items.IndexOf(entry);
        // The second click of a double click comes after the entry is gone.
        if (index < 0) return;
        // Lists with a fixed number of places keep the place.
        if (Key.EntryLength > 0) entry.Text = "";
        else Editor.Change(null, root => root.List(Path).RemoveAt(index));
    }

    [RelayCommand]
    private void AddEntry() => Editor.Change(null, root => root.List(Path).Add((JsonNode?)new string(' ', Key.EntryLength)));

    private void CheckItems()
    {
        foreach (var item in Items) item.Error = item.Text.Trim() is { Length: > 0 } text ? Key.Check?.Invoke(text) : null;
    }

    /// <summary>The entries show their problems themselves.</summary>
    protected override string? Check(JsonNode? value) => value is JsonArray ? null : base.Check(value);
}

/// <summary>One allowed activity.</summary>
public sealed partial class JsonIntentEntry(JsonIntentsRow row, JsonChoice selected) : ObservableObject
{
    public IReadOnlyList<JsonChoice> Choices { get; } = row.Key.Choices.Contains(selected) ? row.Key.Choices : [.. row.Key.Choices, selected];

    [ObservableProperty]
    public partial JsonChoice? Selected { get; set; } = selected;

    partial void OnSelectedChanged(JsonChoice? value)
    {
        if (value is not null) row.Set(this, value);
    }

    [RelayCommand]
    private void Remove() => row.RemoveEntry(this);
}

/// <summary>The list gameIntent.permittedIntents.</summary>
public sealed partial class JsonIntentsRow(JsonEditorTool editor, JsonKey key) : JsonKeyRow(editor, key)
{
    private const string KindOfIntent = "intentType";

    public ObservableCollection<JsonIntentEntry> Items { get; } = [];

    protected override void ReadValue(JsonNode? value)
    {
        Items.Clear();
        if (value is not JsonArray list) return;
        foreach (var node in list)
        {
            string json = (node as JsonObject)?.Find(KindOfIntent)?.ToJsonString() ?? "\"\"";
            Items.Add(new JsonIntentEntry(this, Key.Choices.FirstOrDefault(c => c.Json == json) ?? new JsonChoice(json, json.Trim('"'))));
        }
    }

    internal void Set(JsonIntentEntry entry, JsonChoice choice)
    {
        int index = Items.IndexOf(entry);
        if (IsReading || index < 0) return;
        Editor.Change(this, root =>
        {
            var list = root.List(Path);
            if (list[index] is JsonObject item) item[KindOfIntent] = JsonNode.Parse(choice.Json);
            else list[index] = new JsonObject { [KindOfIntent] = JsonNode.Parse(choice.Json) };
        });
    }

    internal void RemoveEntry(JsonIntentEntry entry)
    {
        int index = Items.IndexOf(entry);
        if (index >= 0) Editor.Change(null, root => root.List(Path).RemoveAt(index));
    }

    [RelayCommand]
    private void AddEntry() => Editor.Change(null, root => root.List(Path).Add((JsonNode?)new JsonObject { [KindOfIntent] = JsonNode.Parse(Key.Choices[0].Json) }));
}

/// <summary>The title in one language.</summary>
public sealed partial class JsonTitleEntry(JsonLanguagesRow row, string code, string text) : ObservableObject
{
    public string Code => code;

    public string Name { get; } = JsonRegions.LanguageName(code);

    [ObservableProperty]
    public partial string Text { get; set; } = text;

    partial void OnTextChanged(string value) => row.Set(code, value);

    [RelayCommand]
    private void Remove() => row.RemoveLanguage(code);
}

/// <summary>localizedParameters: the default language and a title per language.</summary>
public sealed partial class JsonLanguagesRow(JsonEditorTool editor, JsonKey key) : JsonKeyRow(editor, key)
{
    public override bool IsWide => true;

    public override int Count => IsSet ? Items.Count : 0;

    public ObservableCollection<JsonTitleEntry> Items { get; } = [];

    /// <summary>Languages of the file, for the default language.</summary>
    public ObservableCollection<JsonRegion> Languages { get; } = [];

    /// <summary>Languages that can be added.</summary>
    public ObservableCollection<JsonRegion> Free { get; } = [];

    public bool HasFree => Free.Count > 0;

    [ObservableProperty]
    public partial JsonRegion? Default { get; set; }

    [ObservableProperty]
    public partial JsonRegion? Chosen { get; set; }

    protected override void ReadValue(JsonNode? value)
    {
        Items.Clear();
        Languages.Clear();
        Free.Clear();
        if (value is not JsonObject titles) return;
        foreach (var (code, entry) in titles)
        {
            if (entry is not JsonObject language) continue;
            Items.Add(new JsonTitleEntry(this, code, language.Text(JsonRegions.TitleName)));
            Languages.Add(new JsonRegion(code, JsonRegions.LanguageName(code)));
        }
        string wanted = titles.Text(JsonRegions.DefaultLanguage);
        if (wanted.Length > 0 && Languages.All(l => l.Code != wanted)) Languages.Add(new JsonRegion(wanted, JsonRegions.LanguageName(wanted)));
        Default = Languages.FirstOrDefault(l => l.Code == wanted);
        foreach (var language in JsonRegions.Languages.Where(l => Items.All(i => i.Code != l.Code)).OrderBy(l => l.Name, StringComparer.CurrentCultureIgnoreCase)) Free.Add(language);
        Chosen = null;
        OnPropertyChanged(nameof(HasFree));
    }

    partial void OnDefaultChanged(JsonRegion? value)
    {
        if (!IsReading && value is not null) Editor.Change(this, root => root.Put([.. Path, JsonRegions.DefaultLanguage], value.Code));
    }

    /// <summary>Choosing a language in the list adds it with the title of the default language.</summary>
    partial void OnChosenChanged(JsonRegion? value)
    {
        if (IsReading || value is null) return;
        string title = MainTitle();
        // The list is filled again, which must not happen while it reports its selection.
        Avalonia.Threading.Dispatcher.UIThread.Post(() => Editor.Change(null, root => root.Put([.. Path, value.Code, JsonRegions.TitleName], title)));
    }

    internal void Set(string code, string text)
    {
        if (!IsReading) Editor.Change(this, root => root.Put([.. Path, code, JsonRegions.TitleName], text));
    }

    internal void RemoveLanguage(string code) => Editor.Change(null, root => root.Take([.. Path, code]));

    [RelayCommand]
    private void AddAll()
    {
        string title = MainTitle();
        Editor.Change(null, root => { foreach (var language in Free.ToList()) root.Put([.. Path, language.Code, JsonRegions.TitleName], title); });
    }

    /// <summary>Asks for a title and sets it in all languages of the file.</summary>
    [RelayCommand]
    private async Task RenameAllAsync()
    {
        if (await AppHost.Dialogs.AskTextAsync(T("One title for all languages"),
            T(Items.Count, $"The title will be set for {Items.Count} language of the file.", $"The title will be set for all {Items.Count} languages of the file."), MainTitle(), T("Set title")) is not { } title) return;
        Editor.Change(null, root => { foreach (var item in Items.ToList()) root.Put([.. Path, item.Code, JsonRegions.TitleName], title); });
    }

    private string MainTitle() => (Items.FirstOrDefault(i => i.Code == Default?.Code) ?? Items.FirstOrDefault())?.Text ?? T("Title");
}

/// <summary>The age limit of one country.</summary>
public sealed partial class JsonAgeEntry(JsonAgesRow row, string code, string text) : ObservableObject
{
    public string Code => code;

    public string Name { get; } = JsonRegions.CountryName(code);

    [ObservableProperty]
    public partial string Text { get; set; } = text;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasError))]
    public partial string? Error { get; internal set; }

    public bool HasError => Error is not null;

    partial void OnTextChanged(string value) => row.Set(this, value);

    [RelayCommand]
    private void Remove() => row.RemoveCountry(code);
}

/// <summary>ageLevel: an age per country and one for all others.</summary>
public sealed partial class JsonAgesRow(JsonEditorTool editor, JsonKey key) : JsonKeyRow(editor, key)
{
    public override bool IsWide => true;

    public override int Count => IsSet ? Items.Count : 0;

    public ObservableCollection<JsonAgeEntry> Items { get; } = [];

    public ObservableCollection<JsonRegion> Free { get; } = [];

    public bool HasFree => Free.Count > 0;

    [ObservableProperty]
    public partial JsonRegion? Chosen { get; set; }

    protected override void ReadValue(JsonNode? value)
    {
        Items.Clear();
        Free.Clear();
        if (value is not JsonObject ages) return;
        // The value for all other countries comes first, because most files have only this one.
        foreach (var (code, age) in ages.OrderBy(a => a.Key == JsonRegions.DefaultAge ? 0 : 1).ThenBy(a => JsonRegions.CountryName(a.Key), StringComparer.CurrentCultureIgnoreCase))
            Items.Add(new JsonAgeEntry(this, code, age.AsText()));
        foreach (var country in JsonRegions.Countries.Prepend(new JsonRegion(JsonRegions.DefaultAge, JsonRegions.CountryName(JsonRegions.DefaultAge)))
                .Where(c => Items.All(i => i.Code != c.Code)).OrderBy(c => c.Name, StringComparer.CurrentCultureIgnoreCase))
            Free.Add(country);
        Chosen = null;
        foreach (var item in Items) item.Error = JsonRules.Age(item.Text);
        OnPropertyChanged(nameof(HasFree));
    }

    partial void OnChosenChanged(JsonRegion? value)
    {
        if (IsReading || value is null) return;
        long age = DefaultAge();
        Avalonia.Threading.Dispatcher.UIThread.Post(() => Editor.Change(null, root => root.Put([.. Path, value.Code], age)));
    }

    internal void Set(JsonAgeEntry entry, string text)
    {
        if (IsReading) return;
        entry.Error = JsonRules.Age(text);
        IsInvalid = Items.Any(i => i.HasError);
        if (entry.Error is null && JsonRules.TryParseNumber(text, out long age)) Editor.Change(this, root => root.Put([.. Path, entry.Code], age));
    }

    internal void RemoveCountry(string code) => Editor.Change(null, root => root.Take([.. Path, code]));

    [RelayCommand]
    private void AddAll()
    {
        long age = DefaultAge();
        Editor.Change(null, root => { foreach (var country in Free.ToList()) root.Put([.. Path, country.Code], age); });
    }

    [RelayCommand]
    private async Task SetAllAsync()
    {
        if (await AppHost.Dialogs.AskTextAsync(T("One age for all countries"), T(Items.Count, $"The age will be set for {Items.Count} entry.", $"The age will be set for all {Items.Count} entries."),
            DefaultAge().ToString(CultureInfo.InvariantCulture), T("Set age"), validate: JsonRules.Age) is not { } text
            || !JsonRules.TryParseNumber(text, out long age)) return;
        Editor.Change(null, root => { foreach (var item in Items.ToList()) root.Put([.. Path, item.Code], age); });
    }

    private long DefaultAge() => JsonRules.TryParseNumber(Items.FirstOrDefault(i => i.Code == JsonRegions.DefaultAge)?.Text ?? "0", out long age) ? age : 0;

    protected override string? Check(JsonNode? value) => value is JsonObject ? null : base.Check(value);
}

/// <summary>A value the program does not know, edited as JSON text.</summary>
public sealed partial class JsonRawRow(JsonEditorTool editor, string[] path) : JsonRow(editor, path, string.Join('.', path), null)
{
    private static readonly JsonSerializerOptions Readable = new() { WriteIndented = true, Encoder = System.Text.Encodings.Web.JavaScriptEncoder.UnsafeRelaxedJsonEscaping };

    [ObservableProperty]
    public partial string Text { get; set; } = "";

    protected override void ReadValue(JsonNode? value) => Text = value?.ToJsonString(Readable) ?? "null";

    partial void OnTextChanged(string value)
    {
        if (IsReading) return;
        JsonNode? fresh;
        try { fresh = JsonNode.Parse(value, documentOptions: new JsonDocumentOptions { AllowDuplicateProperties = false }); }
        catch (JsonException) { IsInvalid = true; Error = T("Enter a JSON value: \"text\", 12, true, [ ... ] or { ... }."); return; }
        Write(fresh);
    }
}

/// <summary>Rows that belong together, one entry of the list at the left.</summary>
public sealed partial class JsonGroup(string name, IEnumerable<JsonRow> rows) : ObservableObject
{
    public string Name => name;

    public override string ToString() => Name;

    public ObservableCollection<JsonRow> Rows { get; } = new(rows);

    /// <summary>Number of values that are set.</summary>
    [ObservableProperty]
    public partial int Count { get; private set; }

    internal void Update() => Count = Rows.Sum(r => r.Count);
}
