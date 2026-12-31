using Avalonia;
using Avalonia.Controls;
using Avalonia.Media;
using PSMultiTools.Core.Mobile;

namespace PSMultiTools.Controls;

/// <summary>Draws a QR code for a text, always black on white so every camera reads it.</summary>
public sealed class QrView : Control
{
    /// <summary>The white border that belongs to a code, in squares.</summary>
    private const int Quiet = 4;

    public static readonly StyledProperty<string?> TextProperty = AvaloniaProperty.Register<QrView, string?>(nameof(Text));

    private QrCode? code;

    /// <summary>A mirrored code cannot be read, so it stays the same for languages that are written from right to left.</summary>
    protected override bool BypassFlowDirectionPolicies => true;

    static QrView() => AffectsRender<QrView>(TextProperty);

    public string? Text { get => GetValue(TextProperty); set => SetValue(TextProperty, value); }

    protected override void OnPropertyChanged(AvaloniaPropertyChangedEventArgs change)
    {
        base.OnPropertyChanged(change);
        if (change.Property == TextProperty) code = Text is { Length: > 0 } text ? new QrCode(text) : null;
    }

    public override void Render(DrawingContext context)
    {
        if (code is null) return;
        double scaling = TopLevel.GetTopLevel(this)?.RenderScaling ?? 1;
        // Squares of whole pixels have sharp edges.
        double square = Math.Max(1, Math.Floor(Math.Min(Bounds.Width, Bounds.Height) * scaling / (code.Size + (2 * Quiet)))) / scaling, side = square * (code.Size + (2 * Quiet));
        double left = Math.Round((Bounds.Width - side) / 2 * scaling) / scaling, top = Math.Round((Bounds.Height - side) / 2 * scaling) / scaling;
        context.FillRectangle(Brushes.White, new Rect(left, top, side, side), 6);
        for (int y = 0; y < code.Size; y++)
            for (int x = 0; x < code.Size; x++)
            {
                if (!code[x, y]) continue;
                int from = x;
                while (x + 1 < code.Size && code[x + 1, y]) x++;
                context.FillRectangle(Brushes.Black, new Rect(left + ((Quiet + from) * square), top + ((Quiet + y) * square), (x - from + 1) * square, square));
            }
    }
}
