using Avalonia.Controls;
using PSMultiTools.Controls;

namespace PSMultiTools.Features.Ps5Packages;

public sealed partial class ProjectEditorView : UserControl
{
    public ProjectEditorView()
    {
        InitializeComponent();
        Table.SelectionChanged += (_, _) => { if (DataContext is ProjectEditorTool tool) tool.SelectedRows = SelectedRows.Of<TextRow>(Table); };
    }
}
