using Avalonia;
using Avalonia.Controls;

namespace PSMultiTools.Features.Packages;

/// <summary>Hides less important columns of a table when there is not enough room: set <c>ResponsiveTable.From="500"</c> on a column and <c>IsEnabled</c> on the table.</summary>
public sealed class ResponsiveTable : AvaloniaObject
{
    /// <summary>Width of the table from which the column is shown.</summary>
    public static readonly AttachedProperty<double> FromProperty = AvaloniaProperty.RegisterAttached<ResponsiveTable, TableViewColumn, double>("From");

    public static readonly AttachedProperty<bool> IsEnabledProperty = AvaloniaProperty.RegisterAttached<ResponsiveTable, TableView, bool>("IsEnabled");

    static ResponsiveTable() => IsEnabledProperty.Changed.AddClassHandler<TableView>((table, e) =>
    {
        table.SizeChanged -= OnSizeChanged;
        if (e.GetNewValue<bool>()) table.SizeChanged += OnSizeChanged;
    });

    public static double GetFrom(TableViewColumn column) => column.GetValue(FromProperty);

    public static void SetFrom(TableViewColumn column, double value) => column.SetValue(FromProperty, value);

    public static bool GetIsEnabled(TableView table) => table.GetValue(IsEnabledProperty);

    public static void SetIsEnabled(TableView table, bool value) => table.SetValue(IsEnabledProperty, value);

    private static void OnSizeChanged(object? sender, SizeChangedEventArgs e)
    {
        foreach (var column in ((TableView)sender!).Columns)
            if (GetFrom(column) is > 0 and var from) column.IsVisible = e.NewSize.Width >= from;
    }
}
