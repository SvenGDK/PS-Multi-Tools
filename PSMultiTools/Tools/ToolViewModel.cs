using Avalonia.Threading;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Controls;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Packages;
using PSMultiTools.Services;
using PSMultiTools.Shell;

namespace PSMultiTools.Tools;

/// <summary>A follow-up button below the result, for example "Open in PKG viewer".</summary>
public sealed record ResultAction(string Label, Action Run);

/// <summary>One line of a report below the result.</summary>
public sealed record ResultLine(CheckLine Check)
{
    public bool IsRight => Check.State == CheckState.Right;
    public bool IsWarning => Check.State == CheckState.Warning;
    public bool IsWrong => Check.State == CheckState.Wrong;

    public string Icon => Check.State switch
    {
        CheckState.Right => "Icon.CircleCheck", CheckState.Warning => "Icon.TriangleExclamationPoint", CheckState.Wrong => "Icon.CircleX", _ => "Icon.CircleQuestionMark",
    };
}

/// <summary>Outcome of a job as shown on the page.</summary>
public sealed record ToolResult(string Message)
{
    /// <summary>The result of a check with all of its lines.</summary>
    public static ToolResult Of(CheckReport report) => new(report.Summary)
    {
        IsWarning = report.State is CheckState.Warning or CheckState.Unknown, IsError = report.State == CheckState.Wrong, Lines = [.. report.Lines.Select(l => new ResultLine(l))],
    };

    /// <summary>File or folder that was created. Adds the button "Open folder".</summary>
    public string? OutputPath { get; init; }

    /// <summary>True when the job ended, but something needs attention.</summary>
    public bool IsWarning { get; init; }

    public bool IsError { get; init; }

    public bool IsSuccess => !IsWarning && !IsError;

    public IReadOnlyList<ResultAction> Actions { get; init; } = [];

    public IReadOnlyList<ResultLine> Lines { get; init; } = [];

    public bool HasLines => Lines.Count > 0;

    public string Icon => IsError ? "Icon.CircleExclamationPoint" : IsWarning ? "Icon.TriangleExclamationPoint" : "Icon.CircleCheck";
}

/// <summary>Base of every tool page: title, job handling, progress, log and result.</summary>
public abstract partial class ToolViewModel : PageViewModel
{
    private ActivityItem? activity;

    /// <summary>Set when the page is created.</summary>
    public ToolInfo Info { get; internal set; } = null!;

    public override string Title => Info.Title;

    /// <summary>Side bar entry of the page the tool was opened from.</summary>
    internal string? OpenedFrom { get; set; }

    /// <summary>The console page the tool was opened from. Otherwise the only console of the tool, or none.</summary>
    public override string? NavigationKey => Info.Consoles.Any(c => c.ToString() == OpenedFrom) ? OpenedFrom : Info.Consoles is [var single] ? single.ToString() : null;

