using System.Collections.ObjectModel;
using System.Globalization;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;

namespace PSMultiTools.Tools.Fields;

/// <summary>A line of text.</summary>
public sealed partial class TextField(string label) : Field(label)
{
    public string Placeholder { get; init; } = "";

    public int MaxLength { get; init; }

    /// <summary>Several lines.</summary>
    public bool IsMultiline { get; init; }

    /// <summary>Fixed-width letters, for ids and keys.</summary>
    public bool IsCode { get; init; }

    public bool IsReadOnly { get; init; }

    /// <summary>Returns an error text for a value that is not allowed, or null. Not called for empty optional fields.</summary>
    public Func<string, string?>? Validate { get; init; }

    public event Action<string>? Changed;

    [ObservableProperty]
    public partial string Text { get; set; } = "";

    public string Value => Text.Trim();

    partial void OnTextChanged(string value)
    {
        Error = null;
        Changed?.Invoke(value);
    }

    public override string? Check() => Value.Length == 0 ? (IsRequired ? T("Enter a value.") : null) : Validate?.Invoke(Value);
}

/// <summary>A whole number with limits.</summary>
public sealed partial class NumberField(string label, int minimum, int maximum, int value) : Field(label)
{
    public decimal Minimum => minimum;
    public decimal Maximum => maximum;
    public decimal Increment { get; init; } = 1;

    [ObservableProperty]
    public partial decimal? Number { get; set; } = value;

    public int Value => (int)(Number ?? minimum);

    public override string? Check() => Number is { } n && n >= minimum && n <= maximum ? null : T($"Enter a number from {minimum} to {maximum}.");
}

/// <summary>Yes or no.</summary>
public sealed partial class CheckField(string label, bool value = false) : Field(label)
{
    public event Action<bool>? Changed;

    [ObservableProperty]
    public partial bool IsChecked { get; set; } = value;

    partial void OnIsCheckedChanged(bool value) => Changed?.Invoke(value);
}

/// <summary>One entry of a <see cref="ChoiceField"/>.</summary>
public sealed record Choice(string Label, object? Value, string? Help = null)
{
    public override string ToString() => Label;
}

/// <summary>A list with one selected entry.</summary>
public partial class ChoiceField : Field
{
    public ChoiceField(string label, IEnumerable<Choice> choices, int selected = 0) : base(label)
    {
        Choices = new ObservableCollection<Choice>(choices);
        Selected = selected >= 0 && selected < Choices.Count ? Choices[selected] : null;
    }

    public ObservableCollection<Choice> Choices { get; }

    /// <summary>Shows the choices as buttons side by side instead of a drop-down list. Good for two to four short entries.</summary>
    public bool AsButtons { get; init; }

    public event Action<Choice?>? Changed;

    [ObservableProperty]
    public partial Choice? Selected { get; set; }

    partial void OnSelectedChanged(Choice? value)
    {
        Error = null;
        if (value?.Help is { } help) Help = help;
        Changed?.Invoke(value);
    }

    public T ValueAs<T>() => (T)Selected!.Value!;

    /// <summary>Selects the entry with this value.</summary>
    public void Select(object? value) => Selected = Choices.FirstOrDefault(c => Equals(c.Value, value)) ?? Selected;

    /// <summary>Replaces the entries and keeps the selection when the value still exists.</summary>
    public void Reset(IEnumerable<Choice> choices)
    {
        object? before = Selected?.Value;
        Choices.Clear();
        foreach (var choice in choices) Choices.Add(choice);
        Selected = Choices.FirstOrDefault(c => Equals(c.Value, before)) ?? Choices.FirstOrDefault();
    }

    public override string? Check() => IsRequired && Selected is null ? T("Choose an entry.") : null;
}

/// <summary>A value to read and copy, for example a title ID found in a file.</summary>
public sealed partial class InfoField(string label, string text = "") : Field(label)
{
    [ObservableProperty]
    public partial string Text { get; set; } = text;
}

public enum NoteKind
{
    Info,
    Warning,
}

/// <summary>A text between the fields, for hints and warnings.</summary>
public sealed partial class NoteField(string text, NoteKind kind = NoteKind.Info) : Field("")
{
    [ObservableProperty]
    public partial string Text { get; set; } = text;

    public bool IsWarning => kind == NoteKind.Warning;

    public string Icon => IsWarning ? "Icon.TriangleExclamationPoint" : "Icon.Info";
}

/// <summary>A button inside the form.</summary>
public sealed partial class ButtonField(string label, string icon, Func<Task> run) : Field(label)
{
    public string Icon => icon;

    [RelayCommand]
    private Task RunAsync() => run();
}
