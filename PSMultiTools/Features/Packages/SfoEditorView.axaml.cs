using Avalonia.Controls;
using PSMultiTools.Core.Formats;

namespace PSMultiTools.Features.Packages;

public sealed partial class SfoEditorView : UserControl
{
    public SfoEditorView() => InitializeComponent();

    private void OnLanguageChosen(object? sender, SelectionChangedEventArgs e)
    {
        if (e.AddedItems is not [SfoChoice language] || DataContext is not SfoEditorTool tool) return;
        LanguageList.SelectedItem = null;
        tool.AddLanguageCommand.Execute(language);
    }
}
