namespace PSMultiTools.Core.Common;

/// <summary>State of a running job. <see cref="Fraction"/> is null while the total amount is unknown.</summary>
public readonly record struct JobProgress(double? Fraction, string? Status, long Done = 0, long Total = 0);

/// <summary>Progress, log and cancellation of one job. Every long running function takes one.</summary>
public sealed class Operation
{
    private readonly IProgress<JobProgress>? progress;
    private readonly Action<string>? log;
    private readonly double from;
    private readonly double to;
    private string? status;
    private double lastFraction = -1;
    private long lastTick;

    public Operation(IProgress<JobProgress>? progress = null, Action<string>? log = null, CancellationToken token = default)
        : this(progress, log, token, 0, 1) { }

    private Operation(IProgress<JobProgress>? progress, Action<string>? log, CancellationToken token, double from, double to)
        => (this.progress, this.log, Token, this.from, this.to) = (progress, log, token, from, to);

    /// <summary>An operation without observer.</summary>
    public static Operation None => new();

    public CancellationToken Token { get; }

    public void ThrowIfCancelled() => Token.ThrowIfCancellationRequested();

    /// <summary>Adds a line to the log of the page.</summary>
    public void Log(string line) => log?.Invoke(line);

    /// <summary>Shows a step without known amount of work.</summary>
    public void Begin(string text)
    {
        status = text;
        lastFraction = -1;
        progress?.Report(new JobProgress(null, text));
    }

    /// <summary>Reports finished work. Calls are cheap: only visible changes are passed on.</summary>
    public void Report(long done, long total, string? text = null)
    {
        Token.ThrowIfCancellationRequested();
        if (text is not null) status = text;
        if (progress is null) return;
        double part = total <= 0 ? 0 : Math.Clamp((double)done / total, 0, 1);
        double fraction = from + ((to - from) * part);
        long now = Environment.TickCount64;
        if (text is null && done < total && now - lastTick < 60 && Math.Abs(fraction - lastFraction) < 0.01) return;
        lastTick = now;
        lastFraction = fraction;
        progress.Report(new JobProgress(fraction, status, done, total));
    }

    /// <summary>A step that covers only a part of the progress bar, from 0 to 1.</summary>
    public Operation Part(double start, double end) => new(progress, log, Token, from + ((to - from) * start), from + ((to - from) * end));

    /// <summary>The same progress and log, but a step that can be cancelled on its own.</summary>
    public Operation With(CancellationToken token) => new(progress, log, token, from, to);
}
