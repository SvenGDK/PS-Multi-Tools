using System.Collections.Specialized;
using Avalonia;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Layout;

namespace PSMultiTools.Controls;

/// <summary>
/// A grid of equal tiles for list boxes. Only the visible tiles exist as controls, so large libraries stay fast.
/// </summary>
public sealed class VirtualizingGridPanel : VirtualizingPanel
{
    public static readonly StyledProperty<double> MinItemWidthProperty = AvaloniaProperty.Register<VirtualizingGridPanel, double>(nameof(MinItemWidth), 150);
    public static readonly StyledProperty<double> ItemHeightProperty = AvaloniaProperty.Register<VirtualizingGridPanel, double>(nameof(ItemHeight), 200);
    public static readonly StyledProperty<double> SpacingProperty = AvaloniaProperty.Register<VirtualizingGridPanel, double>(nameof(Spacing), 12);

    private readonly SortedDictionary<int, Control> realized = [];
    private readonly Stack<Control> pool = [];
    private Rect viewport;
    private int columns = 1;
    private double itemWidth;

    static VirtualizingGridPanel() => AffectsMeasure<VirtualizingGridPanel>(MinItemWidthProperty, ItemHeightProperty, SpacingProperty);

    public VirtualizingGridPanel() => EffectiveViewportChanged += OnEffectiveViewportChanged;

    public double MinItemWidth { get => GetValue(MinItemWidthProperty); set => SetValue(MinItemWidthProperty, value); }

    public double ItemHeight { get => GetValue(ItemHeightProperty); set => SetValue(ItemHeightProperty, value); }

    public double Spacing { get => GetValue(SpacingProperty); set => SetValue(SpacingProperty, value); }

    private double RowHeight => ItemHeight + Spacing;

    protected override Size MeasureOverride(Size availableSize)
    {
        double width = double.IsFinite(availableSize.Width) ? availableSize.Width : 800;
        columns = Math.Max(1, (int)((width + Spacing) / (MinItemWidth + Spacing)));
        itemWidth = Math.Max(1, (width - (Spacing * (columns - 1))) / columns);
        int count = Items.Count;
        var (first, last) = VisibleRange(count);

        foreach (int index in realized.Keys.Where(i => i < first || i > last).ToList())
            if (!realized[index].IsKeyboardFocusWithin || index >= count) Recycle(index);
        for (int index = first; index <= last; index++)
            if (!realized.ContainsKey(index)) realized[index] = Realize(index);
        foreach (var control in realized.Values) control.Measure(new Size(itemWidth, ItemHeight));

        int rows = (count + columns - 1) / columns;
        return new Size(width, Math.Max(0, (rows * RowHeight) - Spacing));
    }

    protected override Size ArrangeOverride(Size finalSize)
    {
        foreach (var (index, control) in realized) control.Arrange(RectOf(index));
        return finalSize;
    }

    protected override void OnItemsChanged(IReadOnlyList<object?> items, NotifyCollectionChangedEventArgs e)
    {
        foreach (int index in realized.Keys.ToList()) Recycle(index);
        InvalidateMeasure();
    }

    protected override Control? ContainerFromIndex(int index) => realized.GetValueOrDefault(index);

    protected override int IndexFromContainer(Control container)
    {
        foreach (var (index, control) in realized) if (ReferenceEquals(control, container)) return index;
        return -1;
    }

    protected override IEnumerable<Control>? GetRealizedContainers() => realized.Values;

    protected override Control? ScrollIntoView(int index)
    {
        if (index < 0 || index >= Items.Count) return null;
        if (!realized.TryGetValue(index, out var control))
        {
            realized[index] = control = Realize(index);
            control.Measure(new Size(itemWidth, ItemHeight));
            control.Arrange(RectOf(index));
        }
        control.BringIntoView();
        return control;
    }

    protected override IInputElement? GetControl(NavigationDirection direction, IInputElement? from, bool wrap)
    {
        int count = Items.Count;
        if (count == 0) return null;
        int current = from is Control control ? IndexFromContainer(control) : -1;
        int page = Math.Max(1, (int)(viewport.Height / RowHeight)) * columns;
        int target = direction switch
        {
            NavigationDirection.First => 0,
            NavigationDirection.Last => count - 1,
            NavigationDirection.Next or NavigationDirection.Right => current + 1,
            NavigationDirection.Previous or NavigationDirection.Left => current - 1,
            NavigationDirection.Up => current - columns,
            NavigationDirection.Down => current + columns,
            NavigationDirection.PageUp => Math.Max(current % columns, current - page),
            NavigationDirection.PageDown => Math.Min(count - 1, current + page),
            _ => current,
        };
        if (target < 0 || target >= count) return from;
        return ScrollIntoView(target);
    }

    private Rect RectOf(int index) => new(index % columns * (itemWidth + Spacing), index / columns * RowHeight, itemWidth, ItemHeight);

    private (int First, int Last) VisibleRange(int count)
    {
        if (count == 0) return (0, -1);
        double top = viewport.Height > 0 ? viewport.Top : 0;
        double height = viewport.Height > 0 ? viewport.Height : 900;
        int firstRow = Math.Max(0, (int)(top / RowHeight) - 1);
        int lastRow = (int)((top + height) / RowHeight) + 1;
        return (Math.Min(count - 1, firstRow * columns), Math.Min(count - 1, ((lastRow + 1) * columns) - 1));
    }

    private void OnEffectiveViewportChanged(object? sender, EffectiveViewportChangedEventArgs e)
    {
        var before = VisibleRange(Items.Count);
        viewport = e.EffectiveViewport.Intersect(new Rect(Bounds.Size));
        if (VisibleRange(Items.Count) != before) InvalidateMeasure();
    }

    private Control Realize(int index)
    {
        var generator = ItemContainerGenerator ?? throw new InvalidOperationException("The panel is not attached to a list.");
        object? item = Items[index];
        if (!generator.NeedsContainer(item, index, out object? recycleKey)) throw new NotSupportedException("Lists with controls as items are not supported.");
        if (!pool.TryPop(out var container)) container = generator.CreateContainer(item, index, recycleKey);
        container.IsVisible = true;
        generator.PrepareItemContainer(container, item, index);
        AddInternalChild(container);
        generator.ItemContainerPrepared(container, item, index);
        return container;
    }

    private void Recycle(int index)
    {
        var container = realized[index];
        realized.Remove(index);
        ItemContainerGenerator!.ClearItemContainer(container);
        RemoveInternalChild(container);
        pool.Push(container);
    }
}
