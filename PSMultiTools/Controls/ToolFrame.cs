using Avalonia;
using Avalonia.Controls;

namespace PSMultiTools.Controls;

/// <summary>
/// Frame of every tool page: way back, title, description, content, progress, result and log.
/// The data context has to be a ToolViewModel. The template is in Theme/Templates.axaml.
/// </summary>
public class ToolFrame : ContentControl
{
    public static readonly StyledProperty<bool> IsWideProperty = AvaloniaProperty.Register<ToolFrame, bool>(nameof(IsWide));

    /// <summary>True for pages that use the whole window and scroll their parts themselves. False for forms.</summary>
    public bool IsWide { get => GetValue(IsWideProperty); set => SetValue(IsWideProperty, value); }
}
