using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Classics;

/// <summary>Several fields side by side. Narrow windows put them below each other.</summary>
public sealed class FieldRow(params Field[] fields) : Field("")
{
    public IReadOnlyList<Field> Fields { get; } = fields;

    /// <summary>Smallest width of a column.</summary>
    public double MinWidth { get; init; } = 260;

    /// <summary>The fields show their errors themselves. The row only reports that there is one.</summary>
    public override string? Check()
    {
        bool valid = true;
        foreach (var field in Fields)
        {
            field.Error = field.IsVisible && field.IsEnabled ? field.Check() : null;
            valid &= field.Error is null;
        }
        return valid ? null : "";
    }
}
