using Avalonia.Controls;
using Avalonia.Data.Converters;
using PSMultiTools.Controls;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Packages;

namespace PSMultiTools.Features.Packages;

/// <summary>Converters of the package pages.</summary>
public static class PackageConverters
{
    public static FuncValueConverter<long, string> Size { get; } = new(ByteSize.Format);
}

public sealed partial class PackageInfoView : UserControl
{
    public PackageInfoView() => InitializeComponent();

    private void OnFilesSelected(object? sender, SelectionChangedEventArgs e)
    {
        if (sender is TableView { DataContext: FilesTab tab } table) tab.Select(SelectedRows.Of<PackageFile>(table));
    }
}
