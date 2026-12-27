using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization.Metadata;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.External;

namespace PSMultiTools.Core.Psx.Drives;

/// <summary>Passes all calls on to the helper that runs with administrator rights. Messages are lines of JSON.</summary>
public sealed class RemoteDriveHost : IDriveHost
{
    private static string Lost => T("The helper with administrator rights has ended. Connect the drive again.");
    private readonly Lock gate = new();
    private readonly SemaphoreSlim writing = new(1);
    private readonly Dictionary<int, Call> calls = [];
    private readonly Stream stream;
    private readonly Task reading;
    private int lastId;
    private bool closed;

    private sealed record Call(Operation Operation, TaskCompletionSource<JsonElement?> Completion);

    public RemoteDriveHost(Stream stream)
    {
        this.stream = stream;
        reading = Task.Run(ReadAsync);
    }

    /// <summary>Raised when the helper is gone, on a worker thread.</summary>
    public event Action? Closed;

    public Task<IReadOnlyList<DriveCheck>> FindDrivesAsync(Operation operation) => CallAsync(new() { Id = 0, Method = HelperMethod.FindDrives }, HelperJson.Default.IReadOnlyListDriveCheck, operation);

    public Task<DriveCheck> CheckDriveAsync(string path, Operation operation) => CallAsync(new() { Id = 0, Method = HelperMethod.CheckDrive, Name = path }, HelperJson.Default.DriveCheck, operation);

    public Task<ApaTable> ReadTableAsync(Ps2Drive drive, Operation operation) => CallAsync(new() { Id = 0, Method = HelperMethod.ReadTable, Drive = drive }, HelperJson.Default.ApaTable, operation);

    public Task<IReadOnlyList<HeaderFile>> ReadHeaderAsync(Ps2Drive drive, long partitionStart, Operation operation)
        => CallAsync(new() { Id = 0, Method = HelperMethod.ReadHeader, Drive = drive, Start = partitionStart }, HelperJson.Default.IReadOnlyListHeaderFile, operation);

    public Task<ToolRun> HdlDumpAsync(Ps2Drive drive, HdlCommand command, IReadOnlyList<string> arguments, string folder, string? link, Operation operation)
        => CallAsync(new() { Id = 0, Method = HelperMethod.HdlDump, Drive = drive, Command = command, Arguments = arguments, Folder = folder, Value = link ?? "" }, HelperJson.Default.ToolRun, operation);

    public Task<string> PfsShellAsync(Ps2Drive drive, IReadOnlyList<ShellStep> steps, string folder, Operation operation)
        => CallAsync(new() { Id = 0, Method = HelperMethod.PfsShell, Drive = drive, Steps = steps, Folder = folder }, HelperJson.Default.String, operation);

    public Task RenameAsync(Ps2Drive drive, string partition, string newName, Operation operation)
        => CallAsync(new() { Id = 0, Method = HelperMethod.Rename, Drive = drive, Name = partition, Value = newName }, HelperJson.Default.Boolean, operation);

    public Task SetGameTitleAsync(Ps2Drive drive, string partition, string title, Operation operation)
        => CallAsync(new() { Id = 0, Method = HelperMethod.SetGameTitle, Drive = drive, Name = partition, Value = title }, HelperJson.Default.Boolean, operation);

    public Task<NetworkState> ReadNetworkAsync(Operation operation) => CallAsync(new() { Id = 0, Method = HelperMethod.ReadNetwork }, HelperJson.Default.NetworkState, operation);

    public Task<NetworkMapping> ConnectNetworkAsync(string host, Operation operation) => CallAsync(new() { Id = 0, Method = HelperMethod.ConnectNetwork, Name = host }, HelperJson.Default.NetworkMapping, operation);

    public Task DisconnectNetworkAsync(NetworkMapping mapping, Operation operation)
        => CallAsync(new() { Id = 0, Method = HelperMethod.DisconnectNetwork, Mapping = mapping }, HelperJson.Default.Boolean, operation);

    public Task InstallNetworkDriverAsync(Operation operation) => CallAsync(new() { Id = 0, Method = HelperMethod.InstallNetworkDriver }, HelperJson.Default.Boolean, operation);

