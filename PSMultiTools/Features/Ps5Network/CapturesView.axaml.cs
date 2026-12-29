using Avalonia.Controls;
using PSMultiTools.Controls;

namespace PSMultiTools.Features.Ps5Network;

public sealed partial class CapturesView : UserControl
{
    public CapturesView()
    {
        InitializeComponent();
        Tiles.SelectionChanged += (_, _) => { if (DataContext is CapturesTool tool) tool.Selected = SelectedRows.Of<CaptureItem>(Tiles); };
        SelectButton.Click += (_, _) =>
        {
            if (Tiles.SelectedItems?.Count == Tiles.ItemCount) Tiles.UnselectAll();
            else Tiles.SelectAll();
        };
    }
}
