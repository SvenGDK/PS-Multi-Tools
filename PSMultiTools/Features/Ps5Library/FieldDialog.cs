using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Dialogs;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps5Library;

/// <summary>A dialog with the fields of the forms. The result is true when the user confirmed valid values.</summary>
public sealed partial class FieldDialog(params IReadOnlyList<Field> fields) : DialogViewModel<bool>
{
    public IReadOnlyList<FormSection> Sections { get; } = [new FormSection(null, fields)];

    public string ConfirmLabel { get; init; } = T("Save");

    [RelayCommand]
    private void Confirm()
    {
        bool valid = true;
        foreach (var field in Sections[0].Fields)
        {
            field.Error = field.IsVisible && field.IsEnabled ? field.Check() : null;
            valid &= field.Error is null;
        }
        if (valid) Close(true);
    }
}
