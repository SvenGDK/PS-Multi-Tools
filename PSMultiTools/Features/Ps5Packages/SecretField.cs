using CommunityToolkit.Mvvm.ComponentModel;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps5Packages;

/// <summary>A password or access token. It is shown as dots and kept in memory only.</summary>
public sealed partial class SecretField(string label) : Field(label)
{
    [ObservableProperty]
    public partial string Secret { get; set; } = "";

    public string Value => Secret.Trim();

    partial void OnSecretChanged(string value) => Error = null;

    public override string? Check() => IsRequired && Value.Length == 0 ? T("Enter a value.") : null;
}
