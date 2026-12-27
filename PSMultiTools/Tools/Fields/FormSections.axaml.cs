using Avalonia;
using Avalonia.Controls;

namespace PSMultiTools.Tools.Fields;

/// <summary>Draws the cards and fields of a form. Can also be used inside of own views.</summary>
public sealed partial class FormSections : UserControl
{
    public static readonly StyledProperty<IEnumerable<FormSection>?> SectionsProperty = AvaloniaProperty.Register<FormSections, IEnumerable<FormSection>?>(nameof(Sections));

    public FormSections() => InitializeComponent();

    public IEnumerable<FormSection>? Sections { get => GetValue(SectionsProperty); set => SetValue(SectionsProperty, value); }
}
