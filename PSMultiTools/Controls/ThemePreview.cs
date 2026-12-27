using Avalonia;
using Avalonia.Controls;
using Avalonia.Media;
using Avalonia.Styling;

namespace PSMultiTools.Controls;

/// <summary>A small picture of the window in the colors of one theme. It reads the palette directly, so it does not depend on the active theme.</summary>
public sealed class ThemePreview : Control
{
    public static readonly StyledProperty<ThemeVariant?> VariantProperty = AvaloniaProperty.Register<ThemePreview, ThemeVariant?>(nameof(Variant));

    static ThemePreview() => AffectsRender<ThemePreview>(VariantProperty);

    public ThemePreview() => Height = 74;

    public ThemeVariant? Variant { get => GetValue(VariantProperty); set => SetValue(VariantProperty, value); }

    public override void Render(DrawingContext context)
    {
        if (Variant is not { } variant) return;
        var frame = new Rect(Bounds.Size).Deflate(0.5);
        using var clip = context.PushClip(new RoundedRect(frame, 7));
        Fill(context, "Bg.App", frame, 7);

        var side = new Rect(0, 0, 34, frame.Bottom);
        Fill(context, "Bg.Side", side, 0);
        for (int i = 0; i < 3; i++) Fill(context, i == 0 ? "Accent" : "Fg.Muted", new Rect(8, 12 + (i * 10), 19, 4), 2);

        double width = (frame.Width - side.Width - 24) / 2, height = (frame.Height - 24) / 2;
        for (int row = 0; row < 2; row++)
            for (int column = 0; column < 2; column++)
            {
                var card = new Rect(side.Width + 9 + (column * (width + 6)), 9 + (row * (height + 6)), Math.Max(0, width), Math.Max(0, height));
                Fill(context, (row, column) switch { (0, 0) => "Plate", (1, 1) => "Accent", _ => "Bg.Card" }, card, 4);
                if (row != column) context.DrawRectangle(null, new Pen(Brush("Line", variant)), card.Deflate(0.5), 4, 4);
            }
        context.DrawRectangle(null, new Pen(Brush("Line.Strong", variant)), frame, 7, 7);

        void Fill(DrawingContext target, string key, Rect area, double radius) => target.DrawRectangle(Brush(key, variant), null, area, radius, radius);
    }

    private static IBrush? Brush(string key, ThemeVariant variant) => Application.Current?.TryGetResource(key, variant, out object? found) == true ? found as IBrush : null;
}
