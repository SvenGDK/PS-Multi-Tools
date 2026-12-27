using System.Collections.Concurrent;
using System.ComponentModel;
using System.Diagnostics;
using System.IO.Pipes;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization.Metadata;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.External;

namespace PSMultiTools.Core.Psx.Drives;

/// <summary>
/// The part of the program that runs with administrator rights. The window itself keeps normal rights: it starts its own program file
/// a second time without a window, Windows, polkit or macOS asks the user, and both talk through a private pipe. The helper knows
/// only the calls of <see cref="IDriveHost"/> and ends together with the window.
/// </summary>
public static class DriveHelper
{
    /// <summary>First argument of the program when it is started as helper. The others are the name of the pipe and the language.</summary>
    public const string Argument = "--psx-drives";

    /// <summary>True when this process can open drives itself.</summary>
    public static bool HasRights => Environment.IsPrivilegedProcess;

    /// <summary>Main function of the helper.</summary>
    public static int Run(string pipe)
    {
        try
        {
            using var stream = new NamedPipeClientStream(".", pipe, PipeDirection.InOut, PipeOptions.Asynchronous);
            stream.Connect(TimeSpan.FromSeconds(30));
            AppLog.Info("The helper for drives has started");
            ServeAsync(stream, LocalDriveHost.Create()).GetAwaiter().GetResult();
            return 0;
        }
        catch (Exception ex)
        {
            AppLog.Error("The helper for drives ended with an error", ex);
            return 1;
        }
    }

    /// <summary>Asks the system for administrator rights and starts the helper. The user can refuse, which gives a <see cref="UserException"/>.</summary>
    public static async Task<RemoteDriveHost> StartAsync(CancellationToken token)
    {
        string? folder = OperatingSystem.IsWindows() ? null : Directory.CreateDirectory(Path.Combine(Path.GetTempPath(), $"psmt-{Guid.NewGuid():N}"[..16]), UnixFileMode.UserRead | UnixFileMode.UserWrite | UnixFileMode.UserExecute).FullName;
        string pipe = folder is null ? $"psmt-{Guid.NewGuid():N}" : Path.Combine(folder, "drives");
        try
        {
            // One instance only, so no other program can join later.
            var server = new NamedPipeServerStream(pipe, PipeDirection.InOut, 1, PipeTransmissionMode.Byte, PipeOptions.Asynchronous | PipeOptions.FirstPipeInstance);
            try
            {
                using var process = StartElevated([Argument, pipe, Texts.Current.Code]);
                using var limit = CancellationTokenSource.CreateLinkedTokenSource(token);
                var connected = server.WaitForConnectionAsync(limit.Token);
                var ended = process.WaitForExitAsync(limit.Token);
                // The window for the password can stay open as long as the user needs.
                if (await Task.WhenAny(connected, ended).ConfigureAwait(false) == ended && !connected.IsCompleted)
                {
                    // macOS starts the helper in the background, so its starter ends first.
                    if (process.ExitCode != 0 || await Task.WhenAny(connected, Task.Delay(TimeSpan.FromSeconds(30), token)).ConfigureAwait(false) != connected)
                    {
                        await limit.CancelAsync().ConfigureAwait(false);
                        throw Refused(process.ExitCode);
                    }
                }
                await connected.ConfigureAwait(false);
                return new RemoteDriveHost(server);
            }
            catch { await server.DisposeAsync().ConfigureAwait(false); throw; }
        }
        finally
        {
            if (folder is not null)
            {
                // The connection stays open without its file.
                try { Directory.Delete(folder, recursive: true); }
                catch (IOException ex) { AppLog.Error($"{folder} could not be deleted", ex); }
            }
        }
    }

