using Avalonia;
using Avalonia.Controls;

namespace PSMultiTools.Pages;

/// <summary>Fields for IP address and service numbers of a console.</summary>
public sealed partial class ConsoleAddressView : UserControl
{
    public static readonly StyledProperty<bool> ShowNameProperty = AvaloniaProperty.Register<ConsoleAddressView, bool>(nameof(ShowName));

    public ConsoleAddressView() => InitializeComponent();

    /// <summary>Shows picture and name of the console in front.</summary>
    public bool ShowName { get => GetValue(ShowNameProperty); set => SetValue(ShowNameProperty, value); }
}
