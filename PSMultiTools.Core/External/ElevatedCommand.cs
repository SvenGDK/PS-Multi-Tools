using System.ComponentModel;
using System.Diagnostics;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.External;

/// <summary>Runs one program of the operating system with administrator rights. The system asks the user for permission.</summary>
public static class ElevatedCommand
{
    private const int CancelledByUser = 1223;

    /// <summary>Runs the program and waits for its end. Fails when the user refuses or the program reports an error.</summary>
    /// <param name="program">Full path of the program.</param>
    public static async Task RunAsync(string program, IReadOnlyList<string> arguments, Operation operation)
    {
        if (OperatingSystem.IsWindows()) await RunOnWindowsAsync(program, arguments, operation).ConfigureAwait(false);
        else if (OperatingSystem.IsMacOS()) await RunOnMacAsync(program, arguments, operation).ConfigureAwait(false);
        else
        {
            var pkexec = ExternalTool.OnSystem("pkexec") ?? throw new UserException(T("The program pkexec (package polkit) is missing. It asks for the administrator password."));
            var run = await pkexec.RunAsync([program, .. arguments], operation).ConfigureAwait(false);
            // 126: the dialog was closed. 127: not allowed.
            if (run.ExitCode is 126 or 127) throw new UserException(T("The administrator rights were not granted."));
            if (!run.Succeeded) throw new UserException(Sentences(T($"{Path.GetFileName(program)} stopped with error {run.ExitCode}."), run.LastLine));
        }
    }

    /// <summary>The script text for macOS: a shell command inside of an AppleScript string.</summary>
    internal static string MacScript(string program, IReadOnlyList<string> arguments)
    {
        string shell = string.Join(' ', new[] { program }.Concat(arguments).Select(a => "'" + a.Replace("'", "'\\''", StringComparison.Ordinal) + "'"));
        return $"do shell script \"{shell.Replace("\\", "\\\\", StringComparison.Ordinal).Replace("\"", "\\\"", StringComparison.Ordinal)}\" with administrator privileges";
    }

    private static async Task RunOnMacAsync(string program, IReadOnlyList<string> arguments, Operation operation)
    {
        var run = await ExternalTool.At("/usr/bin/osascript").RunAsync(["-e", MacScript(program, arguments)], operation).ConfigureAwait(false);
        if (run.Succeeded) return;
        throw new UserException(run.LastLine.Contains("-128", StringComparison.Ordinal) ? T("The administrator rights were not granted.") : Sentences(T($"{Path.GetFileName(program)} reported an error."), run.LastLine));
    }

    /// <summary>The program needs the shell of Windows for the permission dialog, so its output cannot be read.</summary>
    private static async Task RunOnWindowsAsync(string program, IReadOnlyList<string> arguments, Operation operation)
    {
        var start = new ProcessStartInfo(program) { UseShellExecute = true, Verb = "runas", WindowStyle = ProcessWindowStyle.Hidden };
        foreach (string argument in arguments) start.ArgumentList.Add(argument);
        try
        {
            using var process = Process.Start(start) ?? throw new UserException(T($"{Path.GetFileName(program)} could not be started."));
            await process.WaitForExitAsync(operation.Token).ConfigureAwait(false);
            if (process.ExitCode != 0) throw new UserException(T($"{Path.GetFileName(program)} stopped with error {process.ExitCode}."));
        }
        catch (Win32Exception ex) when (ex.NativeErrorCode == CancelledByUser) { throw new UserException(T("The administrator rights were not granted."), ex); }
        catch (Win32Exception ex) { throw new UserException(T($"{Path.GetFileName(program)} could not be started. {ex.Message}"), ex); }
    }
}
