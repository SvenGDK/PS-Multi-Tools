using Avalonia.Controls;
using Avalonia.Threading;

namespace PSMultiTools.Dialogs;

public sealed partial class PromptDialogView : UserControl
{
    public PromptDialogView()
    {
        InitializeComponent();
        AttachedToVisualTree += (_, _) => Dispatcher.UIThread.Post(() =>
        {
            Input.Focus();
            Input.SelectAll();
        });
    }
}
