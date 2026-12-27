using Avalonia;
using Avalonia.Controls;

namespace PSMultiTools.Features.Psx;

public sealed partial class DriveCardView : UserControl
{
    public static readonly StyledProperty<bool> ShowLinksProperty = AvaloniaProperty.Register<DriveCardView, bool>(nameof(ShowLinks));

    public DriveCardView()
    {
        DataContext = DriveCard.Shared;
        InitializeComponent();
        AttachedToVisualTree += (_, _) => DriveCard.Shared.OnShown();
    }

    /// <summary>Shows the button to the page with the partitions.</summary>
    public bool ShowLinks { get => GetValue(ShowLinksProperty); set => SetValue(ShowLinksProperty, value); }
}
