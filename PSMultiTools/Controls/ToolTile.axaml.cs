using Avalonia;
using Avalonia.Controls;

namespace PSMultiTools.Controls;

/// <summary>A button with colored icon, title and description.</summary>
public sealed partial class ToolTile : Button
{
    public static readonly StyledProperty<string?> IconProperty = AvaloniaProperty.Register<ToolTile, string?>(nameof(Icon));
    public static readonly StyledProperty<string?> TintKeyProperty = AvaloniaProperty.Register<ToolTile, string?>(nameof(TintKey));
    public static readonly StyledProperty<string?> TitleProperty = AvaloniaProperty.Register<ToolTile, string?>(nameof(Title));
    public static readonly StyledProperty<string?> TextProperty = AvaloniaProperty.Register<ToolTile, string?>(nameof(Text));

    public ToolTile() => InitializeComponent();

    protected override Type StyleKeyOverride => typeof(Button);

    /// <summary>Resource name of the icon.</summary>
    public string? Icon { get => GetValue(IconProperty); set => SetValue(IconProperty, value); }

    /// <summary>Resource name of the icon color, for example "Tint.Blue". The plate uses the same name with ".Soft".</summary>
    public string? TintKey { get => GetValue(TintKeyProperty); set => SetValue(TintKeyProperty, value); }

    public string? Title { get => GetValue(TitleProperty); set => SetValue(TitleProperty, value); }

    public string? Text { get => GetValue(TextProperty); set => SetValue(TextProperty, value); }

    protected override void OnPropertyChanged(AvaloniaPropertyChangedEventArgs change)
    {
        base.OnPropertyChanged(change);
        if (change.Property != TintKeyProperty || TintKey is not { } key) return;
        Glyph.Bind(Controls.Icon.ForegroundProperty, this.GetResourceObservable(key));
        IconPlate.Bind(Border.BackgroundProperty, this.GetResourceObservable(key + ".Soft"));
    }
}
