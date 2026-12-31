using Avalonia.Threading;
using CommunityToolkit.Mvvm.ComponentModel;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Dialogs;

/// <summary>What to do with a file that exists already.</summary>
public enum OverwriteChoice
{
    Cancel,
    Replace,
    KeepBoth,
}

/// <summary>Shows dialogs inside the main window. All methods can be called from any thread.</summary>
public sealed partial class DialogService : ObservableObject
{
    private readonly List<DialogViewModel> stack = [];

    /// <summary>The dialog on top, or null.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsOpen))]
    public partial DialogViewModel? Current { get; private set; }

    public bool IsOpen => Current is not null;

    /// <summary>Shows a dialog and waits for its result.</summary>
    public async Task<TResult?> ShowAsync<TResult>(DialogViewModel<TResult> dialog)
    {
        if (!Dispatcher.UIThread.CheckAccess()) return await Dispatcher.UIThread.InvokeAsync(() => ShowAsync(dialog));
        stack.Add(dialog);
        Current = dialog;
        try { return await dialog.Completion; }
        finally
        {
            stack.Remove(dialog);
            Current = stack.LastOrDefault();
        }
    }

    /// <summary>A question with two buttons. Closing the dialog means no.</summary>
    public async Task<bool> ConfirmAsync(string title, string text, string? yes = null, string? no = null, bool dangerous = false, string? details = null)
        => await ShowAsync(new ChoiceDialog { Title = title, Text = text, Details = details, Choices = [new("no", no ?? T("Cancel")), new("yes", yes ?? T("Continue"), IsPrimary: !dangerous, IsDangerous: dangerous)] }) == "yes";

    public Task MessageAsync(string title, string text, string? details = null)
        => ShowAsync(new ChoiceDialog { Title = title, Text = text, Details = details, Choices = [new("ok", T("Close"), IsPrimary: true)] });

    public Task ErrorAsync(string title, Exception error)
    {
        Core.App.AppLog.Error(title, error);
        return MessageAsync(title, UserException.Describe(error));
    }

    /// <summary>Asks for a text. Null means cancelled.</summary>
    public Task<string?> AskTextAsync(string title, string text, string value = "", string? confirm = null, string placeholder = "", Func<string, string?>? validate = null)
        => ShowAsync(new PromptDialog { Title = title, Text = text, Original = value, Value = value, ConfirmLabel = confirm ?? T("Save"), Placeholder = placeholder, Validate = validate });

    /// <summary>Shows several buttons and returns the id of the pressed one, or null.</summary>
    public Task<string?> ChooseAsync(string title, string text, params DialogChoice[] choices)
        => ShowAsync(new ChoiceDialog { Title = title, Text = text, Choices = choices });

    /// <summary>Shows a list and returns the id of the chosen line, or null when the user cancels.</summary>
    public Task<string?> PickAsync(string title, string text, IEnumerable<DialogChoice> choices)
        => ShowAsync(new ChoiceDialog { Title = title, Text = text, Choices = [.. choices], IsList = true });

    public async Task<OverwriteChoice> ConfirmOverwriteAsync(string path) => await ChooseAsync(T("File already exists"), T($"{Path.GetFileName(path)} is already in {Path.GetDirectoryName(path)}."),
        new("cancel", T("Cancel")), new("both", T("Keep both")), new("replace", T("Replace"), IsPrimary: true)) switch
    {
        "replace" => OverwriteChoice.Replace,
        "both" => OverwriteChoice.KeepBoth,
        _ => OverwriteChoice.Cancel,
    };

    /// <summary>Resolves a target path: asks when it exists and returns the path to use, or null when the user cancels.</summary>
    public async Task<string?> ResolveTargetAsync(string path)
    {
        if (!File.Exists(path) && !Directory.Exists(path)) return path;
        return await ConfirmOverwriteAsync(path) switch
        {
            OverwriteChoice.Replace => path,
            OverwriteChoice.KeepBoth => FileNames.MakeUnique(path),
            _ => null,
        };
    }
}
