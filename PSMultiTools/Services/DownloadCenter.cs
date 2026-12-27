using Avalonia.Threading;
using PSMultiTools.Core.Archives;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Downloads;

namespace PSMultiTools.Services;

/// <summary>What to download and where to put it.</summary>
public sealed record DownloadRequest(string Url, string Title)
{
    /// <summary>Own file name. Without it the name comes from the server.</summary>
    public string? FileName { get; init; }

    /// <summary>Own folder. Without it the download folder of the settings is used.</summary>
    public string? Folder { get; init; }

    public string? Sha256 { get; init; }

    /// <summary>Client for servers with special rules, for example an untrusted certificate.</summary>
    public HttpClient? Client { get; init; }

    /// <summary>Replaces an existing file without asking.</summary>
    public bool Overwrite { get; init; }
}

public enum DownloadOutcome
{
    Completed,
    Cancelled,
    Failed,
}

/// <summary>Result of a download with the path of the file.</summary>
public sealed record DownloadResult(DownloadOutcome Outcome, string? Path);

/// <summary>Runs downloads in the background, at most three at the same time.</summary>
public sealed class DownloadCenter
{
    private readonly SemaphoreSlim slots = new(3);

    /// <summary>Starts a download and returns when it is finished. The caller does not have to wait.</summary>
    public async Task<DownloadResult> StartAsync(DownloadRequest request)
    {
        if (!Dispatcher.UIThread.CheckAccess()) return await Dispatcher.UIThread.InvokeAsync(() => StartAsync(request));
        if (!Uri.TryCreate(request.Url, UriKind.Absolute, out var address) || address.Scheme is not ("http" or "https"))
        {
            AppHost.Toasts.Error(T($"{request.Title}: the download address is not valid."));
            return new DownloadResult(DownloadOutcome.Failed, null);
        }

        var item = AppHost.Activity.Add(new ActivityItem { Title = request.Title, Icon = "Icon.Download", Detail = address.Host, State = ActivityState.Waiting, Status = T("Waiting"), Retry = () => _ = StartAsync(request) });
        bool entered = false;
        try
        {
            await slots.WaitAsync(item.Token);
            entered = true;
            item.State = ActivityState.Running;
            item.Status = T("Connecting");
            var download = new FileDownload(request.Client);
            var remote = await Task.Run(() => download.ProbeAsync(address, item.Token), item.Token);

            string folder = request.Folder ?? AppHost.Settings.EffectiveDownloadFolder;
            string wanted = Path.Combine(folder, request.FileName is { } own ? FileNames.Clean(own) : remote.FileName);
            string? target = request.Overwrite ? wanted : await AppHost.Dialogs.ResolveTargetAsync(wanted);
            if (target is null) throw new OperationCanceledException();
            item.Detail = target;

            var progress = new Progress<TransferState>(s =>
            {
                item.IsIndeterminate = s.Total is null;
                if (s.Total is { } total and > 0) item.Percent = 100.0 * s.Done / total;
                string amount = s.Total is { } t ? T($"{ByteSize.Format(s.Done)} of {ByteSize.Format(t)}") : ByteSize.Format(s.Done);
                item.Status = s.BytesPerSecond <= 0 ? amount : s.Remaining is { } left ? ListOf([amount, ByteSize.FormatSpeed(s.BytesPerSecond), T($"{ByteSize.FormatTime(left)} left")]) : ListOf([amount, ByteSize.FormatSpeed(s.BytesPerSecond)]);
            });
            await Task.Run(() => download.DownloadAsync(address, target, request.Sha256, progress, item.Token), item.Token);

            item.OutputPath = target;
            item.Percent = 100;
            item.IsIndeterminate = false;
            item.Status = ByteSize.Format(ByteSize.OfFile(target));
            item.State = ActivityState.Done;
            var actions = new List<ToastAction> { new(T("Open folder"), () => SystemOpen.Reveal(target)) };
            if (ArchiveExtractor.IsArchive(target)) actions.Insert(0, new ToastAction(T("Extract"), () => Extract(target)));
            AppHost.Toasts.Success(T($"{request.Title} was downloaded."), [.. actions]);
            return new DownloadResult(DownloadOutcome.Completed, target);
        }
        catch (OperationCanceledException)
        {
            item.Status = "";
            item.State = ActivityState.Cancelled;
            return new DownloadResult(DownloadOutcome.Cancelled, null);
        }
        catch (Exception ex)
        {
            Core.App.AppLog.Error($"Download of {request.Url} failed", ex);
            item.Status = UserException.Describe(ex);
            item.State = ActivityState.Failed;
            AppHost.Toasts.Error(Titled(request.Title, item.Status));
            return new DownloadResult(DownloadOutcome.Failed, null);
        }
        finally
        {
            if (entered) slots.Release();
        }
    }

    /// <summary>Extracts an archive into a folder with its name, next to it.</summary>
    public void Extract(string archive)
    {
        string target = FileNames.MakeUnique(Path.Combine(Path.GetDirectoryName(archive)!, Path.GetFileNameWithoutExtension(archive)));
        var item = new ActivityItem { Title = T($"Extract {Path.GetFileName(archive)}"), Icon = "Icon.FileArchive", Detail = target };
        _ = AppHost.Activity.RunAsync(item, operation =>
        {
            ArchiveExtractor.Extract(archive, target, operation);
            return Task.FromResult<string?>(target);
        });
    }
}
