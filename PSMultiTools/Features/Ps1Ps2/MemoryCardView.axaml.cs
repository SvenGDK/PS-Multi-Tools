using Avalonia.Controls;
using Avalonia.Input;
using PSMultiTools.Controls;

namespace PSMultiTools.Features.Ps1Ps2;

public sealed partial class MemoryCardView : UserControl
{
    public MemoryCardView()
    {
        InitializeComponent();
        List.DoubleTapped += (_, e) => { if ((e.Source as Control)?.DataContext is CardRow row) Page?.OpenRowCommand.Execute(row); };
        List.KeyDown += OnListKey;
        PathBox.KeyDown += (_, e) => { if (e.Key == Key.Enter) { Page?.GoToPathCommand.Execute(null); e.Handled = true; } };
    }

    private MemoryCardTool? Page => DataContext as MemoryCardTool;

    private void OnListKey(object? sender, KeyEventArgs e)
    {
        if (Page is not { CanBrowse: true } page) return;
        switch (e.Key)
        {
            case Key.Delete or Key.Back when Shortcuts.IsDelete(e):
                if (!page.HasSelection) return;
                page.DeleteCommand.Execute(null);
                break;
            case Key.Enter when page.Selection is [CardRow row]: page.OpenRowCommand.Execute(row); break;
            case Key.Back when page.CanGoUp: page.GoUpCommand.Execute(null); break;
            default: return;
        }
        e.Handled = true;
    }
}
