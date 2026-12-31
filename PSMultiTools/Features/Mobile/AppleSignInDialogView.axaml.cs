using System.ComponentModel;
using Avalonia.Controls;
using Avalonia.Threading;

namespace PSMultiTools.Features.Mobile;

public sealed partial class AppleSignInDialogView : UserControl
{
    private AppleSignInDialog? dialog;

    public AppleSignInDialogView()
    {
        InitializeComponent();
        AttachedToVisualTree += (_, _) => FocusField();
        DataContextChanged += (_, _) =>
        {
            if (dialog is not null) dialog.PropertyChanged -= OnChanged;
            dialog = DataContext as AppleSignInDialog;
            if (dialog is not null) dialog.PropertyChanged += OnChanged;
        };
    }

    private void OnChanged(object? sender, PropertyChangedEventArgs e)
    {
        if (e.PropertyName == nameof(AppleSignInDialog.IsWorking) && dialog!.IsIdle) FocusField();
    }

    /// <summary>The first empty field of the step.</summary>
    private void FocusField() => Dispatcher.UIThread.Post(() => (dialog switch { { IsCodeStep: true } => CodeBox, { Email.Length: > 0 } => PasswordBox, _ => EmailBox }).Focus());
}