    /// <summary>Answers calls until the other side closes the stream.</summary>
    internal static async Task ServeAsync(Stream stream, IDriveHost host)
    {
        using var writing = new SemaphoreSlim(1);
        var running = new ConcurrentDictionary<int, (CancellationTokenSource Cancellation, Task Work)>();

        async Task SendAsync(HelperReply reply)
        {
            byte[] line = [.. JsonSerializer.SerializeToUtf8Bytes(reply, HelperJson.Default.HelperReply), (byte)'\n'];
            await writing.WaitAsync().ConfigureAwait(false);
            try { await stream.WriteAsync(line).ConfigureAwait(false); await stream.FlushAsync().ConfigureAwait(false); }
            catch (Exception ex) when (ex is IOException or ObjectDisposedException or InvalidOperationException) { /* The program is gone. The loop below ends, too. */ }
            finally { writing.Release(); }
        }

        async Task AnswerAsync(HelperRequest request, CancellationToken token)
        {
            void Post(HelperReply reply) => SendAsync(reply).GetAwaiter().GetResult();
            var progress = new Relay(p => Post(new HelperReply { Id = request.Id, Kind = HelperReplyKind.Progress, Text = p.Status, Fraction = p.Fraction }));
            var operation = new Operation(progress, line => Post(new HelperReply { Id = request.Id, Kind = HelperReplyKind.Log, Text = line }), token);
            HelperReply reply;
            try { reply = new HelperReply { Id = request.Id, Kind = HelperReplyKind.Result, Result = await InvokeAsync(host, request, operation).ConfigureAwait(false) }; }
            catch (OperationCanceledException) { reply = new HelperReply { Id = request.Id, Kind = HelperReplyKind.Cancelled }; }
            catch (Exception ex)
            {
                AppLog.Error($"Call {request.Method}", ex);
                reply = new HelperReply { Id = request.Id, Kind = HelperReplyKind.Error, Text = UserException.Describe(ex) };
            }
            await SendAsync(reply).ConfigureAwait(false);
        }

        using var reader = new StreamReader(stream, new UTF8Encoding(false), leaveOpen: true);
        try
        {
            while (await reader.ReadLineAsync().ConfigureAwait(false) is { } line)
            {
                if (JsonSerializer.Deserialize(line, HelperJson.Default.HelperRequest) is not { } request) continue;
                if (request.Cancel)
                {
                    if (running.TryGetValue(request.Id, out var call)) await call.Cancellation.CancelAsync().ConfigureAwait(false);
                    continue;
                }
                var cancellation = new CancellationTokenSource();
                running[request.Id] = (cancellation, Task.Run(() => AnswerAsync(request, cancellation.Token)));
            }
        }
        catch (Exception ex) when (ex is IOException or ObjectDisposedException or JsonException) { AppLog.Error("The program closed the connection", ex); }

        // Without the program every job stops, but only at a place where the drive stays correct.
        foreach (var (cancellation, _) in running.Values) await cancellation.CancelAsync().ConfigureAwait(false);
        await Task.WhenAll(running.Values.Select(r => r.Work)).ConfigureAwait(false);
        await host.DisposeAsync().ConfigureAwait(false);
    }

    private static async Task<JsonElement?> InvokeAsync(IDriveHost host, HelperRequest request, Operation operation)
    {
        var drive = request.Drive!;
        switch (request.Method)
        {
            case HelperMethod.FindDrives: return Json(await host.FindDrivesAsync(operation).ConfigureAwait(false), HelperJson.Default.IReadOnlyListDriveCheck);
            case HelperMethod.CheckDrive: return Json(await host.CheckDriveAsync(request.Name, operation).ConfigureAwait(false), HelperJson.Default.DriveCheck);
            case HelperMethod.ReadTable: return Json(await host.ReadTableAsync(drive, operation).ConfigureAwait(false), HelperJson.Default.ApaTable);
            case HelperMethod.ReadHeader: return Json(await host.ReadHeaderAsync(drive, request.Start, operation).ConfigureAwait(false), HelperJson.Default.IReadOnlyListHeaderFile);
            case HelperMethod.HdlDump: return Json(await host.HdlDumpAsync(drive, request.Command, request.Arguments, request.Folder, request.Value.Length > 0 ? request.Value : null, operation).ConfigureAwait(false), HelperJson.Default.ToolRun);
            case HelperMethod.PfsShell: return Json(await host.PfsShellAsync(drive, request.Steps, request.Folder, operation).ConfigureAwait(false), HelperJson.Default.String);
            case HelperMethod.Rename: await host.RenameAsync(drive, request.Name, request.Value, operation).ConfigureAwait(false); break;
            case HelperMethod.SetGameTitle: await host.SetGameTitleAsync(drive, request.Name, request.Value, operation).ConfigureAwait(false); break;
            case HelperMethod.ReadNetwork: return Json(await host.ReadNetworkAsync(operation).ConfigureAwait(false), HelperJson.Default.NetworkState);
            case HelperMethod.ConnectNetwork: return Json(await host.ConnectNetworkAsync(request.Name, operation).ConfigureAwait(false), HelperJson.Default.NetworkMapping);
            case HelperMethod.DisconnectNetwork: await host.DisconnectNetworkAsync(request.Mapping!, operation).ConfigureAwait(false); break;
            case HelperMethod.InstallNetworkDriver: await host.InstallNetworkDriverAsync(operation).ConfigureAwait(false); break;
            case HelperMethod.Mount: await host.MountAsync(drive, request.Name, request.Value, operation).ConfigureAwait(false); break;
            case HelperMethod.Unmount: await host.UnmountAsync(request.Value, operation).ConfigureAwait(false); break;
            default: throw new UserException(T($"The helper does not know the call {request.Method}."));
        }
        return Json(true, HelperJson.Default.Boolean);

        static JsonElement Json<T>(T value, JsonTypeInfo<T> type) => JsonSerializer.SerializeToElement(value, type);
    }

