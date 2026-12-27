using Avalonia.Controls;
using PSMultiTools.Controls;

namespace PSMultiTools.Features.Ps5Packages;

public sealed partial class Ps5ViewerView : UserControl
{
    public Ps5ViewerView()
    {
        InitializeComponent();
        Table.SelectionChanged += (_, _) => { if (DataContext is Ps5ViewerTool tool) tool.SelectedRows = SelectedRows.Of<TextRow>(Table); };
    }
}
