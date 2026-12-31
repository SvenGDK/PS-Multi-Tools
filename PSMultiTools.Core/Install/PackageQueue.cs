using System.Diagnostics;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Install;

public enum SendState
{
    Waiting,
    Asking,
    Loading,
    Paused,
    Done,
    Failed,
    Cancelled,
}

/// <param name="Message">Reason of a failure or a hint for the user.</param>
public sealed record SendProgress(SendState State, long Loaded = 0, long Total = 0, double Speed = 0, TimeSpan? TimeLeft = null, string Message = "")
{
    public bool IsActive => State is SendState.Asking or SendState.Loading or SendState.Paused;

    /// <summary>0 to 1, or null when the size is not known.</summary>
    public double? Fraction => Total <= 0 ? null : Math.Clamp((double)Loaded / Total, 0, 1);
}

/// <summary>A package in the queue.</summary>
public sealed class SendItem
{
    private SendProgress progress;

    internal SendItem(SendPackage content) => (Content, progress) = (content, new SendProgress(SendState.Waiting, Total: content.Size));

    public SendPackage Content { get; }

    public SendProgress Progress => Volatile.Read(ref progress);

    /// <summary>True when the installer on the console can pause the download.</summary>
    public bool CanPause => Job is not null;

    /// <summary>Raised from worker threads.</summary>
    public event Action? Changed;

    internal IInstallTask? Job { get; set; }

    /// <summary>Ends the transfer of this package only.</summary>
    internal CancellationTokenSource? Stop { get; set; }

    internal void Change(Func<SendProgress, SendProgress> change)
    {
        SendProgress before;
        do before = Progress;
        while (!ReferenceEquals(Interlocked.CompareExchange(ref progress, change(before), before), before));
        Changed?.Invoke();
    }
}

/// <summary>Sends packages to a console, one after the other. The console loads them from the web server of this class.</summary>
/// <param name="log">Gets lines for the log, from worker threads.</param>
public sealed class PackageQueue(Action<string> log)
{
    private static readonly TimeSpan LingerTime = TimeSpan.FromSeconds(15), LingerMost = TimeSpan.FromMinutes(2);
    private readonly Lock gate = new();
    private List<SendItem> items = [];

    public IReadOnlyList<SendItem> Items { get { lock (gate) return items; } }

    /// <summary>The port that the PS4 uses in addition to the one of the web server when GoldHEN installs the packages.</summary>
    public static int SecondPort(int port) => port + 1;

    /// <summary>Raised when packages were added, removed or moved, from any thread.</summary>
    public event Action? Changed;

    /// <summary>Adds packages at the end. The packages of one game stay together, the game comes before its update and its add-ons.</summary>
    public void Add(IEnumerable<SendPackage> packages) => Update(list =>
    {
        var known = list.Where(i => i.Progress.IsActive || i.Progress.State == SendState.Waiting).Select(i => i.Content.Key).ToHashSet();
        return [.. list, .. packages.Where(p => known.Add(p.Key)).GroupBy(p => p.Group).SelectMany(g => g.OrderBy(p => p.Order)).Select(p => new SendItem(p))];
    });

    /// <summary>Takes a package out of the list. One that is being sent is cancelled first and stays in the list.</summary>
    public void Remove(SendItem item)
    {
        if (item.Progress.IsActive) item.Stop?.Cancel();
        else Update(list => [.. list.Where(i => i != item)]);
    }

    /// <summary>Removes everything that is finished, failed or cancelled.</summary>
    public void ClearFinished() => Update(list => [.. list.Where(i => i.Progress.IsActive || i.Progress.State == SendState.Waiting)]);

    /// <summary>Moves a waiting package one place up or down.</summary>
    public void Move(SendItem item, bool down) => Update(list =>
    {
        int from = list.IndexOf(item), to = down ? from + 1 : from - 1;
        if (from < 0 || to < 0 || to >= list.Count || list[to].Progress.State != SendState.Waiting) return list;
        List<SendItem> moved = [.. list];
        (moved[from], moved[to]) = (moved[to], moved[from]);
        return moved;
    });

    /// <summary>Lets a failed or cancelled package wait again. It keeps its place, because an update needs its game first.</summary>
    public static void Retry(SendItem item) => item.Change(_ => new SendProgress(SendState.Waiting, Total: item.Content.Size));

    public static async Task PauseAsync(SendItem item, Operation operation)
    {
        if (item.Job is not { } job) return;
        await job.PauseAsync(operation).ConfigureAwait(false);
        item.Change(p => p.State == SendState.Loading ? p with { State = SendState.Paused, Speed = 0, TimeLeft = null } : p);
    }

