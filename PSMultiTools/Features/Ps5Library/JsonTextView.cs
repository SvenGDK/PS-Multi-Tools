using System.Text.RegularExpressions;
using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.Primitives;
using Avalonia.Media;
using Avalonia.Threading;
using AvaloniaEdit;
using AvaloniaEdit.Document;
using AvaloniaEdit.Rendering;
using PSMultiTools.Core.Ps5;

namespace PSMultiTools.Features.Ps5Library;

/// <summary>Text editor for JSON with the colors of the theme. The line with an error is marked.</summary>
public sealed partial class JsonTextView : Decorator
{
    public static readonly StyledProperty<TextDocument?> DocumentProperty = AvaloniaProperty.Register<JsonTextView, TextDocument?>(nameof(Document));
    public static readonly StyledProperty<JsonProblem?> ProblemProperty = AvaloniaProperty.Register<JsonTextView, JsonProblem?>(nameof(Problem));
    private readonly TextEditor editor = new()
    {
        ShowLineNumbers = true, HorizontalScrollBarVisibility = ScrollBarVisibility.Auto, VerticalScrollBarVisibility = ScrollBarVisibility.Auto, Padding = new Thickness(8, 9),
    };

    public JsonTextView()
    {
        editor.Options.EnableHyperlinks = false;
        editor.Options.EnableEmailHyperlinks = false;
        editor.Options.ConvertTabsToSpaces = true;
        editor.Options.IndentationSize = 2;
        editor.TextArea.TextView.LineTransformers.Add(new Colors(this));
        editor.TextArea.TextView.BackgroundRenderers.Add(new ErrorLine(this));
        ActualThemeVariantChanged += (_, _) => editor.TextArea.TextView.Redraw();
        Child = editor;
    }

    public TextDocument? Document { get => GetValue(DocumentProperty); set => SetValue(DocumentProperty, value); }

    /// <summary>The first error of the text, or null.</summary>
    public JsonProblem? Problem { get => GetValue(ProblemProperty); set => SetValue(ProblemProperty, value); }

    /// <summary>Moves the cursor to a place and scrolls there. Line and column start at 1.</summary>
    public void Show(int line, int column) => Dispatcher.UIThread.Post(() =>
    {
        if (editor.Document is not { } document || line > document.LineCount) return;
        editor.TextArea.Caret.Location = new TextLocation(line, Math.Clamp(column, 1, document.GetLineByNumber(line).Length + 1));
        editor.ScrollTo(line, column);
        editor.TextArea.Focus();
    }, DispatcherPriority.Background);

    protected override void OnPropertyChanged(AvaloniaPropertyChangedEventArgs change)
    {
        base.OnPropertyChanged(change);
        if (change.Property == DocumentProperty) editor.Document = Document ?? new TextDocument();
        else if (change.Property == ProblemProperty) editor.TextArea.TextView.InvalidateLayer(KnownLayer.Background);
    }

    private IBrush? Brush(string key) => this.TryFindResource(key, ActualThemeVariant, out object? found) ? found as IBrush : null;

    [GeneratedRegex("""(?<name>"(?:[^"\\]|\\.)*")(?=\s*:)|(?<text>"(?:[^"\\]|\\.)*")|(?<number>-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?)|(?<word>\b(?:true|false|null)\b)""", RegexOptions.CultureInvariant)]
    private static partial Regex Parts();

    private sealed class Colors(JsonTextView view) : DocumentColorizingTransformer
    {
        protected override void ColorizeLine(DocumentLine line)
        {
            foreach (Match part in Parts().Matches(CurrentContext.Document.GetText(line)))
            {
                string key = part.Groups["name"].Success ? "Accent.Text" : part.Groups["text"].Success ? "Fg" : "Warn";
                if (view.Brush(key) is { } brush) ChangeLinePart(line.Offset + part.Index, line.Offset + part.Index + part.Length, e => e.TextRunProperties.SetForegroundBrush(brush));
            }
        }
    }

    private sealed class ErrorLine(JsonTextView view) : IBackgroundRenderer
    {
        public KnownLayer Layer => KnownLayer.Background;

        public void Draw(TextView textView, DrawingContext context)
        {
            if (view.Problem is not { Line: > 0 } problem || textView.Document is not { } document || problem.Line > document.LineCount || view.Brush("Bad.Soft") is not { } brush) return;
            textView.EnsureVisualLines();
            foreach (var rect in BackgroundGeometryBuilder.GetRectsForSegment(textView, document.GetLineByNumber(problem.Line), true))
                context.FillRectangle(brush, new Rect(0, rect.Y, textView.Bounds.Width, rect.Height));
        }
    }
}
