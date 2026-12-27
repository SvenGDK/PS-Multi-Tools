using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.Primitives;
using AvaloniaEdit;

namespace PSMultiTools.Controls;

/// <summary>Shows a <see cref="LogBuffer"/> and follows the end while the user has not scrolled up.</summary>
public sealed class LogView : Decorator
{
    public static readonly StyledProperty<LogBuffer?> BufferProperty = AvaloniaProperty.Register<LogView, LogBuffer?>(nameof(Buffer));
    private readonly TextEditor editor = new()
    {
        IsReadOnly = true,
        WordWrap = true,
        HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled,
        VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
        Padding = new Thickness(12, 9),
    };

    public LogView()
    {
        editor.Options.EnableHyperlinks = false;
        editor.Options.EnableEmailHyperlinks = false;
        editor.Options.AllowScrollBelowDocument = false;
        Child = editor;
    }

    public LogBuffer? Buffer { get => GetValue(BufferProperty); set => SetValue(BufferProperty, value); }

    /// <summary>The editor, for pages that add colors.</summary>
    public TextEditor Editor => editor;

    protected override void OnPropertyChanged(AvaloniaPropertyChangedEventArgs change)
    {
        base.OnPropertyChanged(change);
        if (change.Property != BufferProperty) return;
        var (before, after) = change.GetOldAndNewValue<LogBuffer?>();
        before?.Appended -= Follow;
        after?.Appended += Follow;
        editor.Document = after?.Document ?? new AvaloniaEdit.Document.TextDocument();
        Follow();
    }

    protected override void OnDetachedFromVisualTree(VisualTreeAttachmentEventArgs e)
    {
        Buffer?.Appended -= Follow;
        base.OnDetachedFromVisualTree(e);
    }

    protected override void OnAttachedToVisualTree(VisualTreeAttachmentEventArgs e)
    {
        base.OnAttachedToVisualTree(e);
        Buffer?.Appended -= Follow;
        Buffer?.Appended += Follow;
    }

    private void Follow()
    {
        if (editor.VerticalOffset + editor.ViewportHeight >= editor.ExtentHeight - 60) editor.ScrollToEnd();
    }
}
