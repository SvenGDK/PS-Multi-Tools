using Avalonia.Controls;
using Avalonia.Threading;

namespace PSMultiTools.Catalog;

public sealed partial class CatalogView : UserControl
{
    public CatalogView()
    {
        InitializeComponent();
        DataContextChanged += (_, _) => { if (DataContext is CatalogViewModel catalog) catalog.Focus += ScrollTo; };
        AttachedToVisualTree += (_, _) => { if (DataContext is CatalogViewModel catalog && catalog.Visible.FirstOrDefault(i => i.IsHighlighted) is { } item) ScrollTo(item); };
    }

    private void ScrollTo(CatalogItem item) => Dispatcher.UIThread.Post(() => List.ScrollIntoView(item), DispatcherPriority.Background);
}
