using System.Diagnostics;
using System.Globalization;
using System.Runtime.InteropServices;
using PSMultiTools.Core.App;

namespace PSMultiTools.Core.Psx.Drives;

/// <summary>Asks programs to stop and measures how much they have written.</summary>
internal static partial class ProcessControl
{
    private static readonly Lock Gate = new();

    /// <summary>
    /// Programs inherit from this process whether they ignore Ctrl+C, and this process may ignore it because of its own starter. Called before a program starts.
    /// </summary>
    public static void AllowInterrupt()
    {
        if (OperatingSystem.IsWindows()) lock (Gate) SetConsoleCtrlHandler(0, false);
    }

    /// <summary>
    /// Sends Ctrl+C. hdl_dump then stops between two blocks of the game data, before it touches the partition table.
    /// </summary>
    public static bool Interrupt(Process process)
    {
        try
        {
            if (process.HasExited) return true;
            return OperatingSystem.IsWindows() ? InterruptWindows((uint)process.Id) : Kill(process.Id, 2) == 0;
        }
        catch (Exception ex) when (ex is InvalidOperationException or System.ComponentModel.Win32Exception)
        {
            AppLog.Error("A program could not be asked to stop", ex);
            return false;
        }
    }

    /// <summary>The key press goes to the hidden console of the program, which this process joins for a moment.</summary>
    private static bool InterruptWindows(uint id)
    {
        lock (Gate)
        {
            if (!AttachConsole(id)) return false;
            try
            {
                SetConsoleCtrlHandler(0, true);
                bool sent = GenerateConsoleCtrlEvent(0, 0);
                // The own process must ignore the key press until it has arrived.
                Thread.Sleep(200);
                return sent;
            }
            finally
            {
                FreeConsole();
                SetConsoleCtrlHandler(0, false);
            }
        }
    }

    /// <summary>Bytes the program has written so far, or null when the system does not tell.</summary>
    public static long? BytesWritten(Process process)
    {
        try
        {
            if (OperatingSystem.IsWindows()) return GetProcessIoCounters(process.Handle, out var counters) ? (long)counters.WriteBytes : null;
            string file = $"/proc/{process.Id}/io";
            if (!File.Exists(file)) return null;
            string? line = File.ReadLines(file).FirstOrDefault(l => l.StartsWith("wchar:", StringComparison.Ordinal));
            return line is null ? null : long.Parse(line.AsSpan(6), NumberStyles.AllowLeadingWhite, CultureInfo.InvariantCulture);
        }
        catch (Exception ex) when (ex is InvalidOperationException or IOException or UnauthorizedAccessException or System.ComponentModel.Win32Exception) { return null; }
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct IoCounters
    {
        public ulong Reads;
        public ulong Writes;
        public ulong Others;
        public ulong ReadBytes;
        public ulong WriteBytes;
        public ulong OtherBytes;
    }

    [LibraryImport("kernel32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool AttachConsole(uint process);

    [LibraryImport("kernel32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool FreeConsole();

    [LibraryImport("kernel32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool SetConsoleCtrlHandler(nint handler, [MarshalAs(UnmanagedType.Bool)] bool add);

    [LibraryImport("kernel32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool GenerateConsoleCtrlEvent(uint key, uint group);

    [LibraryImport("kernel32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool GetProcessIoCounters(nint process, out IoCounters counters);

    [LibraryImport("libc", EntryPoint = "kill")]
    private static partial int Kill(int process, int signal);
}