    public LogBuffer Log { get; } = new();

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsIdle), nameof(HasJobPanel))]
    [NotifyCanExecuteChangedFor(nameof(CancelCommand))]
    public partial bool IsBusy { get; private set; }

    public bool IsIdle => !IsBusy;

    /// <summary>0 to 100.</summary>
    [ObservableProperty]
    public partial double Percent { get; private set; }

    [ObservableProperty]
    public partial bool IsIndeterminate { get; private set; }

    [ObservableProperty]
    public partial string Status { get; private set; } = "";

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasResult), nameof(HasJobPanel), nameof(HasOutput))]
    public partial ToolResult? Result { get; protected set; }

    public bool HasResult => Result is not null;

    public bool HasOutput => Result?.OutputPath is not null;

    /// <summary>The panel with progress, result and log is only shown when there is something to show.</summary>
    public bool HasJobPanel => IsBusy || HasResult || Log.HasText;

    /// <summary>True for editors with changes that are not saved. The program asks before it quits.</summary>
    public virtual bool HasUnsavedChanges => false;

    /// <summary>Takes over files from drag and drop, the library or the command line.</summary>
    public virtual void UseFiles(IReadOnlyList<string> files) { }

    /// <summary>
    /// Runs a job on a worker thread with progress, log, cancel button and error message. Only one job runs at a time.
    /// </summary>
    /// <returns>The result, or null when the job failed, was cancelled or another one is running.</returns>
    protected async Task<ToolResult?> RunJobAsync(string title, Func<Operation, Task<ToolResult?>> job, bool keepLog = false)
    {
        Dispatcher.UIThread.VerifyAccess();
        if (IsBusy) return null;
        if (!keepLog) Log.Clear();
        Result = null;
        Percent = 0;
        IsIndeterminate = true;
        Status = title;
        IsBusy = true;
        var item = activity = AppHost.Activity.Add(new ActivityItem
        {
            Title = title,
            Icon = Info.Icon,
            Detail = Info.Title,
            ShowPage = () => AppHost.Navigator.Open(this),
        });
        var onItem = item.Progress();
        var progress = new Progress<JobProgress>(p =>
        {
            if (!ReferenceEquals(activity, item)) return;
            IsIndeterminate = p.Fraction is null;
            if (p.Fraction is { } fraction) Percent = fraction * 100;
            if (p.Status is { } text) Status = text;
            onItem.Report(p);
        });

        try
        {
            var operation = new Operation(progress, Log.Add, item.Token);
            var result = await Task.Run(() => job(operation), item.Token);
            Result = result;
            item.OutputPath = result?.OutputPath;
            item.Percent = 100;
            item.IsIndeterminate = false;
            item.Status = result?.Message ?? "";
            item.State = result?.IsError == true ? ActivityState.Failed : ActivityState.Done;
            if (!ReferenceEquals(AppHost.Navigator.Current, this) && result is not null)
            {
                var show = new ToastAction(T("Show"), () => AppHost.Navigator.Open(this));
                if (result.IsError) AppHost.Toasts.Error(Titled(Info.Title, result.Message), show);
                else AppHost.Toasts.Success(Titled(Info.Title, result.Message), show);
            }
            return result;
        }
        catch (OperationCanceledException) when (item.Token.IsCancellationRequested)
        {
            item.State = ActivityState.Cancelled;
            item.Status = "";
            Log.Add(T("Canceled."));
            Result = new ToolResult(T("Canceled. Unfinished files were removed.")) { IsWarning = true };
        }
        catch (Exception ex)
        {
            AppLog.Error($"{Info.Id}: {title}", ex);
            string message = UserException.Describe(ex);
            Log.Add(T($"Error: {message}"));
            item.State = ActivityState.Failed;
            item.Status = message;
            Result = new ToolResult(message) { IsError = true };
            if (!ReferenceEquals(AppHost.Navigator.Current, this)) AppHost.Toasts.Error(Titled(Info.Title, message), new ToastAction(T("Show"), () => AppHost.Navigator.Open(this)));
        }
        finally
        {
            IsBusy = false;
            Status = "";
            activity = null;
        }
        return null;
    }

    /// <summary>Shows an error on the page without a job, for example after a failed load.</summary>
    protected void ShowError(Exception error)
    {
        AppLog.Error(Info.Id, error);
        Result = new ToolResult(UserException.Describe(error)) { IsError = true };
    }

    [RelayCommand(CanExecute = nameof(IsBusy))]
    private void Cancel()
    {
        activity?.Cancel();
        Status = T("Stopping");
    }

    [RelayCommand]
    private void OpenOutput()
    {
        if (Result?.OutputPath is { } path) SystemOpen.Reveal(path);
    }

    [RelayCommand]
    private void ClearLog()
    {
        Log.Clear();
        OnPropertyChanged(nameof(HasJobPanel));
    }

    [RelayCommand]
    private static void RunAction(ResultAction action) => action.Run();
}
