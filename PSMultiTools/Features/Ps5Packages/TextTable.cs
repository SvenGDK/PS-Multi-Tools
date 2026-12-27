using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.Templates;
using Avalonia.Layout;
using Avalonia.Media;

namespace PSMultiTools.Features.Ps5Packages;

/// <summary>A column of a <see cref="TextTable"/>.</summary>
/// <param name="Width">Width in pixels, or 0 for a share of the remaining space.</param>
/// <param name="IsCode">Letters of the same width, for offsets and ids.</param>
public sealed record TextColumn(string Title, double Width = 0, bool IsRight = false, bool IsCode = false);

/// <summary>A row of a <see cref="TextTable"/>.</summary>
/// <param name="Source">What the row stands for.</param>
public sealed record TextRow(IReadOnlyList<string> Cells, object? Source = null);

/// <summary>A table of texts whose columns can change while it is shown.</summary>
public sealed class TextTable : TableView
{
    public static readonly StyledProperty<IReadOnlyList<TextColumn>?> LayoutProperty = AvaloniaProperty.Register<TextTable, IReadOnlyList<TextColumn>?>(nameof(Layout));

    public IReadOnlyList<TextColumn>? Layout { get => GetValue(LayoutProperty); set => SetValue(LayoutProperty, value); }

    protected override Type StyleKeyOverride => typeof(TableView);

    protected override void OnPropertyChanged(AvaloniaPropertyChangedEventArgs change)
    {
        base.OnPropertyChanged(change);
        if (change.Property != LayoutProperty) return;
        Columns.Clear();
        foreach (var (index, column) in (Layout ?? []).Index())
            Columns.Add(new TableViewColumn
            {
                Header = column.Title,
                Width = column.Width > 0 ? new GridLength(column.Width) : GridLength.Star,
                MinWidth = 40,
                HorizontalContentAlignment = column.IsRight ? HorizontalAlignment.Right : HorizontalAlignment.Left,
                CellTemplate = new FuncDataTemplate<TextRow>((row, _) => CreateCell(row, index, column.IsCode)),
            });
    }

    private static TextBlock CreateCell(TextRow? row, int index, bool isCode)
    {
        string text = row is not null && index < row.Cells.Count ? row.Cells[index] : "";
        var cell = new TextBlock { Text = text, TextTrimming = TextTrimming.CharacterEllipsis, VerticalAlignment = VerticalAlignment.Center };
        if (isCode) cell.Classes.Add("code");
        if (text.Length > 24) ToolTip.SetTip(cell, text);
        return cell;
    }
}
