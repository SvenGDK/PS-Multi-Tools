using System.Globalization;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Formats;

namespace PSMultiTools.Features.Packages;

/// <summary>Edits name, type, value and field size of one parameter next to the table, or adds a new one.</summary>
public sealed partial class SfoRowEditor : ObservableObject
{
    private readonly SfoEditorTool editor;
    private readonly string? oldKey;
    private readonly bool isReady;
    private readonly (string, string, string, decimal?) original;

    public SfoRowEditor(SfoEditorTool editor, SfoEntry? entry)
    {
        this.editor = editor;
        oldKey = entry?.Key;
        var console = editor.SelectedConsole?.Id;
        KnownKeys = console is { } id ? [.. SfoKeys.For(id).Where(k => editor.File.Find(k.Key) is null).Select(k => k.Key).Order(StringComparer.Ordinal)] : [];
        Kind = entry is null ? Kinds[0] : entry.IsNumber ? Kinds[1] : entry.IsData ? Kinds[3] : entry.Type == SfoType.Text ? Kinds[0] : Kinds[2];
        Key = oldKey ?? "";
        Value = entry is null ? "" : entry.IsData ? ToHex(entry.Data) : entry.Text;
        Size = entry?.MaxLength;
        original = (Key, Kind, Value, Size);
        isReady = true;
    }

    public IReadOnlyList<string> Kinds { get; } = [T("Text"), T("Number"), T("Text without zero byte"), T("Data")];

    public bool IsNew => oldKey is null;

    /// <summary>True when something was typed that is not in the file yet.</summary>
    public bool IsDirty => (Key, Kind, Value, Size) != original;

    public string Heading => IsNew ? T("New parameter") : T("Parameter");

    public string ApplyLabel => IsNew ? T("Add") : T("Apply");

    /// <summary>Known parameters of the console that the file does not have.</summary>
    public IReadOnlyList<string> KnownKeys { get; }

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(Description), nameof(HasDescription))]
    public partial string Key { get; set; }

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasSize), nameof(IsData), nameof(IsNumber), nameof(Meaning), nameof(HasMeaning), nameof(ValueLabel))]
    public partial string Kind { get; set; }

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(Meaning), nameof(HasMeaning))]
    public partial string Value { get; set; }

    /// <summary>Field size in bytes.</summary>
    [ObservableProperty]
    public partial decimal? Size { get; set; }

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasError))]
    public partial string? Error { get; private set; }

    public bool HasError => Error is not null;

    public bool IsNumber => Kind == Kinds[1];

    public bool IsData => Kind == Kinds[3];

    public bool HasSize => !IsNumber;

    public string ValueLabel => IsNumber ? T("Value (decimal or 0x...)") : IsData ? T("Bytes (hexadecimal)") : T("Value");

    /// <summary>What the key is for.</summary>
    public string Description => SfoKeys.Find(Key.Trim(), editor.SelectedConsole?.Id)?.Label ?? "";

    public bool HasDescription => Description.Length > 0;

    /// <summary>A number in words.</summary>
    public string Meaning
    {
        get
        {
            if (!IsNumber || !SfoNumberField.TryParse(Value, out long number) || number is < 0 or > uint.MaxValue) return "";
            var sample = editor.File.Clone();
            try { sample.Set(Key.Trim(), number); }
            catch (UserException) { return ""; }
            string text = SfoKeys.Describe(sample.Find(Key.Trim())!, sample);
            string other = Value.Trim().StartsWith("0x", StringComparison.OrdinalIgnoreCase) ? number.ToString(CultureInfo.InvariantCulture) : $"0x{number:X}";
            return text == number.ToString(CultureInfo.InvariantCulture) ? other : Titled(other, text);
        }
    }

    public bool HasMeaning => Meaning.Length > 0;

    partial void OnKeyChanged(string value)
    {
        Error = null;
        // A known key brings its type and size with it.
        if (!isReady || !IsNew || SfoKeys.Find(value.Trim(), editor.SelectedConsole?.Id) is not { } known) return;
        Kind = known.Type == SfoType.Number ? Kinds[1] : known.Display == SfoDisplay.Data ? Kinds[3] : known.Type == SfoType.Text ? Kinds[0] : Kinds[2];
        Size = known.MaxLength;
        if (known.Type == SfoType.Number && Value.Length == 0) Value = "0";
    }

    /// <summary>A number has a field of 4 bytes, which is too small for a text. Empty means the usual size.</summary>
    partial void OnKindChanged(string oldValue, string newValue)
    {
        if (isReady && oldValue == Kinds[1]) Size = SfoKeys.UsualLength(Key.Trim(), editor.SelectedConsole?.Id);
    }

    partial void OnValueChanged(string value) => Error = null;

    [RelayCommand]
    private void Apply() => TryApply();

    /// <summary>Changes the file. Returns false and shows the reason when the input is wrong.</summary>
    internal bool TryApply()
    {
        string key = Key.Trim();
        var file = editor.File;
        var before = file.Clone();
        try
        {
            if (key.Length == 0) throw new UserException(T("Enter the name of the parameter."));
            if (IsNew && file.Find(key) is not null) throw new UserException(T($"{key} already exists."));
            if (!IsNew && key != oldKey) file.Rename(oldKey!, key);
            int? size = Size is { } entered ? (int)Math.Clamp(entered, 1, 1 << 20) : null;
            if (IsNumber)
            {
                if (!SfoNumberField.TryParse(Value, out long number)) throw new UserException(T("Enter a number, for example 256 or 0x100."));
                file.Set(key, number);
            }
            else if (IsData) file.SetData(key, FromHex(Value), size);
            else file.Set(key, Value.ReplaceLineEndings("\n"), size, Kind == Kinds[0] ? SfoType.Text : SfoType.TextUnterminated);
        }
        catch (UserException ex)
        {
            // A rename may have happened before the value was refused.
            if (!IsNew && key != oldKey && file.Find(key) is not null && before.Find(key) is null) file.Rename(key, oldKey!);
            Error = ex.Message;
            return false;
        }
        editor.TableChanged(key);
        return true;
    }

    [RelayCommand]
    private void Remove()
    {
        if (oldKey is not null) editor.Remove(oldKey);
    }

    private static string ToHex(ReadOnlySpan<byte> data)
    {
        string hex = Convert.ToHexString(data);
        return string.Join(' ', Enumerable.Range(0, data.Length).Select(i => hex.Substring(i * 2, 2)));
    }

    private static byte[] FromHex(string text)
    {
        string digits = string.Concat(text.Where(c => !char.IsWhiteSpace(c)));
        if (digits.Length % 2 != 0 || !digits.All(char.IsAsciiHexDigit)) throw new UserException(T("Enter pairs of hexadecimal digits, for example 01 A0 FF."));
        return Convert.FromHexString(digits);
    }
}
