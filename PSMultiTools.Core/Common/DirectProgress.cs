namespace PSMultiTools.Core.Common;

/// <summary>Passes every value on at once, so a job can be cancelled from there. The class of the system does it later on another thread.</summary>
internal sealed class DirectProgress(Action<long> report) : IProgress<long>
{
    public void Report(long value) => report(value);
}
