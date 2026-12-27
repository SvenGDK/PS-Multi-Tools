using System.Collections.ObjectModel;
using System.Globalization;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.Formats;

namespace PSMultiTools.Features.Packages;

/// <summary>A card of the form.</summary>
public sealed record SfoSection(string Title, IReadOnlyList<SfoField> Fields);

/// <summary>One parameter on the form. Changes go into the file at once.</summary>
public abstract partial class SfoField : ObservableObject
{
    protected SfoField(SfoEditorTool editor, SfoKeyInfo info)
    {
        (Editor, Info) = (editor, info);
        IsPresent = editor.File.Find(info.Key) is not null;
        Hint = SfoChecks.Check(editor.File, info.Key);
    }

    protected SfoEditorTool Editor { get; }

    public SfoKeyInfo Info { get; }

    public string Key => Info.Key;

    public string Label => Info.Label;

    /// <summary>False while the file does not contain the key. Typing a value adds it.</summary>
    [ObservableProperty]
    public partial bool IsPresent { get; private set; }

    /// <summary>Why the value was not taken over, or null.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasError))]
    public partial string? Error { get; private set; }

    public bool HasError => Error is not null;

    /// <summary>Something that looks wrong but can be saved.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasHint))]
    public partial string? Hint { get; private set; }

    public bool HasHint => Hint is not null && !HasError;

    protected SfoEntry? Entry => Editor.File.Find(Key);

    /// <summary>Changes the file. A value that does not fit stays in the field with an error, the file keeps the old one.</summary>
    protected void Change(Action<SfoFile> change)
    {
        Error = Editor.Change(Key, change);
        IsPresent = Entry is not null;
        CheckAgain();
    }

    protected void Fail(string message) => Error = message;

    /// <summary>Checks the value again, for example after another field has changed.</summary>
    internal void CheckAgain()
    {
        Hint = SfoChecks.Check(Editor.File, Key);
        OnPropertyChanged(nameof(HasHint));
    }

    [RelayCommand]
    private void Remove() => Editor.Remove(Key);
}

/// <summary>A text with its size in the file.</summary>
public sealed partial class SfoTextField : SfoField
{
    private readonly bool ready;

    public SfoTextField(SfoEditorTool editor, SfoKeyInfo info) : base(editor, info)
    {
        Text = Entry?.Text ?? "";
        IsMultiline = info.Display == SfoDisplay.LongText || info.Key.StartsWith("STITLE", StringComparison.Ordinal) || Text.Contains('\n');
        ready = true;
    }

    public string Example => Info.Example;

    public bool IsMultiline { get; }

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(SizeText))]
    public partial string Text { get; set; }

    /// <summary>"12 / 127": used and available bytes without the zero byte.</summary>
    public string SizeText => $"{System.Text.Encoding.UTF8.GetByteCount(Text)} / {(Entry?.MaxLength ?? Info.MaxLength) - (Info.Type == SfoType.Text ? 1 : 0)}";

    partial void OnTextChanged(string value)
    {
        if (!ready || (value.Length == 0 && Entry is null)) return;
        Change(sfo => sfo.Set(Key, value.ReplaceLineEndings("\n"), Entry is null ? Info.MaxLength : null, Entry is null ? Info.Type : null));
        OnPropertyChanged(nameof(SizeText));
    }
}

/// <summary>A number, decimal or with 0x in front.</summary>
public sealed partial class SfoNumberField : SfoField
{
    private readonly bool ready;

    public SfoNumberField(SfoEditorTool editor, SfoKeyInfo info) : base(editor, info) => (Text, ready) = (Entry?.Text ?? "", true);

    [ObservableProperty]
    public partial string Text { get; set; }

    partial void OnTextChanged(string value)
    {
        if (!ready || (value.Length == 0 && Entry is null)) return;
        if (TryParse(value, out long number)) Change(sfo => sfo.Set(Key, number));
        else Fail(T("Enter a number, for example 256 or 0x100."));
    }

    internal static bool TryParse(string text, out long number)
    {
        text = text.Trim();
        return text.StartsWith("0x", StringComparison.OrdinalIgnoreCase)
            ? long.TryParse(text.AsSpan(2), NumberStyles.AllowHexSpecifier, CultureInfo.InvariantCulture, out number)
            : long.TryParse(text, NumberStyles.AllowLeadingSign, CultureInfo.InvariantCulture, out number);
    }
}

