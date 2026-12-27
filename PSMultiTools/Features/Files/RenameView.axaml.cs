using Avalonia.Controls;
using Avalonia.Interactivity;
using PSMultiTools.Core.Files;

namespace PSMultiTools.Features.Files;

public sealed partial class RenameView : UserControl
{
    public RenameView() => InitializeComponent();

    /// <summary>Puts the field at the cursor, or in place of the selected text.</summary>
    private void OnFieldClick(object? sender, RoutedEventArgs e)
    {
        if ((sender as Control)?.DataContext is not PatternField field) return;
        string text = PatternBox.Text ?? "";
        int start = Math.Min(PatternBox.SelectionStart, PatternBox.SelectionEnd), end = Math.Max(PatternBox.SelectionStart, PatternBox.SelectionEnd);
        (start, end) = (Math.Clamp(start, 0, text.Length), Math.Clamp(end, 0, text.Length));
        PatternBox.Text = text[..start] + field.Token + text[end..];
        PatternBox.Focus();
        PatternBox.SelectionStart = PatternBox.SelectionEnd = PatternBox.CaretIndex = start + field.Token.Length;
    }
}
