using Avalonia.Controls;
using Avalonia.Interactivity;

namespace PSMultiTools.Features.Ps5Library;

public sealed partial class JsonEditorView : UserControl
{
    private JsonEditorTool? tool;

    public JsonEditorView() => InitializeComponent();

    protected override void OnDataContextChanged(EventArgs e)
    {
        base.OnDataContextChanged(e);
        if (tool is not null) { tool.PlaceRequested -= Text.Show; tool.PropertyChanged -= OnToolChanged; }
        tool = DataContext as JsonEditorTool;
        if (tool is null) return;
        tool.PlaceRequested += Text.Show;
        tool.PropertyChanged += OnToolChanged;
    }

    /// <summary>Another group starts at its first row.</summary>
    private void OnToolChanged(object? sender, System.ComponentModel.PropertyChangedEventArgs e)
    {
        if (e.PropertyName == nameof(JsonEditorTool.SelectedGroup)) RowsScroll.Offset = default;
    }

    private void OnTemplateClick(object? sender, RoutedEventArgs e) => NewButton.Flyout?.Hide();
}
