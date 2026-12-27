using Avalonia;
using Avalonia.Controls;

namespace PSMultiTools.Controls;

/// <summary>Equal columns that adapt to the width. Every row is as high as its highest item.</summary>
public sealed class AdaptiveGrid : Panel
{
    public static readonly StyledProperty<double> MinItemWidthProperty = AvaloniaProperty.Register<AdaptiveGrid, double>(nameof(MinItemWidth), 280);
    public static readonly StyledProperty<double> SpacingProperty = AvaloniaProperty.Register<AdaptiveGrid, double>(nameof(Spacing), 12);
    public static readonly StyledProperty<int> MaxColumnsProperty = AvaloniaProperty.Register<AdaptiveGrid, int>(nameof(MaxColumns), 12);
    public static readonly StyledProperty<bool> StretchesSingleItemProperty = AvaloniaProperty.Register<AdaptiveGrid, bool>(nameof(StretchesSingleItem));
    private readonly List<double> rows = [];
    private int columns = 1;

    static AdaptiveGrid() => AffectsMeasure<AdaptiveGrid>(MinItemWidthProperty, SpacingProperty, MaxColumnsProperty, StretchesSingleItemProperty);

    public double MinItemWidth { get => GetValue(MinItemWidthProperty); set => SetValue(MinItemWidthProperty, value); }

    public double Spacing { get => GetValue(SpacingProperty); set => SetValue(SpacingProperty, value); }

    public int MaxColumns { get => GetValue(MaxColumnsProperty); set => SetValue(MaxColumnsProperty, value); }

    /// <summary>One item alone gets the whole width.</summary>
    public bool StretchesSingleItem { get => GetValue(StretchesSingleItemProperty); set => SetValue(StretchesSingleItemProperty, value); }

    protected override Size MeasureOverride(Size availableSize)
    {
        double width = double.IsFinite(availableSize.Width) ? availableSize.Width : MinItemWidth * Math.Min(MaxColumns, Math.Max(1, Children.Count));
        columns = Math.Clamp((int)((width + Spacing) / (MinItemWidth + Spacing)), 1, Math.Max(1, MaxColumns));
        if (StretchesSingleItem && Children.Count == 1) columns = 1;
        // Whole pixels, otherwise rounding pushes the last column over the edge.
        double itemWidth = Math.Floor(Math.Max(0, (width - (Spacing * (columns - 1))) / columns));

        rows.Clear();
        int column = 0;
        foreach (var child in Children)
        {
            if (!child.IsVisible) continue;
            child.Measure(new Size(itemWidth, double.PositiveInfinity));
            if (column == 0) rows.Add(0);
            rows[^1] = Math.Max(rows[^1], child.DesiredSize.Height);
            column = (column + 1) % columns;
        }
        return new Size(width, rows.Sum() + (Math.Max(0, rows.Count - 1) * Spacing));
    }

    protected override Size ArrangeOverride(Size finalSize)
    {
        double itemWidth = Math.Floor(Math.Max(0, (finalSize.Width - (Spacing * (columns - 1))) / columns));
        double y = 0;
        int column = 0, row = 0;
        foreach (var child in Children)
        {
            if (!child.IsVisible) continue;
            child.Arrange(new Rect(column * (itemWidth + Spacing), y, itemWidth, rows[row]));
            if (++column < columns) continue;
            column = 0;
            y += rows[row++] + Spacing;
        }
        return finalSize;
    }
}
