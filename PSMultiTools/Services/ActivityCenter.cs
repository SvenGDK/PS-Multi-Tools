using System.Collections.ObjectModel;
using Avalonia.Threading;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Services;

public enum ActivityState
{
    Waiting,
    Running,
    Done,
    Failed,
    Cancelled,
}

/// <summary>A download, upload, copy or tool run.</summary>
public sealed partial class ActivityItem : ObservableObject
{
    private readonly CancellationTokenSource cancellation = new();

    public required string Title { get; init; }

    /// <summary>Resource name of the icon.</summary>
    public required string Icon { get; init; }

    /// <summary>Second line: target folder, server or tool name.</summary>
    [ObservableProperty]
    public partial string Detail { get; set; } = "";

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsActive), nameof(IsDone), nameof(IsFailed), nameof(CanRetry), nameof(CanOpen), nameof(StateText))]
    public partial ActivityState State { get; set; } = ActivityState.Running;

    /// <summary>0 to 100.</summary>
    [ObservableProperty]
    public partial double Percent { get; set; }

    [ObservableProperty]
    public partial bool IsIndeterminate { get; set; } = true;

    [ObservableProperty]
    public partial string Status { get; set; } = "";

    /// <summary>File or folder that was created.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(CanOpen), nameof(CanExtract))]
    public partial string? OutputPath { get; set; }

    /// <summary>Starts the same job again.</summary>
    public Action? Retry { get; init; }

    /// <summary>Shows the page this job belongs to.</summary>
    public Action? ShowPage { get; init; }

    public CancellationToken Token => cancellation.Token;

    public bool IsActive => State is ActivityState.Waiting or ActivityState.Running;
    public bool IsDone => State == ActivityState.Done;
    public bool IsFailed => State == ActivityState.Failed;
    public bool CanRetry => Retry is not null && State is ActivityState.Failed or ActivityState.Cancelled;
    public bool CanOpen => IsDone && OutputPath is not null;
    public bool CanExtract => IsDone && OutputPath is { } path && Core.Archives.ArchiveExtractor.IsArchive(path);
    public bool HasPage => ShowPage is not null;

    public string StateText => State switch
    {
        ActivityState.Waiting => T("Waiting"),
        ActivityState.Running => T("Running"),
        ActivityState.Done => T("Finished"),
        ActivityState.Failed => T("Failed"),
        _ => T("Canceled"),
    };

    /// <summary>Progress of a job shown on this item. Can be called from any thread.</summary>
    public IProgress<JobProgress> Progress() => new Progress<JobProgress>(p =>
    {
        IsIndeterminate = p.Fraction is null;
        if (p.Fraction is { } fraction) Percent = fraction * 100;
        if (p.Status is not null) Status = p.Status;
    });

    [RelayCommand]
    public void Cancel()
    {
        if (IsActive) cancellation.Cancel();
    }

    [RelayCommand]
    private void Restart()
    {
        AppHost.Activity.Remove(this);
        Retry?.Invoke();
    }

    [RelayCommand]
    private void Open()
    {
        if (OutputPath is { } path) SystemOpen.Reveal(path);
    }

    [RelayCommand]
    private void Extract()
    {
        if (OutputPath is { } path) AppHost.Downloads.Extract(path);
    }

    [RelayCommand]
    private void Show() => ShowPage?.Invoke();

    [RelayCommand]
    private void Remove() => AppHost.Activity.Remove(this);
}

/// <summary>List of all running and finished jobs of this session.</summary>
public sealed partial class ActivityCenter : ObservableObject
{
    public ObservableCollection<ActivityItem> Items { get; } = [];

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasRunning))]
    public partial int RunningCount { get; private set; }

    public bool HasRunning => RunningCount > 0;

    /// <summary>Adds an item at the top. Must be called on the UI thread.</summary>
    public ActivityItem Add(ActivityItem item)
    {
        Items.Insert(0, item);
        item.PropertyChanged += (_, e) => { if (e.PropertyName == nameof(ActivityItem.State)) Count(); };
        Count();
        return item;
    }

    public void Remove(ActivityItem item)
    {
        if (item.IsActive) item.Cancel();
        Items.Remove(item);
        Count();
    }

    public void CancelAll()
    {
        foreach (var item in Items.Where(i => i.IsActive).ToList()) item.Cancel();
    }

    [RelayCommand]
    private void ClearFinished()
    {
        foreach (var item in Items.Where(i => !i.IsActive).ToList()) Items.Remove(item);
    }

    /// <summary>
    /// Runs a job on a worker thread and shows it in the list. Errors end up on the item and in a message, they are never thrown.
    /// </summary>
    /// <param name="job">Returns the created file or folder, or null.</param>
    public async Task<bool> RunAsync(ActivityItem item, Func<Operation, Task<string?>> job, bool notify = true)
    {
        Dispatcher.UIThread.VerifyAccess();
        Add(item);
        item.State = ActivityState.Running;
        try
        {
            var operation = new Operation(item.Progress(), null, item.Token);
            item.OutputPath = await Task.Run(() => job(operation), item.Token);
            item.Percent = 100;
            item.IsIndeterminate = false;
            item.Status = "";
            item.State = ActivityState.Done;
            if (notify)
            {
                var actions = item.OutputPath is { } path ? new[] { new ToastAction(T("Open folder"), () => SystemOpen.Reveal(path)) } : [];
                AppHost.Toasts.Success(T($"{item.Title}: finished."), actions);
            }
            return true;
        }
        catch (OperationCanceledException) when (item.Token.IsCancellationRequested)
        {
            item.Status = "";
            item.State = ActivityState.Cancelled;
        }
        catch (Exception ex)
        {
            Core.App.AppLog.Error(item.Title, ex);
            item.Status = UserException.Describe(ex);
            item.State = ActivityState.Failed;
            if (notify) AppHost.Toasts.Error(Titled(item.Title, item.Status));
        }
        return false;
    }

    private void Count() => RunningCount = Items.Count(i => i.IsActive);
}
