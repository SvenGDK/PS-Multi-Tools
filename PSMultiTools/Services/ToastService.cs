using System.Collections.ObjectModel;
using Avalonia.Threading;
using CommunityToolkit.Mvvm.Input;

namespace PSMultiTools.Services;

public enum ToastKind
{
    Info,
    Success,
    Error,
}

/// <summary>A button inside a toast.</summary>
public sealed record ToastAction(string Label, Action Run);

/// <summary>A short message in the corner of the window.</summary>
public sealed partial class Toast(ToastKind kind, string text, IReadOnlyList<ToastAction> actions, Action<Toast> close)
{
    public ToastKind Kind => kind;
    public string Text => text;
    public IReadOnlyList<ToastAction> Actions => actions;
    public bool HasActions => actions.Count > 0;
    public string Icon => kind switch { ToastKind.Success => "Icon.CircleCheck", ToastKind.Error => "Icon.CircleExclamationPoint", _ => "Icon.Info" };
    public bool IsSuccess => kind == ToastKind.Success;
    public bool IsError => kind == ToastKind.Error;

    [RelayCommand]
    private void Close() => close(this);

    [RelayCommand]
    private void Run(ToastAction action)
    {
        close(this);
        action.Run();
    }
}

/// <summary>Shows toasts. They disappear on their own, errors stay longer.</summary>
public sealed class ToastService
{
    private const int MaxVisible = 4;

    public ObservableCollection<Toast> Items { get; } = [];

    public void Info(string text, params ToastAction[] actions) => Show(ToastKind.Info, text, actions);

    public void Success(string text, params ToastAction[] actions) => Show(ToastKind.Success, text, actions);

    public void Error(string text, params ToastAction[] actions) => Show(ToastKind.Error, text, actions);

    private void Show(ToastKind kind, string text, ToastAction[] actions) => Dispatcher.UIThread.Post(() =>
    {
        var toast = new Toast(kind, text, actions, t => Items.Remove(t));
        Items.Add(toast);
        while (Items.Count > MaxVisible) Items.RemoveAt(0);
        DispatcherTimer.RunOnce(() => Items.Remove(toast), TimeSpan.FromSeconds(kind == ToastKind.Error || actions.Length > 0 ? 10 : 5));
    });
}