    public static async Task ResumeAsync(SendItem item, Operation operation)
    {
        if (item.Job is not { } job) return;
        await job.ResumeAsync(operation).ConfigureAwait(false);
        item.Change(p => p.State == SendState.Paused ? p with { State = SendState.Loading } : p);
    }

    /// <summary>
    /// Sends all waiting packages, also the ones that are added or tried again in the meantime, and returns when the console has loaded everything.
    /// A package that fails does not stop the others, except when the installer cannot be reached at all. Cancelling the operation while the console loads a
    /// package fails with an <see cref="OperationCanceledException"/>. Afterwards it only stops the web server.
    /// </summary>
    /// <param name="ownAddress">Address of this computer in the network of the console.</param>
    /// <returns>The packages whose turn came.</returns>
    public async Task<IReadOnlyCollection<SendItem>> RunAsync(string host, FoundInstaller installer, string ownAddress, int port, Operation operation)
    {
        HashSet<SendItem> handled = [];
        using var server = StartServer(port);
        log(T($"The web server is running on port {server.Port}."));
        await using (var service = PackageInstaller.Create(host, installer, ownAddress, port == 0 ? 0 : SecondPort(port)))
        {
            do
            {
                while (FirstWaiting is { } item)
                {
                    handled.Add(item);
                    using var stop = item.Stop = CancellationTokenSource.CreateLinkedTokenSource(operation.Token);
                    try { await SendAsync(item, server, service, installer.Kind, ownAddress, operation, stop.Token).ConfigureAwait(false); }
                    catch (OperationCanceledException) when (stop.IsCancellationRequested)
                    {
                        await CancelAsync(item).ConfigureAwait(false);
                        operation.ThrowIfCancelled();
                    }
                    catch (Exception ex)
                    {
                        string message = UserException.Describe(ex);
                        log($"{item.Content.Title}: {message}");
                        item.Change(p => p with { State = SendState.Failed, Message = message, Speed = 0, TimeLeft = null });
                        bool isExpected = ex is UserException or IOException or HttpRequestException or TimeoutException or UnauthorizedAccessException;
                        if (!isExpected || ex is UserException { InnerException: HttpRequestException or System.Net.Sockets.SocketException or TimeoutException or OperationCanceledException }) throw;
                    }
                    finally { (item.Job, item.Stop) = (null, null); }
                }
            }
            while (await LingerAsync(server, operation).ConfigureAwait(false));
        }
        return handled;
    }

    private SendItem? FirstWaiting => Items.FirstOrDefault(i => i.Progress.State == SendState.Waiting);

    /// <summary>The console can read parts of the last package again, so the server stays a moment. The connection to the installer stays open, too.</summary>
    /// <returns>True as soon as the user has added another package or tries one again.</returns>
    private async Task<bool> LingerAsync(PkgServer server, Operation operation)
    {
        if (server.Files.Any(f => f.LastRequest != 0))
        {
            operation.Begin(T("The console has loaded everything. The web server stops in a moment."));
            long start = Stopwatch.GetTimestamp();
            try { while (FirstWaiting is null && Stopwatch.GetElapsedTime(start) < LingerMost && Stopwatch.GetElapsedTime(server.Files.Max(f => f.LastRequest)) < LingerTime) await Task.Delay(200, operation.Token).ConfigureAwait(false); }
            catch (OperationCanceledException) { /* The console has everything, so cancelling only ends the wait. The transfer itself is complete. */ }
        }
        return !operation.Token.IsCancellationRequested && FirstWaiting is not null;
    }

    private PkgServer StartServer(int port)
    {
        try { return PkgServer.Start(port, log); }
        // The console gets the number with the address, so every free port is fine.
        catch (UserException) { return PkgServer.Start(0, log); }
    }

    private async Task SendAsync(SendItem item, PkgServer server, PackageInstaller service, InstallerKind kind, string ownAddress, Operation operation, CancellationToken token)
    {
        var content = item.Content;
        item.Change(p => p with { State = SendState.Asking, Message = "" });
        operation.Begin(content.Title);
        var shared = content.OpenAsync is null ? null : server.Share(content);
        var address = shared is null ? content.Address! : server.AddressOf(shared, ownAddress);
        log(shared is null ? address.AbsoluteUri : T($"{content.FileName} is offered at {address}"));
        // A cancelled package is not offered any more.
        await using var offer = token.Register(() => { if (shared is not null) server.Remove(shared); });
        var step = operation.With(token);
        var job = item.Job = await service.InstallAsync(new InstallRequest(address, content.Title)
        {
            ContentId = content.ContentId, ContentType = content.ContentType, Size = content.Size, Icon = content.Icon,
            IconAddress = shared is null ? null : server.IconOf(shared, ownAddress),
            Manifest = kind == InstallerKind.GoldHen ? server.ManifestOf(content, address, ownAddress) : null,
            HasStarted = () => shared is { LastRequest: > 0 },
        }, step).ConfigureAwait(false);
        log(T($"The console has accepted {content.Title}."));
        if (shared is null && job is null)
        {
            item.Change(p => p with { State = SendState.Done, Message = T("The console loads the package itself. Its download list shows the progress.") });
            return;
        }
        item.Change(p => p with { State = SendState.Loading });
        await WatchAsync(item, shared, job, step).ConfigureAwait(false);
        item.Change(p => p with { State = SendState.Done, Loaded = p.Total, Speed = 0, TimeLeft = null, Message = "" });
    }

