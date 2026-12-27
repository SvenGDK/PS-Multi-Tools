using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;

namespace PSMultiTools.Dialogs;

/// <summary>Base of everything that is shown on top of the window.</summary>
public abstract partial class DialogViewModel : ObservableObject
{
    public string Title { get; init; } = "";

    /// <summary>Width of the dialog.</summary>
    public double Width { get; init; } = 460;

    /// <summary>Closes without a result, also used for the Escape key.</summary>
    [RelayCommand]
    public abstract void Dismiss();
}

/// <summary>A dialog with a result. Null means that the user closed it.</summary>
public abstract class DialogViewModel<TResult> : DialogViewModel
{
    private readonly TaskCompletionSource<TResult?> completion = new(TaskCreationOptions.RunContinuationsAsynchronously);

    internal Task<TResult?> Completion => completion.Task;

    public override void Dismiss() => completion.TrySetResult(default);

    protected void Close(TResult result) => completion.TrySetResult(result);
}