    public Task MountAsync(Ps2Drive drive, string partition, string target, Operation operation)
        => CallAsync(new() { Id = 0, Method = HelperMethod.Mount, Drive = drive, Name = partition, Value = target }, HelperJson.Default.Boolean, operation);

    public Task UnmountAsync(string target, Operation operation) => CallAsync(new() { Id = 0, Method = HelperMethod.Unmount, Value = target }, HelperJson.Default.Boolean, operation);

    /// <summary>Closes the connection. The helper then closes open partitions and ends.</summary>
    public async ValueTask DisposeAsync()
    {
        await stream.DisposeAsync().ConfigureAwait(false);
        await reading.ConfigureAwait(false);
    }

    private async Task<TResult> CallAsync<TResult>(HelperRequest request, JsonTypeInfo<TResult> type, Operation operation)
    {
        var completion = new TaskCompletionSource<JsonElement?>(TaskCreationOptions.RunContinuationsAsynchronously);
        lock (gate)
        {
            if (closed) throw new UserException(Lost);
            request = request with { Id = ++lastId };
            calls[request.Id] = new Call(operation, completion);
        }
        await SendAsync(request).ConfigureAwait(false);
        // The answer always comes from the helper: it finishes a step that must not be interrupted.
        using var registration = operation.Token.Register(() => _ = SendAsync(new HelperRequest { Id = request.Id, Cancel = true }));
        var result = await completion.Task.ConfigureAwait(false);
        return result is { } value && value.Deserialize(type) is { } typed ? typed : throw new UserException(T("The helper with administrator rights gave no answer."));
    }

    private async Task SendAsync(HelperRequest request)
    {
        byte[] line = [.. JsonSerializer.SerializeToUtf8Bytes(request, HelperJson.Default.HelperRequest), (byte)'\n'];
        await writing.WaitAsync().ConfigureAwait(false);
        try { await stream.WriteAsync(line).ConfigureAwait(false); await stream.FlushAsync().ConfigureAwait(false); }
        catch (Exception ex) when (ex is IOException or ObjectDisposedException or InvalidOperationException) { AppLog.Error("The helper could not be reached", ex); }
        finally { writing.Release(); }
    }

    private async Task ReadAsync()
    {
        try
        {
            using var reader = new StreamReader(stream, new UTF8Encoding(false), leaveOpen: true);
            while (await reader.ReadLineAsync().ConfigureAwait(false) is { } line)
                if (JsonSerializer.Deserialize(line, HelperJson.Default.HelperReply) is { } reply) Handle(reply);
        }
        catch (Exception ex) when (ex is IOException or ObjectDisposedException or JsonException or InvalidOperationException) { AppLog.Error("The connection to the helper ended", ex); }

        List<Call> open;
        lock (gate) { closed = true; open = [.. calls.Values]; calls.Clear(); }
        foreach (var call in open) call.Completion.TrySetException(new UserException(Lost));
        Closed?.Invoke();
    }

    private void Handle(HelperReply reply)
    {
        Call? call;
        lock (gate)
        {
            if (!calls.TryGetValue(reply.Id, out call)) return;
            if (reply.Kind is HelperReplyKind.Result or HelperReplyKind.Error or HelperReplyKind.Cancelled) calls.Remove(reply.Id);
        }
        switch (reply.Kind)
        {
            case HelperReplyKind.Log: call.Operation.Log(reply.Text ?? ""); break;
            case HelperReplyKind.Progress when reply.Fraction is { } fraction:
                try { call.Operation.Report((long)(fraction * 1_000_000), 1_000_000, reply.Text); }
                catch (OperationCanceledException) { /* The helper is told and answers when it has stopped. */ }
                break;
            case HelperReplyKind.Progress: call.Operation.Begin(reply.Text ?? ""); break;
            case HelperReplyKind.Result: call.Completion.TrySetResult(reply.Result); break;
            case HelperReplyKind.Cancelled: call.Completion.TrySetException(new OperationCanceledException(call.Operation.Token)); break;
            default: call.Completion.TrySetException(new UserException(reply.Text ?? T("Unknown error."))); break;
        }
    }
}
