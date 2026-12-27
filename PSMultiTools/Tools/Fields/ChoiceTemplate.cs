using Avalonia.Controls;
using Avalonia.Controls.Templates;

namespace PSMultiTools.Tools.Fields;

/// <summary>Builds the drop-down list or the buttons of a <see cref="ChoiceField"/>. Only one of them exists, because each list writes its selection back.</summary>
public sealed class ChoiceTemplate : IDataTemplate
{
    public IDataTemplate? List { get; set; }

    public IDataTemplate? Buttons { get; set; }

    public bool Match(object? data) => data is ChoiceField;

    public Control? Build(object? data) => (data is ChoiceField { AsButtons: true } ? Buttons : List)?.Build(data);
}
