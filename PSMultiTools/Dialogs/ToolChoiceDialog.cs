using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Tools;

namespace PSMultiTools.Dialogs;

/// <summary>Lists the tools that can open a dropped file.</summary>
public sealed partial class ToolChoiceDialog : DialogViewModel<ToolInfo>
{
    /// <summary>What the file was recognized as.</summary>
    public required string Kind { get; init; }

    public required IReadOnlyList<ToolInfo> Tools { get; init; }

    [RelayCommand]
    private void Choose(ToolInfo tool) => Close(tool);
}
