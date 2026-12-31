using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;

namespace PSMultiTools.Dialogs;

/// <summary>One button of a <see cref="ChoiceDialog"/>.</summary>
public sealed record DialogChoice(string Id, string Label, bool IsPrimary = false, bool IsDangerous = false);

/// <summary>A message with one or more buttons. The result is the id of the pressed button.</summary>
public sealed partial class ChoiceDialog : DialogViewModel<string>
{
    public required string Text { get; init; }

    /// <summary>Optional details in a box with fixed-width text.</summary>
    public string? Details { get; init; }

    public bool HasDetails => !string.IsNullOrWhiteSpace(Details);

    public required IReadOnlyList<DialogChoice> Choices { get; init; }

    /// <summary>Shows the choices below each other with a button to cancel, for longer names.</summary>
    public bool IsList { get; init; }

    [RelayCommand]
    private void Choose(DialogChoice choice) => Close(choice.Id);
}

/// <summary>Asks for one line of text.</summary>
public sealed partial class PromptDialog : DialogViewModel<string>
{
    public required string Text { get; init; }

    public string ConfirmLabel { get; init; } = T("Save");

    public string Placeholder { get; init; } = "";

    /// <summary>Returns an error text for a value that is not allowed, or null.</summary>
    public Func<string, string?>? Validate { get; init; }

    /// <summary>The text at the beginning. It comes back as it is when the user does not change it. A typed text loses the spaces at its ends.</summary>
    public string Original { get; init; } = "";

    [ObservableProperty]
    public partial string Value { get; set; } = "";

    [ObservableProperty]
    public partial string? Error { get; private set; }

    partial void OnValueChanged(string value) => Error = null;

    [RelayCommand]
    private void Confirm()
    {
        string value = Value == Original ? Value : Value.Trim();
        Error = Validate is null ? (string.IsNullOrWhiteSpace(value) ? T("Enter a value.") : null) : Validate(value);
        if (Error is null) Close(value);
    }
}
