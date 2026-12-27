using Avalonia.Controls;

namespace PSMultiTools.Controls;

/// <summary>Reads the selected rows of a list with several selected rows.</summary>
internal static class SelectedRows
{
    /// <summary>
    /// The selected rows that the list shows right now. While a list gets new rows, it still reports the old ones as selected.
    /// Without this check a button such as "Delete" would work with rows that nobody sees anymore.
    /// </summary>
    public static IReadOnlyList<T> Of<T>(ListBox list) where T : class
    {
        if (list.SelectedItems is not { Count: > 0 } selected) return [];
        var shown = new HashSet<object>(list.ItemsSource?.OfType<object>() ?? [], ReferenceEqualityComparer.Instance);
        return [.. selected.OfType<T>().Where(shown.Contains)];
    }
}
