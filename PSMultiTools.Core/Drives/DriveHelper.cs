using System.ComponentModel;
using System.Diagnostics;
using System.Globalization;
using System.IO.Pipes;
using System.Security.Cryptography;
using System.Text;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.External;

namespace PSMultiTools.Core.Drives;

/// <summary>
/// Gives only the writing administrator rights. The program starts itself a second time without a window, and that process checks the drive
/// again, writes and compares. Both processes talk through a pipe: one letter for the kind of message, then its text.
/// </summary>
public static class DriveHelper
{
    /// <summary>First argument of the second process. The others are pipe, image, drive, identity and language.</summary>
    public const string Argument = "--write-drive";

    private const char Began = 'b', Progressed = 'p', Logged = 'l', Finished = 'd', Stopped = 'c', Failed = 'e';
    private const string StopRequest = "stop";
    private const int FullProgress = 1_000_000;
    private static string Refused => T("Administrator rights were refused. Nothing was written.");
    private static readonly TimeSpan ConnectTime = TimeSpan.FromSeconds(15);

    /// <summary>The second process can write its last message and end before this process has noticed the connection.</summary>
    private static readonly TimeSpan LateConnection = TimeSpan.FromSeconds(2);

    /// <summary>Exit codes of the second process.</summary>
    private const int Written = 0, NotWritten = 1, WrongArguments = 2, NoConnection = 3;
    private static readonly UTF8Encoding Utf8 = new(false);

    /// <summary>Writes an image to a drive. Asks for administrator rights when the program does not have them.</summary>
    /// <param name="startHelper">Starts the second process and ends with its exit code. Tests replace it.</param>
    public static async Task WriteAsync(string image, UsbDrive drive, IDriveAccess access, Operation operation, Func<string[], Task<int>>? startHelper = null)
    {
        if (access.HasRights)
        {
            await DriveWriter.WriteAsync(image, drive.Path, drive.Identity, access, operation).ConfigureAwait(false);
            return;
        }

        string name = PipeName();
        await using var pipe = new NamedPipeServerStream(name, PipeDirection.InOut, 1, PipeTransmissionMode.Byte, PipeOptions.Asynchronous);
        operation.Begin(T("Waiting for administrator rights"));
        var helper = (startHelper ?? StartElevatedAsync)([Argument, name, Path.GetFullPath(image), drive.Path, drive.Identity, Texts.Current.Code]);
        // A cancellation does not end the waiting at once: when the second process is writing already, it has to be told to stop.
        using var waiting = new CancellationTokenSource();
        using var cancelled = operation.Token.Register(() => waiting.CancelAfter(LateConnection));
        var connected = pipe.WaitForConnectionAsync(waiting.Token);
        if (await Task.WhenAny(connected, helper).ConfigureAwait(false) == helper && !connected.IsCompleted)
        {
            int code = await helper.ConfigureAwait(false);
            bool wasConnected = code is Written or NotWritten && await Task.WhenAny(connected, Task.Delay(LateConnection, CancellationToken.None)).ConfigureAwait(false) == connected;
            if (!wasConnected) throw new UserException(OperatingSystem.IsWindows() ? T($"The helper with administrator rights ended with error {code}. Nothing was written.") : Refused);
        }
        try { await connected.ConfigureAwait(false); }
        catch (OperationCanceledException) { operation.ThrowIfCancelled(); throw; }
        await FollowAsync(pipe, operation).ConfigureAwait(false);
    }

    /// <summary>Work of the second process.</summary>
    /// <param name="arguments">Everything behind <see cref="Argument"/>.</param>
    /// <returns>Exit code, 0 when the drive was written.</returns>
    public static int Run(IReadOnlyList<string> arguments, IDriveAccess? access = null)
    {
        if (arguments is not [var name, var image, var path, var identity, ..] || (access ?? DriveAccess.Current) is not { } drives) return WrongArguments;
        using var pipe = new NamedPipeClientStream(".", name, PipeDirection.InOut, PipeOptions.Asynchronous);
        try { pipe.Connect(ConnectTime); }
        catch (Exception ex) when (ex is TimeoutException or IOException or UnauthorizedAccessException) { return NoConnection; }

        using var writer = new StreamWriter(pipe, Utf8, 1024, leaveOpen: true) { AutoFlush = true, NewLine = "\n" };
        using var stop = new CancellationTokenSource();
        _ = WaitForStopAsync(pipe, stop);
        void Send(char kind, string? text = null) => writer.WriteLine(kind + (text ?? "").ReplaceLineEndings(" "));
        try
        {
            if (!File.Exists(image)) throw new UserException(T($"{image} cannot be read with administrator rights. Copy the image to a local drive."));
            var operation = new Operation(new Reporter(p => Send(p.Fraction is null ? Began : Progressed, p.Fraction is { } part ? string.Create(CultureInfo.InvariantCulture, $"{(int)(part * FullProgress)} {p.Status}") : p.Status)), l => Send(Logged, l), stop.Token);
            DriveWriter.WriteAsync(image, path, identity, drives, operation).GetAwaiter().GetResult();
            Send(Finished);
            return Written;
        }
        catch (Exception ex)
        {
            if (ex is not OperationCanceledException) AppLog.Error($"Writing to {path}", ex);
            try { Send(ex is OperationCanceledException ? Stopped : Failed, UserException.Describe(ex)); }
            catch (IOException) { /* The program was closed. Nobody listens any more. */ }
            return NotWritten;
        }
    }

