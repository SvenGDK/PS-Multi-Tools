using Avalonia.Controls;

namespace PSMultiTools.Features.Ps5Network;

public sealed partial class PayloadView : UserControl
{
    public PayloadView()
    {
        InitializeComponent();
        FoundList.Tapped += (_, _) =>
        {
            if (FoundList.SelectedItem is not string file || DataContext is not PayloadTool tool) return;
            FoundList.SelectedItem = null;
            tool.AddFoundCommand.Execute(file);
        };
    }
}
