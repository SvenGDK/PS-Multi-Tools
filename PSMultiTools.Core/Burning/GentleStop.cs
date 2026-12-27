using System.Diagnostics;
using System.Runtime.InteropServices;
using PSMultiTools.Core.External;

namespace PSMultiTools.Core.Burning;

/// <summary>Lets a burning program end by itself after a cancellation. A program that is killed leaves the drive locked.</summary>
internal static class GentleStop
{
    private const int Interrupt = 2;

    /// <summary>Options that send the signal of Ctrl+C and wait up to a minute.</summary>
    public static ToolRunOptions Options(bool log, Action<string>? onLine = null, Func<Stream, Task>? readOutput = null)
        => new() { LogOutput = log, OnLine = onLine, ReadOutput = readOutput, RequestStop = Request, StopTimeout = TimeSpan.FromSeconds(60) };

    private static bool Request(Process process)
    {
        try { return !OperatingSystem.IsWindows() && Kill(process.Id, Interrupt) == 0; }
        catch (InvalidOperationException) { return false; }
    }

    [DllImport("libc", EntryPoint = "kill")]
    private static extern int Kill(int process, int signal);
}