/// <summary>A version that is stored as hexadecimal number.</summary>
public sealed partial class SfoVersionField : SfoField
{
    private readonly bool ready;

    public SfoVersionField(SfoEditorTool editor, SfoKeyInfo info) : base(editor, info) => (Text, ready) = (Entry?.Number.ToString("X8", CultureInfo.InvariantCulture) ?? "", true);

    public string Example => Info.Example;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(Meaning))]
    public partial string Text { get; set; }

    /// <summary>The version in the usual form.</summary>
    public string Meaning => SfoKeys.TryParseVersion(Text, out uint value) ? SfoKeys.VersionText(value) : "";

    partial void OnTextChanged(string value)
    {
        if (!ready || (value.Length == 0 && Entry is null)) return;
        if (SfoKeys.TryParseVersion(value, out uint number)) Change(sfo => sfo.Set(Key, number));
        else Fail(T("Enter a version such as 5.05 or its hexadecimal form 05050000."));
    }
}

/// <summary>One of several known values. An unknown value of the file is offered as well.</summary>
public sealed partial class SfoChoiceField : SfoField
{
    private readonly bool ready;

    public SfoChoiceField(SfoEditorTool editor, SfoKeyInfo info) : base(editor, info)
    {
        var choices = info.Choices.Select(c => c with { Label = info.Type == SfoType.Text ? $"{c.Label} ({c.Value})" : c.Label }).ToList();
        if (Entry is { } entry && choices.TrueForAll(c => c.Value != entry.Text)) choices.Insert(0, new SfoChoice(entry.Text, entry.Text.Length == 0 ? T("Empty") : entry.IsNumber ? T($"{entry.Text} (unknown)") : T($"{entry.Text} (unknown)")));
        Choices = choices;
        Selected = Entry is null ? null : choices.Find(c => c.Value == Entry.Text);
        ready = true;
    }

    public IReadOnlyList<SfoChoice> Choices { get; }

    [ObservableProperty]
    public partial SfoChoice? Selected { get; set; }

    partial void OnSelectedChanged(SfoChoice? value)
    {
        if (!ready || value is null) return;
        if (Info.Type == SfoType.Number) Change(sfo => sfo.Set(Key, long.Parse(value.Value, CultureInfo.InvariantCulture)));
        else Change(sfo => sfo.Set(Key, value.Value, Entry is null ? Info.MaxLength : null));
    }
}

/// <summary>A check box for one bit.</summary>
public sealed partial class SfoFlagItem(SfoFlagsField owner, SfoFlag flag) : ObservableObject
{
    public SfoFlag Flag => flag;

    public string Label => flag.Label;

    /// <summary>The value for people who know the format.</summary>
    public string Tip => $"0x{flag.Mask:X}";

    public bool IsChecked
    {
        get => (owner.Value & flag.Mask) != 0;
        set => owner.Switch(flag, value);
    }

    internal void Refresh() => OnPropertyChanged(nameof(IsChecked));
}

/// <summary>A number whose bits are shown as check boxes. Bits without a name stay as they are.</summary>
public sealed partial class SfoFlagsField : SfoField
{
    private readonly bool ready;

    public SfoFlagsField(SfoEditorTool editor, SfoKeyInfo info, IReadOnlyList<SfoFlag> flags) : base(editor, info)
    {
        Items = [.. flags.Select(f => new SfoFlagItem(this, f))];
        Text = HexText;
        ready = true;
    }

    public ObservableCollection<SfoFlagItem> Items { get; }

    public uint Value => (uint)(Entry?.Number ?? 0);

    /// <summary>The whole number, for values without a check box.</summary>
    [ObservableProperty]
    public partial string Text { get; set; }

    private string HexText => $"0x{Value:X8}";

    internal void Switch(SfoFlag flag, bool isOn)
    {
        Change(sfo => sfo.Set(Key, isOn ? Value | flag.Mask | flag.Needs : Value & ~flag.Mask));
        Text = HexText;
        Refresh();
    }

    partial void OnTextChanged(string value)
    {
        if (!ready || value == HexText) return;
        if (SfoNumberField.TryParse(value, out long number)) Change(sfo => sfo.Set(Key, number));
        else Fail(T("Enter a number such as 0x20."));
        Refresh();
    }

    private void Refresh()
    {
        foreach (var item in Items) item.Refresh();
    }
}
