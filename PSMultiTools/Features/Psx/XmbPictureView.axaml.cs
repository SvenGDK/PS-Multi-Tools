using Avalonia.Controls;
using Avalonia.Input;

namespace PSMultiTools.Features.Psx;

public sealed partial class XmbPictureView : UserControl
{
    public XmbPictureView()
    {
        InitializeComponent();
        View.PointerPressed += OnPick;
    }

    /// <summary>The picture can be zoomed, so the position is converted into pixels.</summary>
    private void OnPick(object? sender, PointerPressedEventArgs e)
    {
        if (DataContext is not XmbPictureTool { Picture: { } picture } page || View.Bounds.Width < 1 || View.Bounds.Height < 1) return;
        var position = e.GetPosition(View);
        page.Pick((int)(position.X / View.Bounds.Width * picture.PixelSize.Width), (int)(position.Y / View.Bounds.Height * picture.PixelSize.Height));
        e.Handled = true;
    }
}
