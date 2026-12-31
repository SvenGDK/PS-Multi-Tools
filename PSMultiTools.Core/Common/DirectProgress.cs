namespace PSMultiTools.Core.Common;

/// <summary>Passes every value on at once, so a job can be cancelled from there. The class of the system does it later on another thread.</summary>
internal sealed class DirectProgress<T>(Action<T> report) : IProgress<T>
{
    public void Report(T value) => report(value);
}
