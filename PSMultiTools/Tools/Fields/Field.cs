using CommunityToolkit.Mvvm.ComponentModel;

namespace PSMultiTools.Tools.Fields;

/// <summary>One entry of a form.</summary>
public abstract partial class Field(string label) : ObservableObject
{
    [ObservableProperty]
    public partial string Label { get; set; } = label;

    /// <summary>Short explanation below the field.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasHelp))]
    public partial string? Help { get; set; }

    public bool HasHelp => !string.IsNullOrEmpty(Help);

    [ObservableProperty]
    public partial bool IsVisible { get; set; } = true;

    [ObservableProperty]
    public partial bool IsEnabled { get; set; } = true;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasError))]
    public partial string? Error { get; set; }

    public bool HasError => Error is not null;

    /// <summary>True when the form cannot start without a value.</summary>
    public bool IsRequired { get; init; }

    /// <summary>Returns an error text, or null when the value is fine.</summary>
    public virtual string? Check() => null;
}