    /// <summary>Shows what the second process reports until it ends.</summary>
    private static async Task FollowAsync(Stream pipe, Operation operation)
    {
        using var reader = new StreamReader(pipe, Utf8, false, 1024, leaveOpen: true);
        using var registration = operation.Token.Register(() =>
        {
            try { pipe.Write(Encoding.UTF8.GetBytes(StopRequest + "\n")); }
            catch (IOException) { /* It has ended already. */ }
        });
        string status = "";
        while (await ReadLineAsync(reader).ConfigureAwait(false) is { Length: > 0 } line)
        {
            string text = line[1..];
            switch (line[0])
            {
                case Began: operation.Begin(status = text); break;
                case Logged: operation.Log(text); break;
                case Progressed when text.IndexOf(' ') is > 0 and var cut && int.TryParse(text.AsSpan(0, cut), NumberStyles.None, CultureInfo.InvariantCulture, out int value):
                    // A cancelled operation throws here. The second process has to confirm that it stopped, so this is left to it.
                    if (!operation.Token.IsCancellationRequested) operation.Report(value, FullProgress, text[(cut + 1)..] is var now && now != status ? status = now : null);
                    break;
                case Finished: return;
                case Stopped: operation.ThrowIfCancelled(); throw new UserException(T("The helper with administrator rights was stopped. Nothing was written."));
                case Failed: throw new UserException(text);
            }
        }
        throw new UserException(T("The helper with administrator rights ended unexpectedly. The drive may be incomplete. Write the image again."));
    }

    private static async Task<string?> ReadLineAsync(StreamReader reader)
    {
        try { return await reader.ReadLineAsync().ConfigureAwait(false); }
        catch (IOException) { return null; }
    }

    /// <summary>The page sends one line to stop. The end of the pipe means that the program was closed, which stops the writing as well.</summary>
    private static async Task WaitForStopAsync(Stream pipe, CancellationTokenSource stop)
    {
        byte[] buffer = new byte[16];
        try { _ = await pipe.ReadAsync(buffer, stop.Token).ConfigureAwait(false); }
        catch (Exception ex) when (ex is IOException or OperationCanceledException or ObjectDisposedException) { /* The pipe is closed. */ }
        try { await stop.CancelAsync().ConfigureAwait(false); }
        catch (ObjectDisposedException) { /* The work is finished. */ }
    }

    /// <summary>On Linux and macOS a pipe is a file. Both processes have to look for it in the same folder, whatever their environment says.</summary>
    private static string PipeName()
    {
        string name = "psmt-" + Convert.ToHexStringLower(RandomNumberGenerator.GetBytes(12));
        return OperatingSystem.IsWindows() ? name : Path.Combine("/tmp", name);
    }

    private static async Task<int> StartElevatedAsync(string[] arguments)
    {
        string program = Environment.ProcessPath ?? throw new UserException(T("The program cannot start itself with administrator rights."));
        // During development the program is started by "dotnet PSMultiTools.dll".
        List<string> command = Path.GetFileNameWithoutExtension(program).Equals("dotnet", StringComparison.OrdinalIgnoreCase) ? [program, Environment.GetCommandLineArgs()[0], .. arguments] : [program, .. arguments];
        if (OperatingSystem.IsWindows()) return await StartOnWindowsAsync(command).ConfigureAwait(false);
        var quiet = new ToolRunOptions { LogOutput = false, WorkingDirectory = "/" };
        if (OperatingSystem.IsMacOS())
        {
            // AppleScript puts the quotes itself, so no text can become a part of the shell command.
            string[] script = ["-e", "on run arguments", "-e", "set command to \"\"", "-e", "repeat with part in arguments", "-e", "set command to command & quoted form of part & \" \"", "-e", "end repeat", "-e", "do shell script command with administrator privileges", "-e", "end run", "--"];
            return (await ExternalTool.At("/usr/bin/osascript").RunAsync([.. script, .. command], Operation.None, quiet).ConfigureAwait(false)).ExitCode;
        }
        var pkexec = ExternalTool.OnSystem("pkexec") ?? throw new UserException(T("Writing to a drive needs root rights. Install pkexec (package polkit) or start PS Multi Tools with sudo."));
        return (await pkexec.RunAsync(command, Operation.None, quiet).ConfigureAwait(false)).ExitCode;
    }

    private static async Task<int> StartOnWindowsAsync(List<string> command)
    {
        const int cancelledByUser = 1223;
        var start = new ProcessStartInfo(command[0]) { UseShellExecute = true, Verb = "runas", WindowStyle = ProcessWindowStyle.Hidden, WorkingDirectory = AppPaths.Base };
        foreach (string argument in command.Skip(1)) start.ArgumentList.Add(argument);
        try
        {
            using var process = Process.Start(start) ?? throw new UserException(Refused);
            await process.WaitForExitAsync().ConfigureAwait(false);
            return process.ExitCode;
        }
        catch (Win32Exception ex) when (ex.NativeErrorCode == cancelledByUser) { throw new UserException(Refused, ex); }
        catch (Win32Exception ex) { throw new UserException(T($"The helper with administrator rights could not be started. {ex.Message}"), ex); }
    }

    /// <summary>Passes progress on at once and in order. The class of .NET uses worker threads for it.</summary>
    private sealed class Reporter(Action<JobProgress> report) : IProgress<JobProgress>
    {
        public void Report(JobProgress value) => report(value);
    }
}
