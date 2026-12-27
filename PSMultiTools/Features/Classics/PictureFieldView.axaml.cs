using Avalonia.Controls;
using Avalonia.Input;
using PSMultiTools.Shell;

namespace PSMultiTools.Features.Classics;

public sealed partial class PictureFieldView : UserControl
{
    public PictureFieldView()
    {
        InitializeComponent();
        AddHandler(DragDrop.DropEvent, OnDrop);
    }

    private void OnDrop(object? sender, DragEventArgs e)
    {
        if (DataContext is not PictureField field || MainWindow.DroppedPaths(e).FirstOrDefault(File.Exists) is not { } path) return;
        e.Handled = true;
        _ = field.UseFileAsync(path);
    }
}
