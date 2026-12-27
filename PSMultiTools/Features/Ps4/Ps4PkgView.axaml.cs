using Avalonia.Controls;
using Avalonia.Input;
using PSMultiTools.Shell;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps4;

public sealed partial class Ps4PkgView : UserControl
{
    public Ps4PkgView()
    {
        InitializeComponent();
        AddHandler(DragDrop.DropEvent, OnDrop);
    }

    private void OnDrop(object? sender, DragEventArgs e)
    {
        for (var control = e.Source as Control; control is not null; control = control.Parent as Control)
            if (control.DataContext is PathField field && MainWindow.DroppedPaths(e).FirstOrDefault() is { } path) { e.Handled = field.TryDrop(path); return; }
    }
}
