using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Ps3;
using PSMultiTools.Services;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps3;

/// <summary>The key of a disc: typed, from a key file, or found by a search.</summary>
/// <param name="label">Name of the field.</param>
/// <param name="find">Searches the key and fills in <see cref="Text"/>.</param>
public sealed partial class DiscKeyField(string label, Func<Task> find) : Field(label)
{
    /// <summary>The path from the file dialog.</summary>
    private string? chosen;

    /// <summary>32 hex characters or the path of a key file.</summary>
    [ObservableProperty]
    public partial string Text { get; set; } = "";

    /// <summary>The key or path. Names can end with a space, so a chosen path stays exactly as it is.</summary>
    public string Value => Text == chosen ? Text : FileNames.FromInput(Text);

    partial void OnTextChanged(string value) => Error = null;

    public override string? Check()
    {
        if (Value.Length == 0) return T("Enter the key of the disc, choose a key file or select \"Find key\".");
        try { DiscKeys.FromInput(Value); }
        catch (Exception ex) when (ex is UserException or IOException or UnauthorizedAccessException) { return UserException.Describe(ex); }
        return null;
    }

    [RelayCommand]
    private Task FindAsync() => find();

    [RelayCommand]
    private async Task BrowseAsync()
    {
        if (await AppHost.Files.OpenFileAsync(T("Key file"), "ps3.keys", new FileType(T("Disc keys"), "*.dkey", "*.key", "*.txt")) is not { } file) return;
        Text = chosen = file;
        Help = null;
    }
}