    /// <summary>Starts the own program file with administrator rights: UAC on Windows, polkit on Linux, the password window of macOS.</summary>
    private static Process StartElevated(IReadOnlyList<string> arguments)
    {
        string program = Environment.ProcessPath ?? throw new UserException(T("The path of the program is unknown."));
        List<string> all = [.. arguments];
        // Started with "dotnet PSMultiTools.dll" the first argument has to be the program library.
        if (Path.GetFileNameWithoutExtension(program).Equals("dotnet", StringComparison.OrdinalIgnoreCase)) all.Insert(0, Path.GetFullPath(Environment.GetCommandLineArgs()[0]));

        ProcessStartInfo start;
        if (OperatingSystem.IsWindows()) start = new ProcessStartInfo(program) { UseShellExecute = true, Verb = "runas", WindowStyle = ProcessWindowStyle.Hidden };
        else if (OperatingSystem.IsMacOS())
        {
            // The texts go in as arguments and AppleScript puts them into quotes, so no path can become a command.
            start = new ProcessStartInfo("/usr/bin/osascript") { UseShellExecute = false };
            foreach (string line in (string[])
            [
                "on run argv", "set command to \"\"", "repeat with part in argv", "set command to command & quoted form of (part as text) & \" \"", "end repeat",
                "do shell script command & \"> /dev/null 2>&1 &\" with administrator privileges", "end run",
            ]) { start.ArgumentList.Add("-e"); start.ArgumentList.Add(line); }
            start.ArgumentList.Add(program);
        }
        else
        {
            var pkexec = ExternalTool.OnSystem("pkexec") ?? throw new UserException(T("Drives can only be opened with administrator rights, and the program pkexec that asks for them is missing. Install the package \"polkit\" (or \"pkexec\") of your distribution, or start PS Multi Tools with sudo."));
            start = new ProcessStartInfo(pkexec.Path) { UseShellExecute = false };
            start.ArgumentList.Add(program);
        }
        foreach (string argument in all) start.ArgumentList.Add(argument);
        try { return Process.Start(start) ?? throw Refused(-1); }
        catch (Win32Exception ex) when (ex.NativeErrorCode == 1223) { throw Refused(1223); }
        catch (Win32Exception ex) { throw new UserException(T($"The helper with administrator rights could not be started. {ex.Message}"), ex); }
    }

    private static UserException Refused(int code) => new(code is 0 or 1
        ? T("The helper with administrator rights could not be started. Details are in the log file of the program.")
        : T("Without administrator rights the drive cannot be read. Nothing was changed."));

    /// <summary>Passes progress on in the same order and on the same thread.</summary>
    private sealed class Relay(Action<JobProgress> send) : IProgress<JobProgress>
    {
        public void Report(JobProgress value) => send(value);
    }
}