    /// <summary>Follows the progress until the console has the whole package.</summary>
    private static async Task WatchAsync(SendItem item, SharedFile? shared, IInstallTask? job, Operation operation)
    {
        long start = Stopwatch.GetTimestamp(), lastTime = start, lastLoaded = 0;
        var nextCheck = TimeSpan.FromSeconds(1);
        TaskState? state = null;
        double speed = 0;
        while (true)
        {
            operation.ThrowIfCancelled();
            var time = Stopwatch.GetElapsedTime(start);
            if (job is not null && time >= nextCheck)
            {
                try { state = await job.ReadAsync(operation).ConfigureAwait(false); }
                catch (UserException) { /* The installer may be closed after the start. The own server still counts what the console has loaded. */ }
                nextCheck = Stopwatch.GetElapsedTime(start) + TimeSpan.FromSeconds(2);
            }
            bool isPaused = item.Progress.State == SendState.Paused;
            if (state is { Error: not 0 } failed && !isPaused) throw InstallErrors.Failure(failed.Error);
            long total = item.Content.Size > 0 ? item.Content.Size : state?.Total ?? 0;
            long loaded = Math.Max(shared?.Loaded ?? 0, state?.Done ?? 0);
            if (total > 0) loaded = Math.Min(loaded, total);
            if (state is { IsFinished: true } || (total > 0 && loaded >= total)) return;

            var passed = Stopwatch.GetElapsedTime(lastTime);
            if (passed.TotalSeconds >= 1)
            {
                double current = Math.Max(0, loaded - lastLoaded) / passed.TotalSeconds;
                speed = speed <= 0 ? current : (speed * 0.8) + (current * 0.2);
                (lastLoaded, lastTime) = (loaded, Stopwatch.GetTimestamp());
            }
            var quiet = Stopwatch.GetElapsedTime(shared is { LastRequest: > 0 and var last } ? last : start);
            string hint = isPaused || shared is null ? ""
                : loaded == 0 && quiet.TotalSeconds > 20 ? T("The console has not asked for the package yet. Look at its messages and its download list.")
                : quiet.TotalSeconds > 60 ? T($"The console has not loaded anything for {ByteSize.FormatTime(quiet)}. Look at its download list.") : "";
            item.Change(p =>
            {
                bool isRunning = p.State != SendState.Paused;
                return p with { Loaded = loaded, Total = total, Speed = isRunning ? speed : 0, TimeLeft = isRunning && speed > 10_000 ? TimeSpan.FromSeconds((total - loaded) / speed) : null, Message = hint };
            });
            operation.Report(loaded, Math.Max(1, total), Describe(item));
            await Task.Delay(400, operation.Token).ConfigureAwait(false);
        }
    }

    /// <summary>Title, amount, speed and time for the list of activities.</summary>
    private static string Describe(SendItem item)
    {
        var p = item.Progress;
        return ListOf([item.Content.Title, p.Total > 0 ? T($"{ByteSize.Format(p.Loaded)} of {ByteSize.Format(p.Total)}") : null, p.Speed > 10_000 ? ByteSize.FormatSpeed(p.Speed) : null, p.TimeLeft is { } left ? T($"{ByteSize.FormatTime(left)} left") : null]);
    }

    private static async Task CancelAsync(SendItem item)
    {
        var job = item.Job;
        if (job is not null)
        {
            try { await job.RemoveAsync(Operation.None).ConfigureAwait(false); }
            catch (UserException) { /* The console is gone. */ }
        }
        string message = job is null && item.Progress.Loaded > 0 ? T("Delete the unfinished download on the console, too.") : "";
        item.Change(p => p with { State = SendState.Cancelled, Speed = 0, TimeLeft = null, Message = message });
    }

    private void Update(Func<List<SendItem>, List<SendItem>> change)
    {
        lock (gate) items = change(items);
        Changed?.Invoke();
    }
}
