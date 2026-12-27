using Avalonia.Controls;

namespace PSMultiTools.Features.Ps5Network;

public sealed partial class NotificationsView : UserControl
{
    public NotificationsView()
    {
        InitializeComponent();
        KnownList.Tapped += (_, _) =>
        {
            if (KnownList.SelectedItem is not string address || DataContext is not NotificationsTool tool) return;
            tool.ChooseAddressCommand.Execute(address);
            KnownButton.Flyout?.Hide();
        };
    }
}
