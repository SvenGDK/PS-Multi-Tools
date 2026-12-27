using Avalonia;
using Avalonia.Controls;
using Avalonia.Media;
using Avalonia.Threading;
using AvaloniaEdit.Document;
using AvaloniaEdit.Rendering;

namespace PSMultiTools.Features.Ps5Network;

public sealed partial class KernelLogView : UserControl
{
    private KernelLogTool? tool;

    public KernelLogView()
    {
        InitializeComponent();
        Editor.Options.EnableHyperlinks = false;
        Editor.Options.EnableEmailHyperlinks = false;
        Editor.Options.AllowScrollBelowDocument = false;
        Editor.TextArea.TextView.LineTransformers.Add(new WordColors(() => tool?.Rules ?? []));
    }

    protected override void OnDataContextChanged(EventArgs e)
    {
        base.OnDataContextChanged(e);
        tool?.Appended -= Follow;
        tool?.AppearanceChanged -= Restyle;
        tool = DataContext as KernelLogTool;
        if (tool is null) return;
        tool.Appended += Follow;
        tool.AppearanceChanged += Restyle;
        Editor.Document = tool.Document;
        Restyle();
    }

    protected override void OnAttachedToVisualTree(VisualTreeAttachmentEventArgs e)
    {
        base.OnAttachedToVisualTree(e);
        Dispatcher.UIThread.Post(Follow);
    }

    private void Follow()
    {
        if (tool is { Follow: true }) Editor.ScrollToEnd();
    }

    private void Restyle()
    {
        if (tool is null) return;
        Editor.FontSize = tool.FontSize;
        if (tool.TextColor is { } text) Editor.Foreground = new SolidColorBrush(text);
        else Editor.ClearValue(ForegroundProperty);
        if (tool.BackColor is { } back) Back.Background = new SolidColorBrush(back);
        else Back.Bind(Border.BackgroundProperty, this.GetResourceObservable("Bg.Sunken"));
        Editor.TextArea.TextView.Redraw();
    }

    /// <summary>Draws the words of the rules in their colors. Only visible lines are looked at.</summary>
    private sealed class WordColors(Func<IReadOnlyList<LogRule>> rules) : DocumentColorizingTransformer
    {
        protected override void ColorizeLine(DocumentLine line)
        {
            var current = rules();
            if (current.Count == 0 || line.Length == 0) return;
            string text = CurrentContext.Document.GetText(line);
            foreach (var rule in current)
                for (int at = text.IndexOf(rule.Word, StringComparison.Ordinal); at >= 0; at = text.IndexOf(rule.Word, at + rule.Word.Length, StringComparison.Ordinal))
                    ChangeLinePart(line.Offset + at, line.Offset + at + rule.Word.Length, element => element.TextRunProperties.SetForegroundBrush(rule.Brush));
        }
    }
}
