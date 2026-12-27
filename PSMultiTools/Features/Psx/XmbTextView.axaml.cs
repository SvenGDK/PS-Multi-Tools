using System.ComponentModel;
using Avalonia.Controls;
using Avalonia.Media;
using AvaloniaEdit;
using AvaloniaEdit.Document;
using AvaloniaEdit.Rendering;
using AvaloniaEdit.Search;
using PSMultiTools.Core.Psx.Xmb;

namespace PSMultiTools.Features.Psx;

public sealed partial class XmbTextView : UserControl
{
    private readonly TokenColorizer colorizer;
    private XmbTextTool? page;

    public XmbTextView()
    {
        InitializeComponent();
        colorizer = new TokenColorizer(Editor);
        Editor.TextArea.TextView.LineTransformers.Add(colorizer);
        Editor.Options.EnableHyperlinks = false;
        Editor.Options.EnableEmailHyperlinks = false;
        var search = SearchPanel.Install(Editor);
        UndoButton.Click += (_, _) => Editor.Undo();
        RedoButton.Click += (_, _) => Editor.Redo();
        FindButton.Click += (_, _) => { search.Open(); Avalonia.Threading.Dispatcher.UIThread.Post(search.Reactivate); };
        ActualThemeVariantChanged += (_, _) => Editor.TextArea.TextView.Redraw();
    }

    protected override void OnDataContextChanged(EventArgs e)
    {
        base.OnDataContextChanged(e);
        page?.PropertyChanged -= OnPageChanged;
        page = DataContext as XmbTextTool;
        page?.PropertyChanged += OnPageChanged;
        UseSyntax();
    }

    private void OnPageChanged(object? sender, PropertyChangedEventArgs e)
    {
        if (e.PropertyName == nameof(XmbTextTool.Syntax)) UseSyntax();
        if (e.PropertyName == nameof(XmbTextTool.FilePath)) Editor.ScrollToHome();
    }

    private void UseSyntax()
    {
        if (page?.Syntax is not { } choice) return;
        colorizer.Syntax = choice.Syntax;
        Editor.TextArea.TextView.Redraw();
    }

    /// <summary>Colors the parts of XML files and dictionaries with the colors of the theme.</summary>
    private sealed class TokenColorizer(TextEditor editor) : DocumentColorizingTransformer
    {
        private IReadOnlyList<XmbToken> tokens = [];
        private ITextSourceVersion? version;
        private XmbSyntax syntax;

        public XmbSyntax Syntax { get => syntax; set => (syntax, version) = (value, null); }

        protected override void ColorizeLine(DocumentLine line)
        {
            var document = CurrentContext.Document;
            if (version is null || !ReferenceEquals(version, document.Version)) (tokens, version) = (XmbTokens.Find(document.Text, syntax), document.Version);
            for (int i = FirstAt(line.Offset); i < tokens.Count && tokens[i].Start < line.EndOffset; i++)
            {
                int start = Math.Max(line.Offset, tokens[i].Start), end = Math.Min(line.EndOffset, tokens[i].Start + tokens[i].Length);
                if (start < end && Brush(tokens[i].Kind) is { } brush) ChangeLinePart(start, end, element => element.TextRunProperties.SetForegroundBrush(brush));
            }
        }

        /// <summary>The first part that ends behind a position. Parts never overlap, so they are also sorted by their ends.</summary>
        private int FirstAt(int offset)
        {
            int low = 0, high = tokens.Count;
            while (low < high)
            {
                int middle = (low + high) / 2;
                if (tokens[middle].Start + tokens[middle].Length <= offset) low = middle + 1;
                else high = middle;
            }
            return low;
        }

        private IBrush? Brush(XmbTokenKind kind)
        {
            string key = kind switch
            {
                XmbTokenKind.Tag => "Accent.Text",
                XmbTokenKind.Name => syntax == XmbSyntax.Dictionary ? "Accent.Text" : "Fg.Dim",
                XmbTokenKind.Text => "Ok",
                XmbTokenKind.Number => "Warn",
                _ => "Fg.Muted",
            };
            return editor.TryFindResource(key, editor.ActualThemeVariant, out object? value) ? value as IBrush : null;
        }
    }
}
